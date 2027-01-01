#!/usr/bin/env bash
#
# Set up Claude Code on this machine, and Spec Kit in a project.
#
# Setup has two halves:
#   machine   once per computer. Changes your home folder: tools, user settings,
#             plugins, skills and VS Code extensions. Applies to every project.
#   project   once per project. Changes one folder: Spec Kit, its extensions, the
#             review plugins and .gitignore. Needs the tools that machine installs.
#
# This file only reads the arguments and starts the right command. The work is in:
#   versions.env     which versions of Spec Kit, its extensions and the skills to use
#                    (uv, Claude Code and the plugins install at their latest version)
#   lib/common.sh    helpers: output, dry run, JSON merging, version checks
#   lib/machine.sh   setup_machine: tools, user settings, plugins, skills, VS Code
#   lib/project.sh   setup_project: Spec Kit, extensions, review plugins, .gitignore
#   lib/quality.sh   setup_quality: lint configs, rules, git pre-commit hook
#   lib/doctor.sh    doctor: the read-only report
#
# It can run from a checkout or be piped from curl (see bootstrap). Running it again
# is safe: each step first checks whether its result is already there.
#
# Exit codes: 0 success, 1 a step failed or doctor found problems, 2 wrong arguments.

# Stop on a failed command, an unset variable, or a failure inside a pipeline.
set -euo pipefail

usage() {
  cat <<'U'
Usage: setup.sh [COMMAND] [DIR] [OPTIONS]

Commands:
  (none)     machine, then project
  machine    set up this computer; once per computer, applies to every project
             (tools, user settings, plugins, skills, VS Code extensions)
  project    set up the folder DIR; once per project
             (Spec Kit, extensions, review plugins, lint setup, .gitignore)
  doctor     report problems in both; changes nothing

DIR defaults to the current folder.

Options:
  --with grill   also install the grill-specify extension
  --with node    set up ESLint although there is no package.json yet
  --with python  set up Ruff although there are no Python files yet
  --no-reviews   leave out the SonarQube and Strata review plugins
  --upgrade      update older installed parts (see versions.env)
  --force        continue although .claude or .specify has uncommitted changes
  --dry-run      show what would change, and change nothing
  --yes          do not ask before installing system packages
  -h, --help     show this help
U
}

# download URL DIR: unpack the repository into DIR. On failure, remove DIR and stop.
download() {
  if ! curl -fsSL "$1" | tar -xz --strip-components=1 -C "$2"; then
    rm -rf "$2"
    echo "error: could not download $1" >&2
    exit 1
  fi
}

# bootstrap ARGS...: used when the script is piped from curl. Only this file exists
# then, so download the whole repository and run its setup.sh with the same arguments.
# It uses curl and tar because a new machine may not have git yet.
# With --dry-run the download goes to a temporary folder, which is removed afterwards.
bootstrap() {
  local dest="${XDG_DATA_HOME:-$HOME/.local/share}/claude-setup" tmp arg
  local url="https://github.com/leejsinclair/claude-setup/archive/refs/heads/main.tar.gz"
  # The options are not read yet, and a dry run must not touch $dest.
  for arg in "$@"; do
    [[ $arg == --dry-run ]] || continue
    tmp=$(mktemp -d)
    # shellcheck disable=SC2064  # expand now: tmp is local
    trap "rm -rf '$tmp'" EXIT
    download "$url" "$tmp"
    bash "$tmp/setup.sh" "$@" </dev/null
    exit
  done
  # $dest is replaced below. The .downloaded marker shows that an earlier run made it,
  # so a folder or checkout of your own is never deleted.
  if [[ -e $dest && ! -f $dest/.downloaded ]]; then
    echo "error: $dest exists and was not created by this script" >&2
    exit 1
  fi
  mkdir -p "$(dirname "$dest")"
  # Download next to $dest and swap it in only when complete, so that a broken
  # download leaves the previous copy in place.
  tmp=$(mktemp -d "$dest.XXXXXX")
  download "$url" "$tmp"
  touch "$tmp/.downloaded"
  rm -rf "$dest"
  mv "$tmp" "$dest"
  # stdin is still the pipe from curl. Close it so that no command reads from it;
  # questions to the user go through /dev/tty instead (see confirm in lib/common.sh).
  exec bash "$dest/setup.sh" "$@" </dev/null
}

# Everything runs inside main, called on the last lines. Bash has then read the whole
# file before it starts, so a download that is cut off halfway runs nothing.
main() {
  local src=${BASH_SOURCE[0]:-} command=all dir="" arg
  # No file path, or no versions.env beside it, means this is not a full checkout.
  if [[ -z $src || ! -f $src || ! -f $(dirname "$(readlink -f "$src")")/versions.env ]]; then
    bootstrap "$@"
  fi
  # The folder of this checkout. readlink lets setup.sh be started through a symlink.
  ROOT=$(cd "$(dirname "$(readlink -f "$src")")" && pwd)
  # Options are empty when off and 1 when on. The lib files read them as globals.
  DRY_RUN='' ASSUME_YES='' UPGRADE='' FORCE='' WITH_GRILL='' WITH_NODE='' WITH_PYTHON='' REVIEWS=1

  # An optional command comes first. Without one, "all" does the machine and the project.
  case ${1:-} in machine | project | doctor) command=$1; shift ;; esac
  # The rest is options, in any order, and at most one folder.
  while (($#)); do
    arg=$1; shift
    case $arg in
      --with)
        case ${1:-} in
          grill) WITH_GRILL=1 ;;
          node) WITH_NODE=1 ;;
          python) WITH_PYTHON=1 ;;
          *) echo "error: --with accepts: grill, node, python" >&2; exit 2 ;;
        esac
        shift ;;
      --no-reviews) REVIEWS='' ;;
      --upgrade) UPGRADE=1 ;;
      --force) FORCE=1 ;;
      --dry-run) DRY_RUN=1 ;;
      --yes | -y) ASSUME_YES=1 ;;
      -h | --help) usage; exit 0 ;;
      -*) echo "error: unknown option $arg" >&2; usage >&2; exit 2 ;;
      *) [[ -z $dir ]] || { echo "error: more than one folder given" >&2; exit 2; }
         dir=$arg ;;
    esac
  done
  # "machine" does not use a folder, so only the other commands need it to exist.
  dir=${dir:-.}
  [[ $command == machine || -d $dir ]] || { echo "error: no such folder: $dir" >&2; exit 2; }

  export DRY_RUN ASSUME_YES UPGRADE FORCE WITH_GRILL WITH_NODE WITH_PYTHON REVIEWS ROOT
  # NO_COLOR keeps escape codes out of output that the lib files parse. uv, claude and
  # specify are installed in ~/.local/bin, which a new machine may not have on PATH.
  export NO_COLOR=1 PATH="$HOME/.local/bin:$PATH"
  # shellcheck source=versions.env
  source "$ROOT/versions.env"
  local lib
  for lib in common machine project quality doctor; do
    # shellcheck source=/dev/null
    source "$ROOT/lib/$lib.sh"
  done

  # The machine comes first because the project setup needs the tools it installs.
  case $command in
    machine) setup_machine ;;
    project) setup_project "$dir" ;;
    doctor) doctor "$dir" ;;
    all) setup_machine; setup_project "$dir" ;;
  esac
}

main "$@"
# Without this, bash would go on reading the file, which an update may have replaced.
exit
