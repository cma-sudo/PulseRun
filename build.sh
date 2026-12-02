#!/bin/zsh
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")" && pwd)"
DIST_DIR="$ROOT_DIR/dist"
BUNDLE="$DIST_DIR/PulseRun.app"
CACHE_DIR="/tmp/pulserun-swift-cache"
INSTALL=false

if [[ "${1:-}" == "--install" ]]; then
  INSTALL=true
fi

if ! command -v swiftc >/dev/null 2>&1; then
  echo "Error: swiftc not found. Install Xcode Command Line Tools first:"
  echo "  xcode-select --install"
  exit 1
fi

rm -rf "$BUNDLE"
mkdir -p "$BUNDLE/Contents/MacOS" "$BUNDLE/Contents/Resources" "$CACHE_DIR"

cp "$ROOT_DIR/src/Info.plist" "$BUNDLE/Contents/Info.plist"
cp "$ROOT_DIR/src/main.swift" "$BUNDLE/Contents/Resources/main.swift"

echo "▸ Building PulseRun.app..."
swiftc -swift-version 5 -O -module-cache-path "$CACHE_DIR" \
  -framework AppKit \
  -framework SwiftUI \
  -framework CoreGraphics \
  -framework IOKit \
  -o "$BUNDLE/Contents/MacOS/PulseRun" \
  "$ROOT_DIR/src/main.swift"

codesign --force --deep --sign - "$BUNDLE" >/dev/null 2>&1
echo "✓ Built: $BUNDLE"

if $INSTALL; then
  pkill -x PulseRun 2>/dev/null || true
  sleep 0.5
  ditto "$BUNDLE" "/Applications/PulseRun.app"
  open -a "/Applications/PulseRun.app"
  echo "✓ Installed and launched: /Applications/PulseRun.app"
fi
