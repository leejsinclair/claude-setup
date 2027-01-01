#!/usr/bin/env bash
# Fast tests. They use a temporary HOME and stand-ins for claude, specify and npx,
# so they need no network and do not touch your setup.
# shellcheck disable=SC2016  # stand-in scripts and Markdown fences are meant literally
set -uo pipefail
ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
export HOME="$T/home" NO_COLOR=1
unset CLAUDE_CONFIG_DIR
# Fixed versions, so that nothing is looked up over the network.
export SPECKIT_VERSION=1.5.1 COMPANION_VERSION=0.45.0 TDD_VERSION=0.3.0
mkdir -p "$HOME" "$T/bin"
export PATH="$T/bin:$PATH"
git config --global user.email test@example.com
git config --global user.name Test
fails=0
check() { # check NAME COMMAND...
  local name=$1; shift
  if "$@" >"$T/log" 2>&1; then echo "ok    $name"; else echo "FAIL  $name"; sed 's/^/      /' "$T/log"; fails=$((fails + 1)); fi
}
exits() { local want=$1 got=0; shift; "$@" || got=$?; [[ $got == "$want" ]] || { echo "exit $got, wanted $want"; return 1; }; }
hook() { printf '%s' "$2" | "$ROOT/plugin/hooks/$1"; }
cmd() { jq -n --arg c "$1" '{tool_input: {command: $c}}'; }
edit() { jq -n --arg f "$1" '{tool_input: {file_path: $f}}'; }

# shellcheck source=/dev/null
source "$ROOT/lib/common.sh"

# --- settings merge
echo '{"model":"a","theme":"t","nested":{"x":1,"y":1}}' >"$T/defaults"
echo '{"model":"mine","nested":{"y":2},"hooks":{"Stop":[]}}' >"$T/existing"
check "merge: existing values win, missing ones are added" \
  jq -e '. == {model:"mine",theme:"t",nested:{x:1,y:2},hooks:{Stop:[]}}' <(merge_settings "$T/defaults" "$T/existing")
echo '{"a":1}' >"$T/keep"
write_json "$T/keep" <<<'not json' 2>/dev/null
check "write_json: bad input leaves the file alone" jq -e '.a == 1' "$T/keep"

# --- latest version
git init -q "$T/tags"
git -C "$T/tags" commit -q --allow-empty -m x
for t in v0.9.0 v0.10.0 v0.11.0-rc1 ext-v2.0.0; do git -C "$T/tags" tag "$t"; done
check "latest: highest release, by version order, for that prefix" [ "$(latest_version "$T/tags" v)" = 0.10.0 ]
check "latest: nothing when the repository cannot be read" [ -z "$(latest_version "$T/missing" v)" ]

# --- piped from curl: a stand-in download of this checkout
mkdir -p "$T/curl"
tar -czf "$T/repo.tar.gz" -C "$ROOT/.." --exclude=.git "$(basename "$ROOT")"
printf '#!/bin/sh\ncat "%s"\n' "$T/repo.tar.gz" >"$T/curl/curl"
chmod +x "$T/curl/curl"
piped() { (cd "$T" && PATH="$T/curl:$PATH" XDG_DATA_HOME="$T/data" TMPDIR="$T/curl" bash -s -- "$@" <"$ROOT/setup.sh"); }
check "piped dry run: runs the downloaded setup" piped machine --dry-run
check "piped dry run: installs no copy" [ ! -e "$T/data" ]
check "piped dry run: removes the download" [ "$(ls "$T/curl")" = curl ]

# --- duplicate hooks
cat >"$T/dup" <<'J'
{"other": 1, "hooks": {
  "PreToolUse": [
    {"matcher": "Edit", "hooks": [{"type": "command", "command": "gate", "timeout": 35}]},
    {"matcher": "Edit", "hooks": [{"type": "command", "command": "gate", "timeout": 35, "__speckit_event__": true}]},
    {"matcher": "Bash", "hooks": [{"type": "command", "command": "gate", "timeout": 35}]}],
  "Stop": [{"hooks": [{"type": "command", "command": "a"}, {"type": "command", "command": "b"}]}]}}
