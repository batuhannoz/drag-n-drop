#!/bin/zsh

set -euo pipefail

cd "$(dirname "$0")"

if ! command -v create-dmg >/dev/null 2>&1; then
	echo "error: create-dmg is not installed. Install it with: brew install create-dmg" >&2
	exit 1
fi

./build.sh release
swift Tools/GenerateDMGBackground.swift

rm -f Raf.dmg

create-dmg \
	--volname "Raf" \
	--volicon "Resources/AppIcon.icns" \
	--background "Resources/dmg-background.png" \
	--window-pos 200 120 \
	--window-size 660 440 \
	--icon-size 110 \
	--icon "Raf.app" 175 170 \
	--hide-extension "Raf.app" \
	--app-drop-link 485 170 \
	"Raf.dmg" \
	"build/Raf.app"

echo "Built Raf.dmg"
