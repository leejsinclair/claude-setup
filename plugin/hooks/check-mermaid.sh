#!/usr/bin/env bash
# PostToolUse hook: render the Mermaid diagrams of an edited Markdown file and report
# syntax errors to Claude (exit 2). Any other failure, such as a missing browser,
# says nothing about the diagram, so it is shown to the user and blocks nothing.
MERMAID_CLI=@mermaid-js/mermaid-cli@12.2.0

command -v jq >/dev/null || exit 0
file=$(jq -r '.tool_input.file_path // empty')
case $file in *.md) ;; *) exit 0 ;; esac
[[ -f $file ]] && grep -q '```mermaid' "$file" || exit 0
command -v npx >/dev/null || exit 0

out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
log=$(timeout 110 npx -y "$MERMAID_CLI" -i "$file" -o "$out/out.svg" 2>&1) && exit 0

if grep -qE 'Parse error|Lexical error|Syntax error|UnknownDiagramError' <<<"$log"; then
  echo "Mermaid syntax error in $file:" >&2
  grep -vE '^[[:space:]]+at |^Parser\.' <<<"$log" | tail -n 20 >&2
  exit 2
fi
jq -n --arg f "$file" --arg e "$(grep -m1 -i error <<<"$log")" \
  '{systemMessage: "Mermaid check could not run for \($f): \($e)"}'
exit 0