J
check "dedupe: keeps the marked copy, other matchers and other settings" jq -e '
  .other == 1 and (.hooks.PreToolUse | length == 2) and .hooks.PreToolUse[0].hooks[0].__speckit_event__
  and .hooks.PreToolUse[1].matcher == "Bash" and (.hooks.Stop[0].hooks | length == 2)' <(dedupe_hooks "$T/dup")
check "dedupe: a file without hooks is unchanged" jq -e '. == {a:1}' <(dedupe_hooks "$T/keep")

# --- command guard: all cases in one process, then the hook as Claude Code starts it
check "guard: every case in guard_cases.py" python3 "$ROOT/tests/guard_cases.py"
GUARD=$(jq -r '.hooks.PreToolUse[0].hooks[0].command' "$ROOT/plugin/hooks/hooks.json")
guard() { cmd "$1" | CLAUDE_PLUGIN_ROOT="$ROOT/plugin" /bin/bash -c "$GUARD"; }
check "guard hook: refuses pkill -f" exits 2 guard 'pkill -f node'
check "guard hook: asks about a folder outside the project" jq -e '.hookSpecificOutput
  | .permissionDecision == "ask" and .hookEventName == "PreToolUse"' <(guard 'sudo rm -rf /var/lib/x')
check "guard hook: says nothing about a normal command" [ -z "$(guard 'rm -rf "$(mktemp -d)"; ls')" ]
check "guard hook: can be turned off" env COMMAND_GUARD_DISABLE=1 python3 "$ROOT/plugin/hooks/guard.py" <<<"$(cmd 'pkill -f node')"
check "guard hook: bad input is reported, not blocked" jq -e '.systemMessage | test("skipped")' \
  <(python3 "$ROOT/plugin/hooks/guard.py" <<<'not json')
mkdir "$T/empty"
check "guard hook: without python3 it steps aside and says so" jq -e '.systemMessage | test("python3")' \
  <(PATH="$T/empty" /bin/bash -c "$GUARD")

# --- Mermaid check
printf '```mermaid\ngraph TD\n```\n' >"$T/d.md"
echo '# none' >"$T/n.md"
stub() { printf '#!/usr/bin/env bash\n%s\n' "$2" >"$T/bin/$1"; chmod +x "$T/bin/$1"; }
stub npx 'echo "Error: Parse error on line 4:"; exit 1'
check "Mermaid: a syntax error blocks" exits 2 hook check-mermaid.sh "$(edit "$T/d.md")"
check "Mermaid: a file without diagrams is skipped" exits 0 hook check-mermaid.sh "$(edit "$T/n.md")"
stub npx 'echo "Error: Tried to find the browser"; exit 1'
check "Mermaid: a missing browser does not block" exits 0 hook check-mermaid.sh "$(edit "$T/d.md")"
check "Mermaid: a missing browser is reported" jq -e '.systemMessage | test("browser")' <(hook check-mermaid.sh "$(edit "$T/d.md")")

# --- project setup, with stand-ins
stub code 'exit 0'
stub claude 'case "$*" in *"list --json"*) echo "[]" ;; esac'
# This specify "cancels" every install, and like the real one still exits 0.
stub specify 'case "$*" in
  --version) echo "specify 1.5.1" ;;
  init*) mkdir -p .specify; echo "{\"speckit_version\":\"1.5.1\"}" >.specify/init-options.json ;;
  *"list --json"*) echo "[]" ;;
esac'
mkdir "$T/p1" "$T/p2" "$T/p3"
check "project: a cancelled extension install is a failure" exits 1 "$ROOT/setup.sh" project "$T/p1"
check "project: and it is named" bash -c '"$1" project "$2" --force 2>&1 | grep -q "extension companion .* was not installed"' _ "$ROOT/setup.sh" "$T/p1"

# This one works.
stub specify 'case "$*" in
  --version) echo "specify 1.5.1" ;;
  init*) mkdir -p .specify .claude; echo "{\"speckit_version\":\"1.5.1\"}" >.specify/init-options.json ;;
  *"list --json"*) cat ".specify/$1.json" 2>/dev/null || echo "[]" ;;
  *" add "*) read -r a; [[ $1 == preset || $a == y ]] || exit 0
    v=$(grep -oE "[0-9]+\.[0-9]+\.[0-9]+" <<<"$5" | tail -n1); f=.specify/$1.json; [[ -f $f ]] || echo "[]" >$f
    jq --arg i "$3" --arg v "$v" ". + [{id:\$i,version:\$v}]" $f >$f.n && mv $f.n $f ;;
