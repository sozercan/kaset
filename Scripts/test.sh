#!/usr/bin/env bash

set -euo pipefail

if [[ $# != 0 && ( $# != 2 || "$1" != --filter || -z "${2:-}" ) ]]; then
  echo "Usage: Scripts/test.sh [--filter PATTERN]" >&2
  exit 2
fi

log="$(mktemp "${TMPDIR:-/tmp}/kaset-tests.XXXXXXXX")"
trap 'rm -f "$log"' EXIT
swift test --skip KasetUITests --no-parallel "$@" 2>&1 | tee "$log"

if ! grep -Eq 'Test run with [1-9][0-9]* tests? .*passed' "$log"; then
  echo "No passing Swift Testing run found. Check the filter with swift test list." >&2
  exit 1
fi
