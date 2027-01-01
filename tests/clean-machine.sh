#!/usr/bin/env bash
# Full run on a clean Ubuntu, with real downloads. Needs Docker; takes a few minutes.
# The container has its own HOME, so your setup is not touched.
set -euo pipefail
ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
docker run --rm -i -v "$ROOT:/src:ro" ubuntu:24.04 bash -s <<'C'
set -euo pipefail
apt-get update -qq && apt-get install -y -qq curl ca-certificates >/dev/null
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
