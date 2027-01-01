#!/usr/bin/env python3
"""PreToolUse hook: a command guard for Claude's shell commands.

It asks you before a command that can destroy work or data, refuses the few that have
almost no valid use, and stays out of the way of everything else.

It reads the command the way a shell would, so `git commit -m "drop database"` is text
and `sudo bash -c 'dropdb shop'` is not. It is a safety net against mistakes, not a
security boundary: it cannot see what a script or program does once it runs.

How it works, top to bottom:
  lex()      splits the text into simple commands, respecting quotes and heredocs
  Guard.run  walks them in order, following `cd` and variables set on the way
  Guard.check  removes wrappers such as sudo, then applies the rules
  rules      one function per program, in RULES; each calls ask() or refuse()
"""
import json
import os
import re
import sys
import tempfile

UNKNOWN = "\ue000"  # stands for a part of a word that is only known when it runs
MAX_DEPTH = 8  # nested `bash -c`, $(...) and so on
SEPARATORS = (";;", "&&", "||", "|&", ";", "|", "&", "(", ")", "\n")


class ParseError(Exception):
    pass


# --- Reading the command -----------------------------------------------------------


class Command:
    """One simple command. A word is a list of (kind, text, quoted) parts, where kind is
    lit, var or sub (a command substitution)."""

    def __init__(self, before):
        self.before = before  # the separator in front of it
        self.words = []
        self.redirects = []  # (operator, word)
        self.heredoc = ""


def heredoc_mark(text, i):
    """The marker after a << at i, as a match: group 2 is the word that ends the heredoc."""
    mark = re.compile(r"[ \t]*(['\"]?)([^\s'\";&|<>()]+)\1").match(text, i)
    if not mark:
        raise ParseError("heredoc without a marker")
    return mark


def heredoc_body(text, i, mark, tabs):
    """Read a heredoc that starts at i. Returns (body, index after the closing marker)."""
    body = []
    while i < len(text):
        end = text.find("\n", i)
        end = len(text) if end < 0 else end
        line, i = text[i:end], end + 1
        if (line.lstrip("\t") if tabs else line) == mark:
            break
        body.append(line)
    return "\n".join(body) + "\n", i


def closing(text, start, opener, closer):
    """Index of the closer that matches an opener just before start."""
    depth, i, pending = 1, start, []
    while i < len(text):
        c = text[i]
        if c == "\\":
            i += 1
        elif c == "'":
            i = text.find("'", i + 1)
            if i < 0:
                break
        elif c == '"':
            i += 1
            while i < len(text) and text[i] != '"':
                i += 2 if text[i] == "\\" else 1
        elif opener == "(" and text.startswith("<<<", i):
            i += 2
        elif opener == "(" and text.startswith("<<", i):
            tabs = text.startswith("<<-", i)
            mark = heredoc_mark(text, i + 2 + tabs)
            pending.append((mark.group(2).lstrip("\\"), tabs))
            i = mark.end() - 1
        elif c == "\n" and pending:
            i += 1
            for mark, tabs in pending:
                i = heredoc_body(text, i, mark, tabs)[1]
            pending = []
            continue
        elif c == opener:
            depth += 1
        elif c == closer:
            depth -= 1
            if not depth:
                return i
        i += 1
    raise ParseError("unbalanced " + opener)


def dollar(text, i, quoted):
    """Read a $... expansion at i. Returns (part, next index)."""
    if text.startswith("$((", i):
        return ("lit", UNKNOWN, quoted), closing(text, i + 2, "(", ")") + 1
    if text.startswith("$(", i):
        end = closing(text, i + 2, "(", ")")
        return ("sub", text[i + 2:end], quoted), end + 1
    if text.startswith("${", i):
        end = closing(text, i + 2, "{", "}")
        return ("var", text[i + 2:end], quoted), end + 1
    name = re.compile(r"\w+|[@*#?$!-]").match(text, i + 1)
    if name:
        return ("var", name.group(), quoted), name.end()
    return ("lit", "$", quoted), i + 1


