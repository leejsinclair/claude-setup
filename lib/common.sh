# shellcheck shell=bash
# Helpers shared by the other files.

step() { printf '\n== %s\n' "$*"; }
ok() { printf '  ok       %s\n' "$*"; }
changed() { printf '  changed  %s\n' "$*"; }
warn() { printf '  warning  %s\n' "$*" >&2; }
die() { printf 'error: %s\n' "$*" >&2; exit 1; }
have() { command -v "$1" >/dev/null 2>&1; }

# run DESCRIPTION COMMAND...: run a changing command, or only name it in a dry run.
# Its output is shown only if it fails.
run() {
  local what=$1 out; shift
  if [[ -n $DRY_RUN ]]; then printf '  would    %s\n' "$what"; return 0; fi
  if out=$("$@" 2>&1 </dev/null); then
    changed "$what"
  else
    printf '%s\n' "$out" | tail -n 25 >&2
    warn "failed: $what"
    return 1
  fi
}

confirm() {
  local answer
  [[ -n $ASSUME_YES ]] && return 0
  { true </dev/tty; } 2>/dev/null || return 1
  read -r -p "  $1 [y/N] " answer </dev/tty
  [[ $answer == [yY]* ]]
}

# version_lt A B: true when A is older than B.
version_lt() { [[ $1 != "$2" && $(printf '%s\n%s\n' "$1" "$2" | sort -V | head -n1) == "$1" ]]; }

# latest_version REPO PREFIX: highest X.Y.Z among the tags named PREFIXX.Y.Z, or nothing.
# Pre-releases do not match. git is used because the GitHub API limits anonymous calls.
latest_version() {
  git ls-remote --tags --refs "$1" "$2*" 2>/dev/null </dev/null |
    sed -n "s|.*refs/tags/$2\([0-9]*\.[0-9]*\.[0-9]*\)$|\1|p" | sort -V | tail -n1 || true
}

# resolve_version NAME REPO PREFIX: replace "latest" in the variable NAME with a version.
# It is left empty when the repository cannot be reached.
resolve_version() {
  local -n wanted=$1
  [[ $wanted == latest ]] || return 0
  wanted=$(latest_version "$2" "$3")
  [[ -n $wanted ]] || warn "could not look up the latest version in $2"
}

# write_json FILE: replace FILE with stdin, keeping the old file if stdin is not JSON.
write_json() {
  local tmp; tmp=$(mktemp "$1.XXXXXX")
  if jq -e . >"$tmp"; then
    [[ -f $1 ]] && chmod --reference="$1" "$tmp"
    mv "$tmp" "$1"
  else
    rm -f "$tmp"; return 1
  fi
}

# merge_settings DEFAULTS EXISTING: print the merge. Existing values win.
merge_settings() { jq -s '.[0] * .[1]' "$1" "$2"; }

# dedupe_hooks FILE: print FILE without repeated hooks (same event, matcher and hook).
# Of each set, the copy that Spec Kit marked as its own is kept.
dedupe_hooks() {
  jq '
    def marked: .__speckit_event__ == true;
    if .hooks then .hooks |= map_values(
      . as $groups
      | [ range(length) as $i | $groups[$i] as $g | range($g.hooks | length) as $j | $g.hooks[$j] as $h
          | {i: $i, j: $j, marked: ($h | marked), key: [$g.matcher, ($h | del(.__speckit_event__))]} ] as $all
      | ($all | group_by(.key) | map(sort_by([(.marked | not), .i, .j]) | .[0] | [.i, .j])) as $keep
      | [ range(length) as $i | $groups[$i]
          | .hooks |= [ range(length) as $j | select($keep | index([[$i, $j]])) | .[$j] ]
          | select(.hooks | length > 0) ]
    ) else . end' "$1"
}

count_hooks() { jq '[.hooks // {} | .[][] | .hooks[]] | length' "$@"; }

specify_version() { specify --version 2>/dev/null | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -n1; }

# installed_version extension|preset ID: version in the current project, or nothing.
installed_version() {
  specify "$1" list --json 2>/dev/null </dev/null |
    jq -r --arg id "$2" '.[] | select(.id == $id) | .version' 2>/dev/null || true
}
