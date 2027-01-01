#!/usr/bin/env bash
# PreToolUse hook: refuse `pkill -f`, which matches whole command lines and can
# stop unrelated programs, including the session that runs it.
command -v jq >/dev/null || exit 0
if jq -r '.tool_input.command // empty' |
  grep -qE 'pkill[^;&|]*[[:space:]](-[A-Za-z0-9]*f|--full)([[:space:]]|$)'; then
  echo 'Blocked: kill by PID or port instead of pkill -f/--full' >&2
  exit 2
fi
exit 0