def lex(text):
    """Split shell text into Commands. Also returns the text outside quotes."""
    commands, plain, pending = [Command("")], [], []
    word, i, size = None, 0, len(text)

    def end_word():
        nonlocal word
        command = commands[-1]
        if word is not None:
            if command.redirects and command.redirects[-1][1] is None:
                command.redirects[-1] = (command.redirects[-1][0], word)
            else:
                command.words.append(word)
        word = None

    while i < size:
        c = text[i]
        if c == "\\":
            if text[i + 1:i + 2] != "\n":  # a backslash at the end of a line joins lines
                word = (word or []) + [("lit", text[i + 1:i + 2], True)]
            i += 2
        elif c == "'" or text.startswith("$'", i):
            start = i + (1 if c == "'" else 2)
            end = text.find("'", start)
            if end < 0:
                raise ParseError("unclosed quote")
            word = (word or []) + [("lit", text[start:end], True)]
            i = end + 1
        elif c == '"':
            word = (word or []) + [("lit", "", True)]
            i += 1
            while i < size and text[i] != '"':
                if text[i] == "\\" and text[i + 1:i + 2] in ('"', "\\", "$", "`", "\n"):
                    word.append(("lit", text[i + 1].strip("\n"), True))
                    i += 2
                elif text[i] == "$":
                    part, i = dollar(text, i, True)
                    word.append(part)
                elif text[i] == "`":
                    end = text.find("`", i + 1)
                    if end < 0:
                        raise ParseError("unclosed backtick")
                    word.append(("sub", text[i + 1:end], True))
                    i = end + 1
                else:
                    word.append(("lit", text[i], True))
                    i += 1
            if i >= size:
                raise ParseError("unclosed quote")
            i += 1
        elif c == "$":
            part, i = dollar(text, i, False)
            word = (word or []) + [part]
        elif c == "`":
            end = text.find("`", i + 1)
            if end < 0:
                raise ParseError("unclosed backtick")
            word = (word or []) + [("sub", text[i + 1:end], False)]
            i = end + 1
        elif c == "#" and word is None:
            i = text.find("\n", i)
            if i < 0:
                break
        elif text.startswith(("<(", ">("), i):
            end = closing(text, i + 2, "(", ")")
            word = (word or []) + [("sub", text[i + 2:end], True)]
            i = end + 1
        elif c in "<>" or text.startswith("&>", i):
            if word and all(kind == "lit" and part.isdigit() for kind, part, _ in word):
                word = None  # the 2 of 2>file
            end_word()
            operator = re.compile(r"&>>?|<<<|<<-?|<>|[<>]&|>>|>\||[<>]").match(text, i).group()
            i += len(operator)
            if operator in ("<<", "<<-"):
                mark = heredoc_mark(text, i)
                pending.append((commands[-1], mark.group(2).lstrip("\\"), operator == "<<-"))
                i = mark.end()
            else:
                commands[-1].redirects.append((operator, None))
        elif c in " \t":
            end_word()
            plain.append(c)
            i += 1
        else:
            separator = next((s for s in SEPARATORS if text.startswith(s, i)), None)
            if not separator:
                word = (word or []) + [("lit", c, False)]
                plain.append(c)
                i += 1
                continue
            end_word()
            plain.append(separator)
            i += len(separator)
            commands.append(Command(separator))
            if separator == "\n":
                for command, mark, tabs in pending:
                    body, i = heredoc_body(text, i, mark, tabs)
                    command.heredoc += body
                pending = []
    end_word()
    return commands, "".join(plain)


# --- Small helpers for the rules -----------------------------------------------------


def has_short(args, letter):
    """True if a group of short options such as -rf contains the letter."""
    return any(re.fullmatch(r"-[A-Za-z0-9]+", a) and letter in a for a in args)


def skip_options(args, with_value=()):
    """Drop leading options, and the values of those listed in with_value."""
    i = 0
    while i < len(args) and args[i].startswith("-") and args[i] != "-":
        if args[i] == "--":
            return args[i + 1:]
        i += 2 if args[i] in with_value else 1
    return args[i:]


def within(path, folder):
    return path.startswith(folder.rstrip("/") + "/")


