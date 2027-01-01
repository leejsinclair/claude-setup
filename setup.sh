#!/usr/bin/env bash
# Set up Claude Code on this machine, and Spec Kit in a project. See README.md.
set -euo pipefail

usage() {
  cat <<'U'
Usage: setup.sh [COMMAND] [DIR] [OPTIONS]

Commands:
  (none)     set up this machine, then the project in DIR
  machine    set up this machine only
  project    set up the project in DIR only
  doctor     report problems; changes nothing

DIR defaults to the current folder.

Options:
  --with grill   also install the grill-specify extension
  --no-reviews   leave out the SonarQube and Strata review plugins
  --upgrade      move older installed parts to the versions in versions.env
  --force        continue although .claude or .specify has uncommitted changes
  --dry-run      show what would change, and change nothing
  --yes          do not ask before installing system packages
  -h, --help     show this help
U
}

# When piped from curl there is no checkout, so download one and run that.
bootstrap() {
  local dest="${XDG_DATA_HOME:-$HOME/.local/share}/claude-setup" tmp
  local url="https://github.com/leejsinclair/claude-setup/archive/refs/heads/main.tar.gz"
  if [[ -e $dest && ! -f $dest/.downloaded ]]; then
    echo "error: $dest exists and was not created by this script" >&2
    exit 1
  fi
  mkdir -p "$(dirname "$dest")"
  tmp=$(mktemp -d "$dest.XXXXXX")
  if ! curl -fsSL "$url" | tar -xz --strip-components=1 -C "$tmp"; then
    rm -rf "$tmp"
    echo "error: could not download $url" >&2
    exit 1
  fi
  touch "$tmp/.downloaded"
  rm -rf "$dest"
  mv "$tmp" "$dest"
  exec bash "$dest/setup.sh" "$@" </dev/null
}

main() {
  local src=${BASH_SOURCE[0]:-} command=all dir="" arg
  if [[ -z $src || ! -f $src || ! -f $(dirname "$(readlink -f "$src")")/versions.env ]]; then
    bootstrap "$@"
  fi
  ROOT=$(cd "$(dirname "$(readlink -f "$src")")" && pwd)
  DRY_RUN='' ASSUME_YES='' UPGRADE='' FORCE='' WITH_GRILL='' REVIEWS=1

  case ${1:-} in machine | project | doctor) command=$1; shift ;; esac
  while (($#)); do
    arg=$1; shift
    case $arg in
      --with)
        [[ ${1:-} == grill ]] || { echo "error: --with accepts: grill" >&2; exit 2; }
        WITH_GRILL=1; shift ;;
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
  dir=${dir:-.}
  [[ $command == machine || -d $dir ]] || { echo "error: no such folder: $dir" >&2; exit 2; }

  export DRY_RUN ASSUME_YES UPGRADE FORCE WITH_GRILL REVIEWS ROOT
  export NO_COLOR=1 PATH="$HOME/.local/bin:$PATH"
  # shellcheck source=versions.env
  source "$ROOT/versions.env"
  local lib
  for lib in common machine project doctor; do
    # shellcheck source=/dev/null
    source "$ROOT/lib/$lib.sh"
  done

  case $command in
    machine) setup_machine ;;
    project) setup_project "$dir" ;;
    doctor) doctor "$dir" ;;
    all) setup_machine; setup_project "$dir" ;;
  esac
}

main "$@"
exit
