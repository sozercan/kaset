#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."

helper="${AUTOREVIEW:-$HOME/.agents/skills/autoreview/scripts/autoreview}"
if [ ! -f "$helper" ]; then
  echo "error: autoreview is not installed. Clone https://github.com/sozercan/skills and run 'python3 scripts/install-skills autoreview' there." >&2
  exit 1
fi

if [ -n "$(git status --porcelain)" ]; then
  echo "error: branch reviews skip uncommitted work; commit it first" >&2
  exit 1
fi

base="${1:-}"
if [ -z "$base" ] && ! base="$(gh pr view --json baseRefName --jq .baseRefName 2>&1)"; then
  if [[ "$base" != *"no pull requests found"* ]]; then
    echo "error: could not look up the pull request base: $base" >&2
    exit 1
  fi
  base=main
fi

exec python3 "$helper" --mode branch --base "origin/$base" --max-priority P3 \
  --source-context-file AGENTS.md \
  --prompt "Also report changes that violate the repository rules in the AGENTS.md source context."