# Programs that run another command: options that take a value, then how many arguments
# of their own come before that command.
WRAPPERS = {
    "sudo": (("-u", "-g", "-h", "-p", "-C", "-T", "--user", "--group"), 0),
    "doas": (("-u", "-C"), 0),
    "env": (("-u", "-C", "--unset", "--chdir"), 0),
    "timeout": (("-s", "-k", "--signal", "--kill-after"), 1),
    "nice": (("-n", "--adjustment"), 0),
    "ionice": (("-c", "-n"), 0),
    "stdbuf": (("-i", "-o", "-e"), 0),
    "nohup": ((), 0), "setsid": ((), 0), "time": (("-f", "-o"), 0),
    "command": ((), 0), "builtin": ((), 0), "exec": (("-a",), 0),
    "xargs": (("-I", "-n", "-P", "-L", "-d", "-a", "-s", "-E"), 0),
    "npx": (("-p", "--package"), 0), "bunx": ((), 0), "pnpx": ((), 0),
}
RUNNERS = {"npm", "pnpm", "yarn", "bun", "bundle", "uv", "poetry", "pipenv"}
DATABASE_TOOLS = {"prisma", "drizzle-kit", "supabase", "rails", "rake"}
SHELLS = {"bash", "sh", "zsh", "dash", "ksh"}
KEYWORDS = {"if", "then", "else", "elif", "do", "while", "until", "!", "{", "}"}
SQL_CLIENTS = {"psql", "mysql", "mariadb", "sqlite3", "sqlite", "sqlcmd", "duckdb",
               "clickhouse-client", "cockroach", "mongosh", "mongo", "pgcli", "mycli"}
DISK = re.compile(r"/dev/(sd|hd|vd|xvd|nvme|mmcblk|disk|rdisk|dm-|md|mapper/)")
FORK_BOMB = re.compile(r"([\w:]+)\s*\(\s*\)\s*\{\s*\1\s*\|\s*\1\s*&\s*\}")


