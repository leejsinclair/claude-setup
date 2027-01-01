# shellcheck shell=bash
# Code quality in a project: lint configs for Markdown, Node and Python, the rules in user/rules and
# the git pre-commit hook. A config the project already has is never changed.

is_node() { [[ -n $WITH_NODE || -f package.json ]]; }

is_python() {
  [[ -n $WITH_PYTHON || -f pyproject.toml || -f setup.py ]] ||
    compgen -G 'requirements*.txt' >/dev/null ||
    [[ -n $(own_python_files) ]]
}

# Installed packages can hold Python files, also before .gitignore lists their folders.
own_python_files() {
  git ls-files -co --exclude-standard -- '*.py' ':!.claude' ':!.specify' \
    ':(exclude,glob)**/node_modules/**' ':(exclude,glob)**/.venv/**' 2>/dev/null
}

# write_new FILE: stdin becomes FILE, with its folder.
write_new() { mkdir -p "$(dirname "$1")" && cat >"$1"; }

# create FILE FUNCTION ARGS...: write what FUNCTION prints to FILE.
create() {
  local file=$1; shift
  if [[ -n $DRY_RUN ]]; then printf '  would    create %s\n' "$file"; return; fi
  "$@" | write_new "$file"
  changed "created $file"
}

# --- Node

package_manager() {
  if [[ -f pnpm-lock.yaml ]]; then echo pnpm
  elif [[ -f yarn.lock ]]; then echo yarn
  elif [[ -f bun.lock || -f bun.lockb ]]; then echo bun
  else echo npm; fi
}

has_js_lint_config() {
  compgen -G 'eslint.config.*' >/dev/null || compgen -G '.eslintrc*' >/dev/null ||
    [[ -f biome.json || -f biome.jsonc ]] ||
    jq -e 'has("eslintConfig")' package.json >/dev/null 2>&1
}

# The TypeScript version the project has, installed or asked for; nothing when it has none.
typescript_version() {
  jq -r .version node_modules/typescript/package.json 2>/dev/null ||
    jq -r '.devDependencies.typescript // .dependencies.typescript // empty' package.json 2>/dev/null |
    grep -oE '[0-9]+(\.[0-9]+)*' | head -n1 || true
}

# ESLint 10 needs Node 20.19, 22.13 or 24 and later.
check_node_version() {
  local v; v=$(node -p process.versions.node 2>/dev/null || true)
  [[ -n $v ]] || return 0
  if version_lt "$v" 20.19.0 || [[ $v == 21.* || $v == 23.* ]] ||
    { [[ $v == 22.* ]] && version_lt "$v" 22.13.0; }; then
    warn "Node $v is too old for ESLint 10; use 20.19, 22.13, or 24 and later"
  fi
}

# eslint_config yes|no: with or without the TypeScript rules.
eslint_config() {
  local import="" block=""
  if [[ $1 == yes ]]; then
    import=$'\nimport tseslint from "typescript-eslint";'
    block=$'\n  { files: ["**/*.{ts,tsx,mts,cts}"], extends: [tseslint.configs.recommended] },'
  fi
  cat <<C
import js from "@eslint/js";
import security from "eslint-plugin-security";
import { defineConfig, globalIgnores } from "eslint/config";
import globals from "globals";$import

export default defineConfig([
  globalIgnores(["**/dist/", "**/build/", "**/coverage/", ".claude/", ".specify/"]),
  js.configs.recommended,
  security.configs.recommended,
  { languageOptions: { globals: globals.node } },$block
]);
C
}

tsconfig() {
  cat <<'C'
{
  "compilerOptions": {
    "strict": true,
    "target": "es2022",
    "module": "nodenext",
    "noEmit": true,
    "skipLibCheck": true
  },
  "exclude": ["node_modules", "dist", "build"]
}
C
}

add_lint_script() {
  local merged
  jq -e '.scripts.lint' package.json >/dev/null 2>&1 && return
  if [[ -n $DRY_RUN ]]; then printf '  would    add a "lint" script to package.json\n'; return; fi
  merged=$(jq '.scripts.lint = "eslint ."' package.json) || return 1
  write_json package.json <<<"$merged"
  changed 'added a "lint" script to package.json'
}

