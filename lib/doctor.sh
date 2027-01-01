# shellcheck shell=bash
# Read-only report. Exits 1 when something needs attention.

doctor() {
  local problems=0 tool version cli clean kind id want rule
  problem() { printf '  problem  %s\n' "$*"; problems=$((problems + 1)); }
  note() { printf '  note     %s\n' "$*"; }

  # check_part KIND ID VERSION REQUIRED
  # Being behind Companion's latest release is only a note, as that happens often.
  check_part() {
    version=$(installed_version "$1" "$2")
    if [[ -z $version ]]; then
      [[ -z $4 ]] || problem "$1 $2 is not installed"
    elif version_lt "$version" "$3"; then
      if [[ $2 == companion ]]; then note "$1 $2 $version is older than $3; --upgrade updates it"
      else problem "$1 $2 $version is older than $3"; fi
    else ok "$1 $2 $version"; fi
  }

  step "Tools"
  for tool in git curl jq python3 unzip uv claude specify; do
    if have "$tool"; then ok "$tool"; else problem "$tool is missing"; fi
  done
  have jq || return 1
  have npx || note "Node.js is missing: the Mermaid check is off"
  if have specify; then
    resolve_version SPECKIT_VERSION "$SPECKIT_REPO" v
    version=$(specify_version)
    if version_lt "$version" "$SPECKIT_VERSION"; then
      note "specify $version is older than $SPECKIT_VERSION; --upgrade updates it"
    fi
  fi

  step "Code quality"
  for tool in lizard ruff claude-quality; do
    if have "$tool"; then ok "$tool"; else problem "$tool is missing"; fi
  done
  for tool in jscpd markdownlint-cli2; do
    if have "$tool"; then ok "$tool"; elif have npm; then problem "$tool is missing"
    else note "$tool needs Node.js: its check is off"; fi
  done

  step "Rules"
  for rule in "$ROOT"/user/rules/*.md; do
    rule=${rule##*/}
    if [[ -f $CLAUDE_DIR/rules/$rule ]]; then ok "$rule"
    else problem "$rule is not in $CLAUDE_DIR/rules"; fi
  done

  step "Logins"
  if have claude && claude auth status >/dev/null 2>&1 </dev/null; then ok "claude"; else note "not logged in: run claude"; fi
  if have gh && gh auth status >/dev/null 2>&1 </dev/null; then ok "gh"; else note "not logged in, or gh is missing: gh auth login"; fi
  if have sonar; then ok "sonar CLI found"; else note "no sonar CLI: SonarQube reviews will be skipped"; fi

  step "Plugins"
  if have claude; then
    clean=$(claude plugin list --json 2>/dev/null </dev/null || echo '[]')
    for id in frontend-design@claude-plugins-official micro-kanban@speckit-mod-micro-kanban lee-toolkit@claude-setup; do
      if jq -e --arg id "$id" 'any(.[]; .id == $id and .enabled)' >/dev/null <<<"$clean"; then ok "$id"; else
        problem "plugin $id is not installed or is off"; fi
    done
    while IFS= read -r id; do problem "plugin $id does not load"; done < <(
      jq -r '[.[] | select((.errors // []) | length > 0) | .id] | unique[]' <<<"$clean")
  fi

  cd "$1" || exit 1
  step "Project $PWD"
  if [[ ! -d .specify ]]; then
    note "Spec Kit is not set up here"
  elif have specify; then
    version=$(jq -r '.speckit_version // empty' .specify/init-options.json 2>/dev/null || true)
    cli=$(specify_version)
    if [[ -z $version ]] || version_lt "$version" "$cli"; then
      problem "Spec Kit files are from ${version:-an unknown version}, older than specify $cli"
    else ok "Spec Kit $version"; fi
    resolve_version COMPANION_VERSION "$COMPANION_REPO" speckit-ext-v
    resolve_version TDD_VERSION "$TDD_REPO" v
    while read -r kind id want tool; do check_part "$kind" "$id" "$want" "$tool"; done <<P
extension companion $COMPANION_VERSION yes
extension integrated-tdd $TDD_VERSION yes
preset integrated-tdd $TDD_VERSION yes
extension grill-specify $GRILL_VERSION
P
  fi
  for rule in "$ROOT"/user/rules/*.md; do
    rule=${rule##*/}
    if [[ -f .claude/rules/$rule ]]; then ok ".claude/rules/$rule"
    else note "no $rule in .claude/rules"; fi
  done
  if grep -qs claude-quality "$(git rev-parse --git-path hooks/pre-commit 2>/dev/null)"; then
    ok "git pre-commit hook"
  else note "commits are not checked: no claude-quality pre-commit hook"; fi
  if [[ -f .claude/settings.json ]]; then
    clean=$(dedupe_hooks .claude/settings.json) || { problem ".claude/settings.json is not valid JSON"; clean=""; }
    if [[ -n $clean ]]; then
      if [[ $(count_hooks <<<"$clean") == "$(count_hooks .claude/settings.json)" ]]; then ok "no duplicate hooks"
      else problem "duplicate hooks in .claude/settings.json"; fi
    fi
  fi

  printf '\n%s problem(s).' "$problems"
  ((problems)) || { echo; return 0; }
  printf ' To fix: %s/setup.sh %s --upgrade\n' "$ROOT" "$PWD"
  return 1
}