class Guard:
    def __init__(self, cwd, project):
        self.cwd = cwd  # None when it is not known
        self.project = project  # None when there is none to trust, such as the home folder
        self.variables = {}  # name -> list of possible values
        self.asks, self.refusals = [], []
        self.temp = {os.path.realpath(p) for p in ("/tmp", "/var/tmp", tempfile.gettempdir())}

    def ask(self, reason):
        if reason not in self.asks:
            self.asks.append(reason)

    def refuse(self, reason):
        if reason not in self.refusals:
            self.refusals.append(reason)

    # --- Following the command -------------------------------------------------------

    def run(self, text, depth=0):
        if depth > MAX_DEPTH:
            raise ParseError("nested too deeply")
        commands, plain = lex(text)
        if FORK_BOMB.search(plain):
            self.refuse("this is a fork bomb")
        subshells, previous = [], None
        for command in commands:
            if command.before == "(":
                subshells.append((self.cwd, dict(self.variables)))
            elif command.before == ")" and subshells:
                self.cwd, self.variables = subshells.pop()
            words = [value for word in command.words for value in self.expand(word, depth)]
            for operator, word in command.redirects:
                for target in self.expand(word or [], depth):
                    if operator == "<<<":
                        command.heredoc += target + "\n"
                    elif ">" in operator and DISK.match(target):
                        self.refuse("writing to a disk device destroys what is on it")
            # Text piped in from echo, printf or cat counts as input.
            given = command.heredoc
            if command.before in ("|", "|&") and previous:
                names, heredoc = previous
                if names[:1] in (["echo"], ["printf"], ["cat"]):
                    given += heredoc + " ".join(names[1:] if names[0] != "cat" else [])
            self.step(words, given, depth)
            previous = (words, command.heredoc)

    def step(self, words, given, depth):
        """Handle shell syntax and variables, then check what is left."""
        while words and words[0] in KEYWORDS:
            words = words[1:]
        if words[:1] == ["for"] and words[2:3] == ["in"]:
            self.variables[words[1]] = words[3:] or [UNKNOWN]
            return
        if words and words[0] in ("export", "local", "declare", "readonly", "typeset"):
            words = skip_options(words[1:])
            assignments_only = True
        else:
            assignments_only = False
        prefix = []
        while words and re.match(r"\w+\+?=", words[0]):
            prefix.append(words.pop(0))
        if assignments_only or (prefix and not words):
            for assignment in prefix:
                name, value = assignment.split("=", 1)
                self.variables[name.rstrip("+")] = [UNKNOWN if name.endswith("+") else value]
            return
        if words and words[0] in ("cd", "pushd"):
            target = (skip_options(words[1:]) or [os.environ.get("HOME", UNKNOWN)])[0]
            self.cwd = None if target == "-" else self.resolve(target)
            return
        self.check(words, given, depth)

    def expand(self, word, depth):
        """The values a word can have. Usually one; more for a loop variable."""
        values, splits = [""], False
        for index, (kind, text, quoted) in enumerate(word):
            if kind == "lit":
                if index == 0 and text == "~" and not quoted:
                    text = os.environ.get("HOME", UNKNOWN)
                options = [text]
            else:
                splits = splits or not quoted
                options = self.variable(text) if kind == "var" else [self.substitute(text, depth)]
            values = [v + o for v in values for o in options][:50]
        if splits:
            values = [part for v in values for part in v.split()]
        return values

    def variable(self, text):
        match = re.fullmatch(r"(\w+)(?::?([-?])(.*))?", text, re.S)
        if not match:
            return [UNKNOWN]
        name, operator, default = match.groups()
        if name in self.variables:
            return self.variables[name]
        if name == "PWD":
            return [self.cwd or UNKNOWN]
        if os.environ.get(name):
            return [os.environ[name]]
        if operator == "-" and not re.search(r"[$`]", default):
            return [default]
        return [UNKNOWN]

    def substitute(self, text, depth):
        """Check the commands in $(...), and work out the value of a few common ones."""
        inner = Guard(self.cwd, self.project)
        inner.variables, inner.asks, inner.refusals = dict(self.variables), self.asks, self.refusals
        inner.run(text, depth + 1)
        words = text.split()
        if words[:1] == ["mktemp"] and not any("/" in w or w == "-p" for w in words[1:]):
            return os.path.join(os.path.realpath(tempfile.gettempdir()), "mktemp-folder")
        if words == ["pwd"]:
            return self.cwd or UNKNOWN
        if words == ["git", "rev-parse", "--show-toplevel"]:
            return self.project or UNKNOWN
        return UNKNOWN

    def check(self, words, given, depth):
        """Look through wrappers to the real command, then apply its rule."""
        while words:
            name, args = os.path.basename(words[0]), words[1:]
            if name == "command" and args[:1] in (["-v"], ["-V"]):
                return
            if name in WRAPPERS:
                with_value, own = WRAPPERS[name]
                if name == "xargs":  # its input becomes arguments we cannot see
                    args = [a.replace("{}", UNKNOWN) for a in args] + [UNKNOWN]
                words = skip_options(args, with_value)[own:]
                while name in ("env", "sudo") and words and re.match(r"\w+=", words[0]):
                    words = words[1:]
            elif name in RUNNERS and args[:1] and args[0] in ("exec", "dlx", "x", "run"):
                words = skip_options(args[1:])
            elif name in RUNNERS and args[:1] and args[0] in DATABASE_TOOLS:
                words = args
            else:
                break
        if not words or "--help" in args:
            return
        if name in SHELLS or name == "eval":
            if name == "eval":
                self.run(" ".join(args), depth + 1)
            elif has_short(args, "c"):
                script = skip_options(args, ("-o",))
                self.run(script[0] if script else "", depth + 1)
            elif given and (not skip_options(args) or "-s" in args):
                self.run(given, depth + 1)
            return
        if name == "ssh":
            rest = skip_options(args, ("-p", "-i", "-l", "-o", "-F", "-J", "-L", "-R", "-D"))[1:]
            self.elsewhere().run(" ".join(rest) or given, depth + 1)
            return
        inside = self.container_command(name, args)
        if inside:
            self.elsewhere().check(inside, given, depth + 1)
            return
        if name.startswith("mkfs"):
            self.refuse("formatting a disk destroys what is on it")
        elif name in SQL_CLIENTS:
            self.check_sql(" ".join(args) + "\n" + given)
        elif name in RULES:
            RULES[name](self, args)

    def elsewhere(self):
        """A guard for a command in a container or on another computer."""
        other = Guard(None, None)
        other.asks, other.refusals = self.asks, self.refusals
        return other

    @staticmethod
    def container_command(name, args):
        """The command that `docker exec` and similar run inside a container."""
        if name == "kubectl" and args[:1] == ["exec"] and "--" in args:
            return args[args.index("--") + 1:]
        if name in ("docker", "podman", "docker-compose") and "exec" in args:
            before = args[:args.index("exec")]
            if name == "docker-compose" or not before or before[0] in ("compose", "container"):
                rest = args[args.index("exec") + 1:]
                return skip_options(rest, ("-e", "-u", "-w", "--env", "--user", "--workdir",
                                           "--index"))[1:]
        return None

    # --- Files -----------------------------------------------------------------------

    def resolve(self, path):
        """The real absolute path, or None when it cannot be worked out."""
        if UNKNOWN in path or (self.cwd is None and not path.startswith("/")):
            return None
        return os.path.realpath(os.path.join(self.cwd or "/", path))

    def check_removal(self, path, filtered=False):
        """Ask unless the path is inside the project or a temporary folder. filtered: only
        some of the files in it are removed, so the project folder itself is fine too."""
        # Cut the path at the first part that is unknown or matches everything: the
        # folder in front of it is what could be emptied.
        kept = []
        for part in path.split("/"):
            if UNKNOWN in part or re.fullmatch(r"[.*?]*\*[.*?]*|\.\[.*", part):
                path = "/".join(kept) or ("/" if path.startswith("/") else ".")
                break
            kept.append(part)
        full = self.resolve(path)
        if full is None or (path == "." and UNKNOWN in "".join(kept)):
            self.ask("it deletes a folder whose path can't be worked out beforehand")
        elif self.project and (full == self.project or within(self.project, full)):
            if not (filtered and full == self.project):
                self.ask("it deletes the whole project folder or everything in it")
        elif any(within(full, folder) for folder in self.temp):
            pass
        elif self.project and within(full, self.project):
            if ".git" in full.split("/"):
                self.ask("it deletes Git history, which can't be recovered")
            elif os.path.exists(os.path.join(full, ".git")):
                self.ask(f"{full} is a Git repository of its own")
        else:
            self.ask(f"it deletes {full}, which is outside this project")

    def rm(self, args):
        if has_short(args, "r") or has_short(args, "R") or "--recursive" in args:
            options = True
            for arg in args:
                if arg == "--" and options:
                    options = False
                elif not (options and arg.startswith("-")):
                    self.check_removal(arg)

    def find(self, args):
        executes = [i for i, a in enumerate(args) if a in ("-exec", "-execdir", "-ok", "-okdir")]
        removes = "-delete" in args or any(
            os.path.basename((args[i + 1:i + 2] or [""])[0]) == "rm" for i in executes)
        if not removes:
            return
        if ".git" in args:
            self.ask("it deletes Git history, which can't be recovered")
        filtered = any(re.fullmatch(r"-i?(name|path|wholename|regex)", a) for a in args)
        folders = []
        for arg in skip_options(args) if args[:1] in (["-L"], ["-H"], ["-P"]) else args:
            if arg.startswith(("-", "(", "!")):
                break
            folders.append(arg)
        for folder in folders or ["."]:
            self.check_removal(folder, filtered)

    def dd(self, args):
        if any(a.startswith("of=") and DISK.match(a[3:]) for a in args):
            self.refuse("writing to a disk device destroys what is on it")

    def pkill(self, args):
        if "--full" in args or any(re.fullmatch(r"-[0-9a-z]*f[a-z]*", a) for a in args):
            self.refuse("pkill -f also matches unrelated programs, including this session; "
                        "stop the process by its id or port instead")

    # --- Git ---------------------------------------------------------------------------

    def git(self, args):
        folder, i = self.cwd, 0
        while i < len(args) and args[i].startswith("-"):
            if args[i] == "-C" and args[i + 1:]:
                folder = self.resolve(args[i + 1])
            i += 2 if args[i] in ("-C", "-c", "--git-dir", "--work-tree", "--namespace") else 1
        if not args[i:]:
            return
        action, args = args[i], args[i + 1:]
        if "--dry-run" in args or (action in ("push", "clean") and has_short(args, "n")):
            return
        if action == "push":
            if "--force" in args or has_short(args, "f") or "--mirror" in args or any(
                    a.startswith("+") for a in args):
                self.ask("a force push can overwrite commits on the server; "
                         "--force-with-lease is safer")
            return
        # The rest only touch local files, which do not matter in a temporary folder.
        if folder and any(within(os.path.realpath(folder), t) for t in self.temp):
            return
        everything = any(a in (".", "./", ":/", "*") for a in args)
        if action == "reset" and "--hard" in args:
            self.ask("git reset --hard discards uncommitted changes; git stash keeps them")
        elif action == "clean" and ("--force" in args or has_short(args, "f")):
            self.ask("git clean deletes files Git has no copy of; git clean -n lists them first")
        elif action == "stash" and args[:1] in (["drop"], ["clear"]):
            self.ask("it throws away stashed changes")
        elif (action == "checkout" and (everything or "--force" in args or has_short(args, "f"))
              or action == "switch" and ("--discard-changes" in args or has_short(args, "f"))
              or action == "restore" and everything and (
                  not ("--staged" in args or has_short(args, "S"))
                  or "--worktree" in args or has_short(args, "W"))):
            self.ask("it discards all uncommitted changes; git stash keeps them")

    # --- Databases -----------------------------------------------------------------------

    def check_sql(self, text):
        text = re.sub(r"--[^\n]*?(\n|$)|/\*.*?\*/", " ", text, flags=re.S) \
            if "\n" in text.strip() else text
        found = re.search(r"\bdrop\s+(database|schema|table)\b|\btruncate\s+(table\s+)?[\w\"`]"
                          r"|\bdropDatabase\s*\(", text, re.I)
        if found:
            self.ask(f"{' '.join(found.group().split()).rstrip('(')} deletes data for good; "
                     "check which database this connects to")
        for statement in re.findall(r"\bdelete\s+from\b[^;]*", text, re.I):
            if not re.search(r"\bwhere\b", statement, re.I):
                self.ask("DELETE without WHERE removes every row")

    def database_tool(self, args):
        """Reset commands of database tools. The words only need to appear in this order."""
        line = " ".join(a for a in args if a != UNKNOWN)
        if re.search(r"\bmigrate reset\b|--force-reset|--accept-data-loss"
                     r"|\bdb:(drop|reset|migrate:reset|wipe)\b|\bmigrate:(fresh|refresh|reset)\b"
                     r"|\bdb reset\b|^push\b.*--force\b|\bmanage\.py (flush|reset_db)\b", line):
            self.ask("it resets the database, which deletes its data")

    def dropdb(self, _args):
        self.ask("it deletes a database for good; check which server this connects to")

    def mysqladmin(self, args):
        if "drop" in args:
            self.dropdb(args)

    # --- Containers and cloud ----------------------------------------------------------

    def docker(self, args):
        if args[:1] == ["volume"] and args[1:2] and args[1] in ("rm", "remove", "prune"):
            self.ask("it deletes Docker volumes, which often hold databases")
        elif args[:2] == ["system", "prune"] and "--volumes" in args:
            self.ask("--volumes also deletes Docker volumes, which often hold databases")
        elif "compose" in args:
            self.compose(args)

    def compose(self, args):
        if "down" in args:
            after = args[args.index("down") + 1:]
            if "--volumes" in after or has_short(after, "v"):
                self.ask("-v also deletes the Docker volumes, which often hold databases")

    def infrastructure(self, args):
        action = (skip_options(args) or [""])[0]
        if action == "destroy" or (action == "apply" and {"-destroy", "--destroy"} & set(args)):
            self.ask("it destroys real infrastructure and the data in it")

    def gh(self, args):
        if args[:2] == ["repo", "delete"]:
            self.ask("it deletes a GitHub repository, with its issues and pull requests")

    def kubectl(self, args):
        words = [a for a in args if not a.startswith("-")]
        if "delete" in words and {"namespace", "namespaces", "ns"} & set(words):
            self.ask("it deletes a namespace and everything in it")

    def aws(self, args):
        words = [a for a in args if not a.startswith("-")]
        if "s3" in words and ("rb" in words or ("rm" in words and "--recursive" in args)):
            self.ask("it deletes files in cloud storage")


