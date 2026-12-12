#!/bin/zsh

set -euo pipefail

cd "$(dirname "$0")"

CONFIGURATION="${1:-release}"
APP_BUNDLE="build/Raf.app"

echo "Building Raf ($CONFIGURATION)…"
swift build -c "$CONFIGURATION" --product Raf

BIN_PATH="$(swift build -c "$CONFIGURATION" --product Raf --show-bin-path)"

rm -rf "$APP_BUNDLE"
mkdir -p "$APP_BUNDLE/Contents/MacOS" "$APP_BUNDLE/Contents/Resources"

cp "$BIN_PATH/Raf" "$APP_BUNDLE/Contents/MacOS/Raf"
cp Info.plist "$APP_BUNDLE/Contents/Info.plist"

if [[ -f Resources/AppIcon.icns ]]; then
	cp Resources/AppIcon.icns "$APP_BUNDLE/Contents/Resources/AppIcon.icns"
fi

codesign --force --sign - "$APP_BUNDLE" >/dev/null 2>&1

echo "Built $APP_BUNDLE"
