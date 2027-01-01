# shellcheck shell=bash
# Project setup: Spec Kit, its extensions, the review plugins and .gitignore.

# before_change: called before .claude or .specify is changed. Stops when they held
# uncommitted work at the start, so that this script's changes stay easy to review.
before_change() {
  [[ -z $PROJECT_DIRTY || -n $FORCE || -n $DRY_RUN ]] ||
    die ".claude or .specify has uncommitted changes. Commit them first, or use --force."
}

# `specify extension add --from` asks for confirmation, and exits 0 when it is refused.
# The answer is given here, and the caller checks what was really installed.
add_extension() { specify extension add "$1" --from "$2" "${@:3}" <<<y; }

# ensure_part extension|preset ID VERSION URL
ensure_part() {
  local kind=$1 id=$2 want=$3 url=$4 current="" force=()
  if [[ -d .specify ]]; then current=$(installed_version "$kind" "$id"); fi
  if [[ -n $current ]] && ! version_lt "$current" "$want"; then ok "$kind $id $current"; return; fi
  if [[ -n $current && -z $UPGRADE ]]; then
    warn "$kind $id $current is older than $want; use --upgrade"; return
  fi
  before_change
  if [[ $kind == extension ]]; then
    [[ -z $current ]] || force=(--force)
    run "install extension $id $want" add_extension "$id" "$url" "${force[@]}" || return 1
  else
    [[ -z $current ]] || run "remove preset $id $current" specify preset remove "$id" || return 1
    run "install preset $id $want" specify preset add "$id" --from "$url" || return 1
  fi
  [[ -n $DRY_RUN ]] || [[ $(installed_version "$kind" "$id") == "$want" ]] ||
    { warn "$kind $id $want was not installed"; return 1; }
}

ensure_speckit() {
  local version
  if [[ ! -d .specify ]]; then
    before_change
    run "set up Spec Kit" specify init --here --force --non-interactive --integration claude --script sh
    return
  fi
  version=$(jq -r '.speckit_version // empty' .specify/init-options.json 2>/dev/null || true)
  if [[ -n $version ]] && ! version_lt "$version" "$SPECKIT_VERSION"; then ok "Spec Kit $version"; return; fi
  if [[ -z $UPGRADE ]]; then
    warn "Spec Kit files are from ${version:-an unknown version}, older than $SPECKIT_VERSION; use --upgrade"; return
  fi
  before_change
  run "upgrade Spec Kit files to $SPECKIT_VERSION" specify integration upgrade claude
}

# install_review_plugin NAME MARKETPLACE SOURCE: for this user, in this project only.
# A plugin that is listed but switched off stays off.
install_review_plugin() {
  local id="$1@$2"
  if jq -e --arg id "$id" '.enabledPlugins // {} | has($id)' .claude/settings.local.json >/dev/null 2>&1; then
    ok "plugin $id"; return
  fi
  add_marketplace "$2" "$3" || return 1
  run "install plugin $id for this project" claude plugin install "$id" --scope local
}

write_sonar_properties() {
  local key; key=$(basename "$PWD" | tr -c 'A-Za-z0-9_.:\n-' '-')
  # SonarQube does not accept a key made of digits only.
  [[ $key == *[!0-9]* ]] || key="project-$key"
  printf 'sonar.projectKey=%s\nsonar.projectName=%s\n' "$key" "$key" >sonar-project.properties
}

remove_duplicate_hooks() {
  local file=.claude/settings.json clean
  [[ -f $file ]] || return 0
  clean=$(dedupe_hooks "$file") || die "$file is not valid JSON"
  if [[ $(count_hooks <<<"$clean") == "$(count_hooks "$file")" ]]; then ok "no duplicate hooks"; return; fi
  before_change
  if [[ -n $DRY_RUN ]]; then printf '  would    remove duplicate hooks\n'; return; fi
  write_json "$file" <<<"$clean"
  changed "removed duplicate hooks"
}

update_gitignore() {
  local line added=()
  for line in .claude/settings.local.json .env .specify/extensions/.cache/ .specify/extensions/.backup/ docs/.strata-review/; do
    grep -qxF "$line" .gitignore 2>/dev/null || added+=("$line")
  done
  ((${#added[@]})) || { ok ".gitignore"; return; }
  if [[ -n $DRY_RUN ]]; then printf '  would    add to .gitignore: %s\n' "${added[*]}"; return; fi
  # Start on a new line if the file does not end with one.
  if [[ -s .gitignore ]]; then
    [[ -z $(tail -c1 .gitignore) ]] || echo >>.gitignore
    echo >>.gitignore
  fi
  printf '%s\n' "# Claude Code and Spec Kit local files" "${added[@]}" >>.gitignore
  changed "added to .gitignore: ${added[*]}"
}

setup_project() {
  local failed=0
  cd "$1" || exit 1
  [[ $PWD != "$HOME" && $PWD != / ]] || die "run this in a project folder, not $PWD"
  step "Project $PWD"
  for tool in git jq specify claude; do
    have "$tool" || [[ -n $DRY_RUN ]] || die "$tool is missing; run: $ROOT/setup.sh machine"
  done
  PROJECT_DIRTY=""
  if git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    PROJECT_DIRTY=$(git status --porcelain -- .claude .specify)
  else
    run "create a git repository" git init -q -b main
  fi

  ensure_speckit || failed=1
  if ((failed == 0)); then
    ensure_part extension companion "$COMPANION_VERSION" "$COMPANION_URL" || failed=1
    ensure_part extension integrated-tdd "$TDD_VERSION" "$TDD_URL" || failed=1
    ensure_part preset integrated-tdd "$TDD_VERSION" "$TDD_URL" || failed=1
    if [[ -n $WITH_GRILL ]]; then
      ensure_part extension grill-specify "$GRILL_VERSION" "$GRILL_URL" || failed=1
    fi
  fi
  if [[ -n $REVIEWS ]]; then
    install_review_plugin sonar-review sonarhook leejsinclair/sonarhook || failed=1
    install_review_plugin strata-review strata-setup leejsinclair/strata-setup || failed=1
    if [[ -f sonar-project.properties ]]; then ok "sonar-project.properties"; else
      run "create sonar-project.properties" write_sonar_properties
    fi
  fi
  # Last, because the steps above can write hooks.
  remove_duplicate_hooks
  update_gitignore
  ((failed == 0)) || die "some parts of the project setup failed; see the warnings above"
  printf '\nDone. Nothing was committed: review with "git status", then commit .claude and .specify.\n'
}
