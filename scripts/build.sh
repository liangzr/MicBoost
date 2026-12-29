#!/bin/bash
# Builds and signs MicBoost.app into ~/Applications, or into $DEST if set.
# macOS ties granted permissions to the signature. The default ad hoc signature
# changes with every build; name a certificate in $CODESIGN_IDENTITY to keep them.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP="${DEST:-$HOME/Applications}/MicBoost.app"
LIB="$ROOT/Libraries"
"$ROOT/scripts/libraries.sh"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
swiftc -O -swift-version 5 -target arm64-apple-macos14.2 "$ROOT"/Sources/*.swift -import-objc-header "$LIB/bridge.h" \
    "$LIB/libdf.a" "$LIB/libecho.a" -lc++ -Xlinker -dead_strip -o "$APP/Contents/MacOS/MicBoost"
strip -S -x "$APP/Contents/MacOS/MicBoost"
cp "$ROOT/Info.plist" "$APP/Contents/Info.plist"
cp "$ROOT/AppIcon.icns" "$ROOT/LICENSE" "$ROOT/THIRD-PARTY-NOTICES.txt" "$LIB/deepfilter/DeepFilterNet3_onnx.tar.gz" "$APP/Contents/Resources/"
codesign --force --timestamp=none --sign "${CODESIGN_IDENTITY:--}" "$APP"
