#!/usr/bin/env bash

set -euo pipefail

if [[ $# != 0 && ( $# != 2 || "$1" != --filter || -z "${2:-}" ) ]]; then
  echo "Usage: Scripts/test.sh [--filter PATTERN]" >&2
  exit 2
fi

results="$(mktemp -d "${TMPDIR:-/tmp}/kaset-tests.XXXXXXXX")"
trap 'rm -rf "$results"' EXIT
swift test --disable-xctest --no-parallel --xunit-output "$results/tests.xml" "$@"

python3 - "$results" <<'PY'
from pathlib import Path
import sys
import xml.etree.ElementTree as ET

for report in Path(sys.argv[1]).glob("*.xml"):
    if any(test.find("skipped") is None for test in ET.parse(report).iter("testcase")):
        sys.exit(0)
sys.exit("No tests ran. Check the filter with swift test list --disable-xctest and look for skipped tests.")
PY
