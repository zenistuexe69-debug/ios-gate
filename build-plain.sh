#!/usr/bin/env bash
#
# Plain clang build — needs macOS + Xcode (or the macOS runner in CI).
# Produces knezigate.dylib, arm64 + arm64e, signed ad-hoc.
#
set -euo pipefail
cd "$(dirname "$0")"

SDK="$(xcrun --sdk iphoneos --show-sdk-path)"
OUT="${1:-knezigate.dylib}"

echo "sdk: $SDK"
xcrun --sdk iphoneos clang \
  -arch arm64 -arch arm64e \
  -dynamiclib -fobjc-arc \
  -miphoneos-version-min=14.0 \
  -isysroot "$SDK" \
  -framework UIKit -framework Foundation -framework Security \
  -install_name @executable_path/knezigate.dylib \
  -Isrc \
  src/KneziAuth.m src/KneziActivationUI.m src/KneziEntry.m \
  -o "$OUT"

if command -v ldid >/dev/null 2>&1; then
  ldid -S "$OUT"
else
  codesign --force --sign - "$OUT"
fi

echo "built: $OUT"
file "$OUT" || true
