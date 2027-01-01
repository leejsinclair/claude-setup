#!/usr/bin/env bash
# Full run on a clean system, with real downloads. Needs Docker; takes a few minutes.
# The container has its own HOME, so your setup is not touched.
#   usage: tests/clean-machine.sh [debian|arch]      (default: debian, using Ubuntu)
set -euo pipefail
case ${1:-debian} in
  debian) image=ubuntu:24.04 prepare='apt-get update -qq && apt-get install -y -qq curl ca-certificates >/dev/null' ;;
  # A new image has no package list; a real Arch system has one.
  arch) image=archlinux:latest prepare='pacman -Syu --noconfirm >/dev/null' ;;
  *) echo "usage: $0 [debian|arch]" >&2; exit 2 ;;
esac
ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
docker run --rm -i -v "$ROOT:/src:ro" -e PREPARE="$prepare" "$image" bash -s <<'C'
set -euo pipefail
eval "$PREPARE"
mkdir /root/demo
cp -r /src /root/setup
export CLAUDE_SETUP_MARKETPLACE=/root/setup PATH="/root/.local/bin:$PATH"
cd /root/demo
bash /root/setup/setup.sh . --yes
git config --global user.email t@example.com; git config --global user.name T
git add -A && git commit -qm setup
echo "##### second run"
bash /root/setup/setup.sh . --yes | tee /tmp/second
echo "##### checks"
! grep -E '^  (changed|would)' /tmp/second
[[ -z $(git status --porcelain) ]]
[[ $(grep -c 'integrated-tdd.gate' .claude/settings.json) == 1 ]]
[[ ! -e .claude/settings.local.json ]] || git check-ignore -q .claude/settings.local.json
bash /root/setup/setup.sh doctor . | tee /tmp/doctor
echo "clean machine: passed"
C