esac'
snapshot() { (cd "$1" && find . -type f -not -path './.git/index' -print0 | sort -z | xargs -0 sha256sum; find . | sort); }
before=$(snapshot "$T/p2"; snapshot "$HOME")
check "all --dry-run succeeds" "$ROOT/setup.sh" "$T/p2" --dry-run
check "all --dry-run writes nothing" [ "$before" = "$(snapshot "$T/p2"; snapshot "$HOME")" ]

check "project: succeeds" "$ROOT/setup.sh" project "$T/p2" --no-reviews
check "project: both extension and preset installed" jq -es 'map(length) == [2,1]' "$T/p2/.specify/extension.json" "$T/p2/.specify/preset.json"
check "project: local settings are ignored by git" git -C "$T/p2" check-ignore -q .claude/settings.local.json
before=$(snapshot "$T/p2")
check "project: second run succeeds" "$ROOT/setup.sh" project "$T/p2" --no-reviews
check "project: second run changes nothing" [ "$before" = "$(snapshot "$T/p2")" ]

# The doctor when no latest version can be looked up, as when offline.
offline_doctor() {
  GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0="url.$T/missing/.insteadOf" GIT_CONFIG_VALUE_0=https://github.com/ \
    COMPANION_VERSION=latest TDD_VERSION=latest "$ROOT/setup.sh" doctor "$1" 2>&1 || true
}
mkdir -p "$T/bare/.specify"
offline_doctor "$T/bare" >"$T/bare.out"
offline_doctor "$T/p2" >"$T/p2.out"
check "doctor offline: missing parts are still reported" bash -c \
  'grep -q "extension companion is not installed" "$1" && grep -q "preset integrated-tdd is not installed" "$1"' _ "$T/bare.out"
check "doctor offline: installed parts are not called old" bash -c \
  'grep -q "ok .*preset integrated-tdd 0.3.0" "$1" && ! grep -q "older than yes" "$1"' _ "$T/p2.out"

# An upgrade is forced over what a preset rewrote, but not over an edit by hand.
stub specify 'case "$*" in
  --version) echo "specify 1.5.1" ;;
  "integration upgrade"*) echo "$*" >upgrade-args ;;
  *"list --json"*) cat ".specify/$1.json" 2>/dev/null || echo "[]" ;;
esac'
mkdir -p "$T/p4/.specify/integrations" "$T/p4/.specify/presets" "$T/p4/.claude/skills/speckit-plan"
(
  cd "$T/p4" || exit 1
  echo '{"speckit_version":"1.5.0"}' >.specify/init-options.json
  echo a >.claude/skills/speckit-plan/SKILL.md; echo b >template.md
  sha256sum .claude/skills/speckit-plan/SKILL.md template.md |
    jq -Rn '{files: ([inputs | split("  ") | {(.[1]): .[0]}] | add)}' >.specify/integrations/claude.manifest.json
  echo '{"presets":{"p":{"registered_skills":{"claude":["speckit-plan"]}}}}' >.specify/presets/.registry
  echo changed >.claude/skills/speckit-plan/SKILL.md
)
for part in extension:companion:0.45.0 extension:integrated-tdd:0.3.0 preset:integrated-tdd:0.3.0; do
  IFS=: read -r kind id v <<<"$part"; f="$T/p4/.specify/$kind.json"; [[ -f $f ]] || echo '[]' >"$f"
  jq --arg i "$id" --arg v "$v" '. + [{id:$i,version:$v}]' "$f" >"$f.n" && mv "$f.n" "$f"
done
check "upgrade: succeeds over preset changes" "$ROOT/setup.sh" project "$T/p4" --no-reviews --upgrade
check "upgrade: and is forced" grep -q -- --force "$T/p4/upgrade-args"
echo mine >"$T/p4/template.md"
check "upgrade: an edit by hand is named" bash -c '"$1" project "$2" --no-reviews --upgrade --force 2>&1 | grep -q "generated them: template.md"' _ "$ROOT/setup.sh" "$T/p4"
check "upgrade: and is not forced over" bash -c '! grep -q -- --force "$1"' _ "$T/p4/upgrade-args"

