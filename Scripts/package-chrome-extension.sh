#!/usr/bin/env bash

set -euo pipefail

ROOT=$(cd "$(dirname "$0")/.." && pwd)

if [[ $# -ne 2 ]]; then
  echo "Usage: Scripts/package-chrome-extension.sh VERSION OUTPUT.zip" >&2
  exit 1
fi

VERSION="$1"
OUTPUT_DIR=$(mkdir -p "$(dirname "$2")" && cd "$(dirname "$2")" && pwd)
OUTPUT="$OUTPUT_DIR/$(basename "$2")"
STAGE=$(mktemp -d "${TMPDIR:-/tmp}/kaset-chrome-extension.XXXXXX")
trap 'rm -rf "$STAGE"' EXIT

cp -R "$ROOT/BrowserExtension/." "$STAGE/"

python3 - "$STAGE/manifest.json" "$VERSION" <<'PY'
import json
import re
import sys

path, version = sys.argv[1], sys.argv[2]
with open(path, encoding="utf-8") as handle:
    manifest = json.load(handle)

def is_valid(candidate):
    parts = candidate.split(".")
    return (
        all(re.fullmatch(r"0|[1-9]\d*", part) and int(part) <= 65535 for part in parts)
        and any(int(part) for part in parts)
    )


match = re.match(r"\d+(?:\.\d+){0,3}", version)
numeric = match.group(0) if match and is_valid(match.group(0)) else manifest["version"]
manifest["version"] = numeric
if numeric != version:
    manifest["version_name"] = version
with open(path, "w", encoding="utf-8") as handle:
    json.dump(manifest, handle, indent=2)
    handle.write("\n")
PY

rm -f "$OUTPUT"
(cd "$STAGE" && zip -q -r -X "$OUTPUT" .)
echo "$OUTPUT"
