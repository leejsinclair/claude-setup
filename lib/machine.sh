# shellcheck shell=bash
# Machine setup: tools, user settings, plugins, skills and editor extensions.

CLAUDE_DIR="${CLAUDE_CONFIG_DIR:-$HOME/.claude}"

# install_packages: the basic tools, with apt (Debian, Ubuntu) or pacman (Arch).
# Other distributions get a list of what is missing.
install_packages() {
  local missing=() packages=() tool manager="" sudo=()
  for tool in git curl jq python3 unzip; do have "$tool" || missing+=("$tool"); done
  if ((${#missing[@]} == 0)); then ok "git, curl, jq, python3, unzip"; return; fi
  if have apt-get; then manager=apt; elif have pacman; then manager=pacman; else
    die "install these first, then run this again: ${missing[*]}"
  fi
  packages=("${missing[@]}")
  # Arch calls the Python 3 package "python".
  [[ $manager != pacman ]] || packages=("${packages[@]/#python3/python}")
  if [[ -n $DRY_RUN ]]; then
    printf '  would    install with %s: %s\n' "$manager" "${packages[*]}"
    # jq is needed to work out the rest.
    have jq || die "the dry run cannot continue without jq"
    return
  fi
  ((EUID == 0)) || sudo=(sudo)
  confirm "Install with $manager: ${packages[*]}?" ||
    die "not installed: ${packages[*]} (use --yes to install without asking)"
  if [[ $manager == apt ]]; then
    "${sudo[@]}" apt-get update -qq
    "${sudo[@]}" env DEBIAN_FRONTEND=noninteractive apt-get install -y -qq "${packages[@]}" ca-certificates >/dev/null
  else
    # No "pacman -Sy" here: refreshing the package list without upgrading the system
    # is unsupported on Arch and can break it.
    "${sudo[@]}" pacman -S --needed --noconfirm "${packages[@]}" >/dev/null ||
      die "pacman failed. Update the system with 'sudo pacman -Syu', then run this again."
  fi
  changed "installed ${packages[*]}"
}

run_installer() { curl -fsSL "$1" | "$2"; }

install_tools() {
  local current
  if have uv; then ok "uv"; else run "install uv" run_installer https://astral.sh/uv/install.sh sh; fi
  if have claude; then ok "Claude Code"; else run "install Claude Code" run_installer https://claude.ai/install.sh bash; fi

  resolve_version SPECKIT_VERSION "$SPECKIT_REPO" v
  local from="git+$SPECKIT_REPO@v$SPECKIT_VERSION"
  current=$(specify_version || true)
  if [[ -z $current ]]; then
    [[ -n $SPECKIT_VERSION || -n $DRY_RUN ]] || die "specify is not installed, and its latest version is unknown"
    run "install specify $SPECKIT_VERSION" uv tool install specify-cli --from "$from"
  elif version_lt "$current" "$SPECKIT_VERSION"; then
    if [[ -n $UPGRADE ]]; then
      run "upgrade specify $current to $SPECKIT_VERSION" uv tool install specify-cli --force --from "$from"
    else
      warn "specify $current is older than $SPECKIT_VERSION; use --upgrade"
    fi
  else
    ok "specify $current"
  fi
  have npx || warn "Node.js not found: the Mermaid check stays off until you install it"
}

# ensure_uv_tool NAME VERSION
ensure_uv_tool() {
  local current
  current=$("$1" --version 2>/dev/null </dev/null | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -n1 || true)
  if [[ -z $current ]]; then
    run "install $1 $2" uv tool install "$1==$2"
  elif [[ -n $UPGRADE ]] && version_lt "$current" "$2"; then
    run "upgrade $1 $current to $2" uv tool install --force "$1==$2"
  else
    ok "$1 $current"
  fi
}

# install_copy SOURCE DEST MODE: for files of ours that nobody edits.
install_copy() {
  if cmp -s "$1" "$2"; then ok "$2"; else run "install $2" install -D -m "$3" "$1" "$2"; fi
}

# The rules apply to every project. An edited copy is kept unless --upgrade.
install_rule() {
  local source=$1 name dest backup
  name=${source##*/}
  dest="$CLAUDE_DIR/rules/$name"
  if [[ -f $dest ]] && ! cmp -s "$source" "$dest"; then
    if [[ -z $UPGRADE ]]; then warn "$dest differs from this repository; use --upgrade to replace it"; return; fi
    backup="$CLAUDE_DIR/backups/rules/$name.$(date +%Y%m%d-%H%M%S)"
    run "back up $dest to $backup" install -D -m 644 "$dest" "$backup" || return 1
  fi
  install_copy "$source" "$dest" 644
}

install_rules() {
  local source failed=0
  for source in "$ROOT"/user/rules/*.md; do install_rule "$source" || failed=1; done
  return "$failed"
}

# ensure_npm_tool COMMAND PACKAGE VERSION
ensure_npm_tool() {
  if have "$1" && [[ -z $UPGRADE ]]; then ok "$1"
  elif have npm; then run "install $1 $3" npm install -g "$2@$3"
  else warn "npm not found: $1 stays off until you install Node.js and run this again"
  fi
}

install_quality_tools() {
  ensure_uv_tool lizard "$LIZARD_VERSION" || return 1
  ensure_uv_tool ruff "$RUFF_VERSION" || return 1
  ensure_npm_tool jscpd jscpd "$JSCPD_VERSION" || return 1
  ensure_npm_tool markdownlint-cli2 markdownlint-cli2 "$MARKDOWNLINT_VERSION" || return 1
  # The git pre-commit hook of each project calls this.
  install_copy "$ROOT/plugin/hooks/quality.py" "$HOME/.local/bin/claude-quality" 755
}

apply_user_settings() {
  local file="$CLAUDE_DIR/settings.json" merged backup
  if [[ ! -f $file ]]; then
    run "create $file" install -D -m 644 "$ROOT/user/settings.json" "$file"
    return
  fi
  merged=$(merge_settings "$ROOT/user/settings.json" "$file") || die "$file is not valid JSON"
  if [[ $(jq -S . <<<"$merged") == "$(jq -S . "$file")" ]]; then ok "user settings"; return; fi
  if [[ -n $DRY_RUN ]]; then printf '  would    add missing defaults to %s\n' "$file"; return; fi
  backup="$CLAUDE_DIR/backups/settings.json.$(date +%Y%m%d-%H%M%S)"
  mkdir -p "$CLAUDE_DIR/backups"
  cp -p "$file" "$backup"
  write_json "$file" <<<"$merged"
  changed "added missing defaults to $file (backup: $backup)"
}

# add_marketplace NAME SOURCE: a marketplace that is already there is left alone,
# so one that points at a local checkout keeps doing so.
add_marketplace() {
  if claude plugin marketplace list --json 2>/dev/null </dev/null |
    jq -e --arg n "$1" 'any(.[]; .name == $n)' >/dev/null; then
    [[ -z $UPGRADE ]] || run "refresh marketplace $1" claude plugin marketplace update "$1"
  else
    run "add marketplace $1" claude plugin marketplace add "$2"
  fi
}

# install_user_plugin NAME MARKETPLACE SOURCE
install_user_plugin() {
  local id="$1@$2"
  if have claude; then add_marketplace "$2" "$3" || return 1; fi
  if have claude && claude plugin list --json 2>/dev/null </dev/null |
    jq -e --arg id "$id" 'any(.[]; .id == $id and .scope == "user")' >/dev/null; then
    if [[ -n $UPGRADE ]]; then run "update plugin $id" claude plugin update "$id"; else ok "plugin $id"; fi
  else
    run "install plugin $id" claude plugin install "$id" --scope user
  fi
}

# fetch_skills REPO REF PATH NAME...: copy skills from a pinned commit.
fetch_skills() {
  local repo=$1 ref=$2 path=$3 tmp name dest todo=(); shift 3
  for name in "$@"; do
    dest="$CLAUDE_DIR/skills/$name"
    if [[ -L $dest || (-e $dest && -z $UPGRADE) ]]; then ok "skill $name"; else todo+=("$name"); fi
  done
  ((${#todo[@]})) || return 0
  if [[ -n $DRY_RUN ]]; then printf '  would    install skills: %s\n' "${todo[*]}"; return; fi
  tmp=$(mktemp -d)
  if ! { git init -q "$tmp" && git -C "$tmp" fetch -q --depth 1 "$repo" "$ref" && git -C "$tmp" checkout -q FETCH_HEAD; }; then
    rm -rf "$tmp"; warn "could not fetch $repo"; return 1
  fi
  mkdir -p "$CLAUDE_DIR/skills"
  for name in "${todo[@]}"; do
    dest="$CLAUDE_DIR/skills/$name"
    if [[ -e $dest ]]; then
      if diff -rq "$tmp/$path/$name" "$dest" >/dev/null; then ok "skill $name"; continue; fi
      local backup; backup="$CLAUDE_DIR/backups/skills/$name.$(date +%Y%m%d-%H%M%S)"
      mkdir -p "$(dirname "$backup")"
      mv "$dest" "$backup"
      changed "moved the old skill $name to $backup"
    fi
    cp -R "$tmp/$path/$name" "$dest"
    changed "installed skill $name"
  done
  rm -rf "$tmp"
}

install_editor_extensions() {
  local ext installed
  have code || { ok "VS Code not found, extensions skipped"; return; }
  installed=$(code --list-extensions 2>/dev/null </dev/null || true)
  for ext in anthropic.claude-code alfredoperez.speckit-companion; do
    if grep -qix "$ext" <<<"$installed"; then ok "VS Code: $ext"; else
      run "install VS Code extension $ext" code --install-extension "$ext" || true
    fi
  done
}

setup_machine() {
  local failed=0
  step "Tools"
  install_packages
  install_tools
  step "User settings"
  apply_user_settings
  install_rules || failed=1
  step "Code quality tools"
  install_quality_tools || failed=1
  step "Plugins"
  install_user_plugin frontend-design claude-plugins-official anthropics/claude-plugins-official || failed=1
  install_user_plugin micro-kanban speckit-mod-micro-kanban leejsinclair/speckit-mod-micro-kanban || failed=1
  install_user_plugin lee-toolkit claude-setup "${CLAUDE_SETUP_MARKETPLACE:-leejsinclair/claude-setup}" || failed=1
  step "Skills"
  fetch_skills "$RESEARCH_SKILLS_REPO" "$RESEARCH_SKILLS_REF" skills/research-en \
    research research-add-fields research-add-items research-deep research-report || failed=1
  fetch_skills "$FIND_SKILLS_REPO" "$FIND_SKILLS_REF" skills find-skills || failed=1
  step "VS Code"
  install_editor_extensions
  ((failed == 0)) || die "some parts of the machine setup failed; see the warnings above"
}
