#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."

base="${1:-$(git merge-base HEAD origin/main)}"
pinned="$(sed -n 's/.*SWIFTFORMAT_VERSION: "\(.*\)"/\1/p' .github/workflows/lint.yml)"
installed="$(swiftformat --version)"
if [ "$installed" != "$pinned" ]; then
  echo "error: CI formats with SwiftFormat $pinned, but $installed is installed" >&2
  exit 1
fi

swiftformat . --quiet
swiftlint --strict --quiet
python3 -m unittest discover -q -s Scripts -p 'test_*.py'
python3 Scripts/repo_lint.py
python3 Scripts/comment_lint.py --base "$base"

log="$(mktemp)"
trap 'rm -f "$log"' EXIT
if ! swift test --skip KasetUITests --no-parallel >"$log" 2>&1; then
  grep -E 'error:|recorded an issue|↳|failed after' "$log" || tail -40 "$log"
  exit 1
fi
echo "All checks passed"