# Which rule applies to which program. Disk formatting (mkfs.*) and SQL clients are in
# Guard.check, because they match a group of names.
RULES = {
    "rm": Guard.rm, "find": Guard.find, "dd": Guard.dd, "pkill": Guard.pkill,
    "git": Guard.git,
    "dropdb": Guard.dropdb, "mysqladmin": Guard.mysqladmin,
    "prisma": Guard.database_tool, "drizzle-kit": Guard.database_tool,
    "supabase": Guard.database_tool, "rails": Guard.database_tool, "rake": Guard.database_tool,
    "php": Guard.database_tool, "artisan": Guard.database_tool,
    "python": Guard.database_tool, "python3": Guard.database_tool,
    "manage.py": lambda guard, args: guard.database_tool(["manage.py", *args]),
    "docker": Guard.docker, "podman": Guard.docker, "docker-compose": Guard.compose,
    "terraform": Guard.infrastructure, "tofu": Guard.infrastructure,
    "terragrunt": Guard.infrastructure, "pulumi": Guard.infrastructure,
    "cdk": Guard.infrastructure,
    "gh": Guard.gh, "kubectl": Guard.kubectl, "aws": Guard.aws,
}

# Used only when the command can't be read as shell text. Broad on purpose: it asks.
FALLBACK = re.compile(
    r"\brm\s+-\w*[rR]|\bpush\b.*(--force\b(?!-with)|\s-f\b)|\breset\s+--hard|\bpkill\b.*\s-\w*f"
    r"|\bdrop\s+(database|schema|table)\b|\bdropdb\b|\bmkfs|\bterraform\s+destroy"
    r"|\bvolume\s+(rm|prune)", re.I)


