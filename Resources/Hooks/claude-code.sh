#!/bin/zsh
# DragLingo hook: translates with Claude Code, using your own Claude login.
# Needs Claude Code, signed in. Text is sent to Anthropic and counts toward your plan.
set -eu

input=$(cat)
if ! command -v claude >/dev/null; then
  print -r '{"error": "Claude Code is not installed."}'
  exit 0
fi

prompt="$(jq -r .ai_prompt <<< "$input")
You get JSON: \"screen\" is everything on the screen, for context only. Translate each item of \"translate\", in the same order.
Reply with only JSON, one translation for each item: {\"translations\": [\"…\"]}"

# An empty folder and no tools: Claude can only answer with text.
folder=$(mktemp -d)
trap 'rm -rf "$folder"' EXIT
cd "$folder"
jq '{screen, translate}' <<< "$input" | claude -p --model haiku --tools "" --strict-mcp-config \
  --setting-sources "" --no-session-persistence --system-prompt "$prompt"
