#!/bin/bash
# Downloads the prebuilt static libraries, which are too large for Git.
# Libraries/README.md explains how to build them yourself.
set -euo pipefail
cd "$(dirname "$0")/../Libraries"
SHA=b517daa87c3fe4eb2253e0a483bc0b6b0e3442e5dcbe22d53c1a24e150395fcc
[ -f libdf.a ] && [ -f libecho.a ] && [ "$(cat .version 2>/dev/null)" = "$SHA" ] && exit 0
ARCHIVE="$(mktemp)"
trap 'rm -f "$ARCHIVE"' EXIT
curl -fL --retry 3 --progress-bar -o "$ARCHIVE" https://github.com/liangzr/MicBoost/releases/download/libraries-1/libraries-arm64.tar.xz
echo "$SHA  $ARCHIVE" | shasum -a 256 -c - >/dev/null
tar -xJf "$ARCHIVE"
echo "$SHA" > .version