def project_folder(start):
    """The Git repository around start, or start itself. None for the home folder or one
    above it: being started there does not make all of it a project."""
    start = os.path.realpath(start)
    folder = start
    while not os.path.exists(os.path.join(folder, ".git")):
        if os.path.dirname(folder) == folder:
            folder = start
            break
        folder = os.path.dirname(folder)
    home = os.path.realpath(os.path.expanduser("~"))
    for candidate in (folder, start):
        if candidate != home and not within(home, candidate):
            return candidate
    return None


def judge(text, cwd, project_start=None):
    """Returns (decision, reason), where decision is allow, ask or refuse."""
    guard = Guard(os.path.realpath(cwd), project_folder(project_start or cwd))
    try:
        guard.run(text)
    except (ParseError, RecursionError):
        if FALLBACK.search(text):
            guard.ask("it may be destructive, and the guard could not read it reliably")
    if guard.refusals:
        return "refuse", "; ".join(guard.refusals)
    if guard.asks:
        return "ask", "; ".join(guard.asks)
    return "allow", ""


def main():
    if os.environ.get("COMMAND_GUARD_DISABLE") == "1":
        return 0
    try:
        event = json.load(sys.stdin)
        decision, reason = judge(event["tool_input"]["command"], event.get("cwd") or os.getcwd(),
                                 os.environ.get("CLAUDE_PROJECT_DIR"))
    except Exception as error:  # a broken guard must not stop all work, but must be seen
        print(json.dumps({"systemMessage": f"Command guard failed and was skipped: {error!r}"}))
        return 0
    if decision == "refuse":
        print(f"Blocked by the command guard: {reason}.", file=sys.stderr)
        return 2
    if decision == "ask":
        print(json.dumps({"hookSpecificOutput": {
            "hookEventName": "PreToolUse",
            "permissionDecision": "ask",
            "permissionDecisionReason": f"Command guard: {reason}.",
        }}))
    return 0


if __name__ == "__main__":
    sys.exit(main())