setup_node() {
  local manager add typescript=yes version packages
  manager=$(package_manager)
  if ! have "$manager"; then warn "$manager not found: ESLint was not set up"; return 1; fi
  [[ -f package.json ]] || run "create package.json" npm init -y || return 1
  if has_js_lint_config; then
    ok "existing JavaScript lint config"
    if compgen -G 'eslint.config.*' >/dev/null && ! grep -qs security eslint.config.*; then
      warn "the ESLint config does not use eslint-plugin-security; it was left as it is"
    fi
    return
  fi
  check_node_version
  read -ra packages <<<"$ESLINT_PACKAGES"
  version=$(typescript_version)
  if [[ -n $version ]] && ! version_lt "$version" 6.1; then
    typescript=no
    warn "typescript $version is newer than typescript-eslint supports: TypeScript files are not linted"
  else
    packages+=("$TYPESCRIPT_ESLINT_PACKAGE")
    [[ -n $version ]] || packages+=("$TYPESCRIPT_PACKAGE")
  fi
  case $manager in npm) add=(npm install -D) ;; bun) add=(bun add -d) ;; *) add=("$manager" add -D) ;; esac
  run "install ESLint with $manager" "${add[@]}" "${packages[@]}" || return 1
  create eslint.config.mjs eslint_config "$typescript"
  [[ $typescript == no || -f tsconfig.json ]] || create tsconfig.json tsconfig
  add_lint_script
}

# --- Python

has_python_lint_config() {
  [[ -f ruff.toml || -f .ruff.toml || -f .flake8 || -f .pylintrc || -f pylintrc ]] ||
    grep -qsE '^\[tool\.(ruff|pylint)' pyproject.toml ||
    grep -qsE '^\[flake8\]' setup.cfg tox.ini
}

ruff_config() {
  cat <<'C'
extend-exclude = [".claude", ".specify"]

[lint]
# S is flake8-bandit, the security rules.
select = ["E", "F", "W", "B", "S"]

[lint.per-file-ignores]
# Tests use assert.
"{tests/**,**/test_*.py,**/*_test.py,**/conftest.py}" = ["S101"]
C
}

setup_python() {
  if has_python_lint_config; then ok "existing Python lint config"; return; fi
  create ruff.toml ruff_config
  [[ ! -f uv.lock ]] || run "add ruff to the project's dev dependencies" uv add --dev ruff
}

# --- Every project

has_markdown_lint_config() {
  compgen -G '.markdownlint-cli2.*' >/dev/null || compgen -G '.markdownlint.*' >/dev/null
}

markdown_config() {
  cat <<'C'
# Markdown lint. Rules: https://github.com/DavidAnson/markdownlint/blob/main/doc/Rules.md
config:
  MD013: false # line length
  MD024:
    siblings_only: true # the same sub-heading may appear under different headings
  MD041: false # some files start with front matter and no title
  MD060: false # table column padding
gitignore: true
# Spec Kit writes these from its own templates.
ignores:
  - ".claude/**"
  - ".specify/**"
  - "specs/**"
  - "**/node_modules/**"
C
}

setup_markdown() {
  if has_markdown_lint_config; then ok "existing Markdown lint config"; return; fi
  create .markdownlint-cli2.yaml markdown_config
}

project_rules() {
  local source file
  for source in "$ROOT"/user/rules/*.md; do
    file=.claude/rules/${source##*/}
    if [[ -f $file ]]; then ok "$file"; continue; fi
    before_change
    create "$file" cat "$source"
  done
}

pre_commit_script() {
  cat <<'C'
#!/bin/sh
# Installed by claude-setup: checks what is staged. Skip once with: git commit --no-verify
PATH="$PATH:$HOME/.local/bin"
command -v claude-quality >/dev/null 2>&1 || exit 0
exec claude-quality pre-commit
C
}

# The hook is local to this clone. One that is managed some other way is left alone.
install_git_hook() {
  local file
  file=$(git rev-parse --git-path hooks/pre-commit 2>/dev/null || echo .git/hooks/pre-commit)
  if grep -qs claude-quality "$file"; then ok "git pre-commit hook"; return; fi
  if [[ -e $file || -d .husky || -f .pre-commit-config.yaml ]] ||
    git config core.hooksPath >/dev/null 2>&1; then
    warn "this project manages its own git hooks; to check commits, add this line to its pre-commit: claude-quality pre-commit"
    return
  fi
  create "$file" pre_commit_script
  [[ -n $DRY_RUN ]] || chmod +x "$file"
}

setup_quality() {
  local failed=0
  if is_node; then setup_node || failed=1; fi
  if is_python; then setup_python || failed=1; fi
  setup_markdown
  project_rules
  install_git_hook
  return "$failed"
}
