# claude-setup

One script that sets up Claude Code on a Linux or WSL machine (Debian-based or Arch-based), and
[Spec Kit](https://github.com/github/spec-kit) in a project.

## Use

On a new machine, from inside the project folder:

```sh
curl -fsSL https://raw.githubusercontent.com/leejsinclair/claude-setup/main/setup.sh | bash -s -- .
```

From a checkout:

```sh
./setup.sh [DIR]            # this machine, then the project
./setup.sh machine          # this machine only
./setup.sh project [DIR]    # the project only
./setup.sh doctor [DIR]     # report problems, change nothing
```

### Machine or project?

Setup has two halves. Running `setup.sh` without a command does both, machine first.

| | `machine` | `project` |
|---|---|---|
| Sets up | This computer, for your user | One project folder |
| Run it | Once per computer | Once per project |
| Changes | Your home folder and installed tools | Files in that folder, which you then commit |

`project` needs the tools that `machine` installs, so on a new computer run `machine`
first, or both together. [What you get](#what-you-get) lists what each one installs.

### Options

| Option | Effect |
|---|---|
| `--with grill` | Also install [grill-specify](https://github.com/leejsinclair/speckit-grill-specify) |
| `--with node`, `--with python` | Set up linting although the folder has no `package.json` or Python files yet |
| `--no-reviews` | Leave out the SonarQube and Strata review plugins |
| `--upgrade` | Update older parts: Spec Kit and Companion to their latest release, the rest to `versions.env` |
| `--force` | Continue although `.claude` or `.specify` has uncommitted changes |
| `--dry-run` | Show what would change |
| `--yes` | Install system packages without asking |

It is safe to run again: what is already in place is left alone. It never commits.

Afterwards, log in once per machine: run `claude`, `gh auth login`, and `sonar auth login`
if you use SonarQube.

## What you get

### Machine

- git, curl, jq, python3 and unzip if missing, with `apt` (Debian, Ubuntu) or `pacman`
  (Arch). On other distributions, the script lists what to install.
- uv, Claude Code and the `specify` CLI, each at its latest release
- [lizard](https://github.com/terryyin/lizard), [Ruff](https://docs.astral.sh/ruff/) and,
  if npm is there, [jscpd](https://jscpd.dev/)
- [coding standards](user/rules/coding-standards.md) on cohesion and coupling, as a user
  rule for every project
- [documentation rule](user/rules/documentation.md): [Diátaxis](https://diataxis.fr/) for
  Markdown that explains a repository or a feature, not for Spec Kit files
- defaults from `user/settings.json`; values already on the machine win, and the old file
  is backed up
- plugins: `lee-toolkit` (this repo), [micro-kanban](https://github.com/leejsinclair/speckit-mod-micro-kanban), `frontend-design`
- skills: [research](https://github.com/Weizhena/deep-research-skills) and [find-skills](https://github.com/vercel-labs/skills)
- VS Code extensions: Claude Code and SpecKit Companion

### Project

- Spec Kit for Claude Code, from the installed `specify`
- [SpecKit Companion](https://github.com/alfredoperez/speckit-companion), latest release
- [Integrated TDD](https://github.com/leejsinclair/speckit-tdd-integrated), as extension and preset
- [sonar-review](https://github.com/leejsinclair/sonarhook) and
  [strata-review](https://github.com/leejsinclair/strata-setup), for you only. They skip
  the review when their server is not running. Setting up those servers is described in
  their own repositories.

- linting for Node and Python, the coding standards and documentation rule in
  `.claude/rules/`, and a git pre-commit hook. See [Code quality](#code-quality)

### On a less powerful PC

SonarQube and a Strata model need a fair amount of memory. Neither review ever blocks
Claude because its server is missing: the review is skipped with a notice.

| To | Do this |
|---|---|
| Leave the review plugins out | Add `--no-reviews` |
| Turn one off after installing it | Set `SONAR_REVIEW_DISABLE=1` or `STRATA_REVIEW_DISABLE=1` |
| Wait less for a slow SonarQube | Set `SONAR_REVIEW_MAX_WAIT` in seconds (default 240) |

The plugins are installed per PC, so leaving them out here does not affect your other
machines.

### The `lee-toolkit` plugin

To install only the plugin: `/plugin install lee-toolkit --marketplace leejsinclair/claude-setup`

| Part | What it does |
|---|---|
| `guard.py` | Asks you before destructive shell commands. See [Guard rails](#guard-rails) |
| `check-mermaid.sh` | Reports syntax errors in the Mermaid diagrams of edited Markdown files. Needs Node.js |
| `quality.py` | Reports new lint, complexity and duplication problems. See [Code quality](#code-quality) |
| `/lee-toolkit:pr-create` | Commits, pushes and opens a pull request |

## How it works, and why

```mermaid
flowchart LR
  repo["claude-setup<br/>script, versions to use,<br/>settings, lee-toolkit"]
  other["Other repositories<br/>Spec Kit, extensions,<br/>review plugins, skills"]
  home["Your home folder<br/>applies to every project"]
  proj["A project folder<br/>.claude and .specify, committed"]
  repo -- "setup.sh machine" --> home
  repo -- "setup.sh project" --> proj
  other --> home
  other --> proj
```

This repo holds only what is personal: the script, your settings, and your own hooks and
skills. Everything else is installed from the repository that maintains it.

### Where things are kept

- **Your hooks and skills are a plugin.** One `claude plugin update` brings a fix made here
  to every project on that PC, without copying files into each one.
- **Generated Spec Kit files are committed in each project, not stored here.** `specify`
  creates them to match its version and the project's extensions. A copy here would go out
  of date. Committing them means a fresh clone works, and an upgrade shows up as a diff
  you can review.
- **Settings are merged, not linked.** Claude Code rewrites `~/.claude/settings.json`
  itself, so a link would put machine-specific changes into this public repo. Values
  already on the machine win, so running the script never undoes a choice you made there.
- **The review plugins are installed per project and per PC.** They depend on servers that
  not every PC can run, so the choice is not committed for other machines to inherit.

### How the script behaves

- **Spec Kit and Companion follow their latest release.** They release several times a
  month, so pins here would need constant updates. If a release breaks something, hold the
  version back for one run: `SPECKIT_VERSION=1.5.1 ./setup.sh` (or `COMPANION_VERSION`).
  This does not downgrade what is already installed. When the latest version can't be
  looked up, for example offline, what is installed stays and the script says so.
- **Integrated TDD, grill-specify and the third-party skills are pinned** in
  `versions.env`, so changing them is deliberate. uv, Claude Code and the plugins are not
  pinned: they install at their latest version.
- **Older parts are reported, not upgraded,** unless you add `--upgrade`. An upgrade
  rewrites files in the project, so you choose when.
- **A Spec Kit upgrade is forced only over preset changes.** Integrated TDD rewrites some
  skills, which `specify` would otherwise refuse to replace. If you edited a generated file
  yourself, the script names it and does not force the upgrade.
- **It stops if `.claude` or `.specify` has uncommitted changes, and never commits.** Its
  own changes then stay separate from yours and easy to review.
- **It checks what was really installed.** `specify extension add` reports success even
  when the install was cancelled, so the script reads the installed version afterwards.
- **It removes duplicate hooks.** Some projects had the Integrated TDD check registered
  twice, so it ran twice for every edit.

### What happens while Claude works

```mermaid
sequenceDiagram
  actor You
  participant Claude
  participant Checks

  You->>Claude: Prompt
  Note over Claude,Checks: Companion records the start

  loop While Claude works
    alt Shell command
      Claude->>Checks: Command guard, before it runs
      Checks-->>Claude: Allowed, refused, or asks you first
    else File edit
      Claude->>Checks: TDD gate, before the edit
      Checks-->>Claude: Allowed, or refused
      Claude->>Checks: Mermaid, lint and complexity checks, after the edit
      Checks-->>Claude: Errors to fix, if any
    end
  end

  Claude->>Checks: Duplication check (Claude waits)
  Checks-->>Claude: New copies to remove, if any
  Note over Claude,Checks: Companion records the finish
  Claude->>Checks: SonarQube review (Claude waits)
  Checks-->>Claude: Serious issues to fix, if any
  Claude-)Checks: Strata review (background)
  Claude->>You: Your turn
  Checks--)Claude: Strata hints later, if any
```

The end-of-turn steps start together; the diagram lists them one by one.

| When | What runs | Can it stop Claude? |
|---|---|---|
| You send a prompt | Companion | No, it records that a step started |
| Before a shell command | Command guard | Yes, it asks you before a destructive command and refuses a few |
| Before an edit | Integrated TDD gate | Yes, when a task is marked complete without passing its checks, or the plan or evidence files it relies on would be damaged |
| After an edit | Mermaid check | It sends syntax errors back to be fixed |
| After an edit | ESLint or Ruff, and lizard | It sends new problems back to be fixed |
| End of a turn | jscpd | It sends newly copied code back, once |
| End of a turn | Companion | No, it records that a step finished |
| End of a turn | SonarQube review | Claude waits for it, and is asked to fix serious issues |
| End of a turn | Strata review | No, it runs in the background and sends hints |

When a tool or server is missing, the command guard, the Mermaid and code quality checks and both
reviews step aside. They are
there to help, and a helper that fails for unrelated reasons soon gets switched off.

The TDD gate does the opposite: if it cannot read the evidence, it refuses. Its purpose is
that no task counts as complete without proof, so "could not check" must not pass.

### Guard rails

The command guard stops the mistakes that can't be undone and leaves ordinary work alone.

| | Asks you first | Runs without asking |
|---|---|---|
| Files | `rm -rf` outside the project and temporary folders, on `.git`, on everything in the project, or on a path it can't work out. The same for `find -delete` | `rm -rf dist`, `rm -rf /tmp/work` |
| Git | `push --force`, `reset --hard`, `clean -f`, discarding all changes, dropping a stash | `push --force-with-lease`, restoring one file |
| Databases | `DROP DATABASE`, `DROP SCHEMA`, `DROP TABLE`, `TRUNCATE`, `DELETE` without `WHERE`, `dropdb`, and the reset commands of Prisma, Drizzle, Supabase, Rails, Django and Laravel | The same words in a commit message, a search, or a migration file being written |
| Docker | Deleting volumes, including `compose down -v` | `compose down`, `image prune` |
| Cloud | `terraform destroy` and similar, `gh repo delete`, deleting a Kubernetes namespace or an S3 bucket | Everything else |

It refuses outright what has almost no valid use here: formatting or overwriting a disk,
a fork bomb, and `pkill -f`, which also stops unrelated programs.

- **It asks instead of refusing** because you do sometimes need to reset a development
  database. When nobody is there to answer, the command does not run.
- **It asks rarely** because frequent questions get approved without reading. Replaying
  about 5,600 commands from earlier sessions, it stopped 7, all of them correctly.
- **It adds to Claude Code's own checks.** Claude Code already asks before `rm` on the home
  or project folder, and auto mode blocks some of the Git commands. The guard works the
  same in every permission mode, and covers databases and Docker too.

It is a safety net, not a security boundary. It reads the command, so it can't see what a
script does, or SQL sent by your application or an MCP tool. Two habits protect you more:

- Keep production credentials out of a local `.env`. Claude can't delete what it can't reach.
- Keep a backup that the credentials on this PC can't delete, and try restoring it once.

To turn the guard off, start Claude with `COMMAND_GUARD_DISABLE=1`.

## Code quality

The repository you work in decides the rules. Only problems that are not already in the
last commit are reported, so old code is not dragged into a small change. The generated
files in `.specify/` and `.claude/` are not checked.

| Check | Runs when | Configure it in |
|---|---|---|
| ESLint | The repository has ESLint installed and configured | Its ESLint config |
| Ruff | The repository has a Ruff config | `ruff.toml` or `pyproject.toml` |
| lizard: complexity over 15, functions over 100 lines | Always | `QUALITY_CCN`, `QUALITY_LENGTH`, `whitelizard.txt` |
| jscpd: copied code | The repository has a commit | `.jscpd.json` |

Claude runs them after each edit (jscpd at the end of a turn), and the git pre-commit hook
runs them on what you staged. Skip the hook once with `git commit --no-verify`. Turn all
checks off with `QUALITY_DISABLE=1`.

`setup.sh project` fills gaps and never changes a config you have:

- **Node** (a `package.json`, or `--with node`): without an ESLint or Biome config, it
  installs ESLint, `typescript-eslint`, `eslint-plugin-security` and TypeScript 6, and
  writes `eslint.config.mjs`, `tsconfig.json` and a `lint` script. TypeScript stays at 6
  because `typescript-eslint` does not support 7 yet.
- **Python** (`.py` files, `pyproject.toml` and the like, or `--with python`): without a
  Ruff, Flake8 or Pylint config, it writes `ruff.toml` with the security rules.
- **Git hook:** local to your clone, so run `project` again in a new clone. If the project
  already manages its hooks, the script prints the line to add instead.

## Where things belong

| What | Where |
|---|---|
| A hook or skill for every project | `plugin/` here. Raise the version in `plugin.json`, push, then run `claude plugin marketplace update claude-setup` and `claude plugin update lee-toolkit@claude-setup` |
| A hook or skill for one project | That project's `.claude/`, committed there |
| The generated `speckit-*` skills | Committed in each project; never edit or copy them here |
| A new version of Integrated TDD or grill-specify | `versions.env`, then `./setup.sh project DIR --upgrade` |
| Your own settings | `user/settings.json` |
| Your coding standards and documentation rule | `user/rules/`, then `./setup.sh machine --upgrade` |
| Secrets | Never here. Use each project's `.env` |

## Lint and test

```sh
pre-commit install           # once per clone: lint changed files at each commit
pre-commit run --all-files   # lint every shell, Python and Markdown file now
tests/run.sh                 # seconds, no network
tests/clean-machine.sh       # full run in an Ubuntu container
tests/clean-machine.sh arch  # the same on Arch
```

If you don't have pre-commit: `uv tool install pre-commit`. CI runs the same linters and tests.

## Licence

MIT.
