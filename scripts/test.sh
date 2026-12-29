#!/bin/bash
# Builds the app into build/ and runs its audio checks. Needs no microphone.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DEST="$ROOT/build" "$ROOT/scripts/build.sh"
"$ROOT/build/MicBoost.app/Contents/MacOS/MicBoost" --selftest