git -C "$T/p3" init -q
mkdir "$T/p3/.claude"; echo '{}' >"$T/p3/.claude/settings.json"
check "project: stops on uncommitted .claude changes" exits 1 "$ROOT/setup.sh" project "$T/p3" --no-reviews
check "project: and changed nothing" [ ! -e "$T/p3/.specify" ]
check "project: refuses the home folder" exits 1 "$ROOT/setup.sh" project "$HOME"
check "arguments: an unknown option is refused" exits 2 "$ROOT/setup.sh" --nope

# --- code quality: the checker, then what project setup writes
check "quality: every case in quality_cases.py" python3 "$ROOT/tests/quality_cases.py"
# Spec Kit and its extensions look installed already.
stub specify 'case "$*" in
  --version) echo "specify 1.5.1" ;;
  init*) mkdir -p .specify; echo "{\"speckit_version\":\"1.5.1\"}" >.specify/init-options.json ;;
  *"list --json"*) echo "[{\"id\":\"companion\",\"version\":\"0.45.0\"},{\"id\":\"integrated-tdd\",\"version\":\"0.3.0\"}]" ;;
esac'
stub npm 'case "$1" in init) echo "{\"scripts\":{}}" >package.json ;; *) echo "$*" >>npm.log ;; esac'
project() { "$ROOT/setup.sh" project "$1" --no-reviews "${@:2}"; }
mkdir "$T/node" "$T/py" "$T/own"
check "quality: node setup succeeds" project "$T/node" --with node
check "quality: installs ESLint, its security plugin and TypeScript" \
  grep -q 'install -D eslint@.*eslint-plugin-security.*typescript-eslint.*typescript@' "$T/node/npm.log"
check "quality: writes the configs and a lint script" bash -c \
  'cd "$1" && grep -q security eslint.config.mjs && jq -e .scripts.lint package.json && [[ -f tsconfig.json && ! -e ruff.toml ]]' _ "$T/node"
check "quality: writes a Markdown lint config" grep -q MD013 "$T/node/.markdownlint-cli2.yaml"
check "quality: ignores node_modules" git -C "$T/node" check-ignore -q node_modules/x
check "quality: adds the rules and an executable git hook" bash -c \
  '[[ -f $1/.claude/rules/coding-standards.md && -f $1/.claude/rules/documentation.md && -x $1/.git/hooks/pre-commit ]]' _ "$T/node"
echo mine >"$T/node/.claude/rules/documentation.md"
before=$(snapshot "$T/node")
check "quality: second run succeeds" project "$T/node"
check "quality: second run changes nothing" [ "$before" = "$(snapshot "$T/node")" ]
check "quality: and keeps an edited rule" grep -qx mine "$T/node/.claude/rules/documentation.md"
echo 'x = 1' >"$T/py/a.py"
check "quality: python setup succeeds" project "$T/py"
check "quality: writes a Ruff config with the security rules" grep -q '"S"' "$T/py/ruff.toml"
git -C "$T/own" init -q
echo '{}' >"$T/own/package.json"
echo 'export default []' >"$T/own/eslint.config.js"
printf '[tool.ruff]\n' >"$T/own/pyproject.toml"
echo '{}' >"$T/own/.markdownlint.json"
echo 'mine' >"$T/own/.git/hooks/pre-commit"
check "quality: setup with existing configs succeeds" project "$T/own"
check "quality: and leaves them and the git hook alone" bash -c \
  'cd "$1" && [[ ! -e npm.log && ! -e ruff.toml && ! -e eslint.config.mjs && ! -e .markdownlint-cli2.yaml && $(<.git/hooks/pre-commit) == mine ]]' _ "$T/own"

# --- repository
check "user settings hold no machine-specific parts" jq -e 'has("autoMode") or has("env") or has("extraKnownMarketplaces") | not' "$ROOT/user/settings.json"
check "user settings hold no local paths" bash -c '! grep -q /home/ "$1"' _ "$ROOT/user/settings.json"

echo
if ((fails)); then echo "$fails test(s) failed"; exit 1; fi
echo "all tests passed"
