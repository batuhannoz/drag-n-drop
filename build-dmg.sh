#!/bin/zsh

set -euo pipefail

cd "$(dirname "$0")"

if ! command -v create-dmg >/dev/null 2>&1; then
	echo "error: create-dmg is not installed. Install it with: brew install create-dmg" >&2
	exit 1
fi

./build.sh release
swift Tools/GenerateDMGBackground.swift

SIGN_IDENTITY="${DEVELOPER_ID_NAME:-}"
if [ -z "$SIGN_IDENTITY" ]; then
	SIGN_IDENTITY="$(security find-identity -v -p codesigning 2>/dev/null | sed -n 's/.*"\(Developer ID Application: [^"]*\)".*/\1/p' | head -n 1 || true)"
fi

if [ -n "$SIGN_IDENTITY" ]; then
	echo "Signing Raf.app with: $SIGN_IDENTITY"
	codesign --force --deep --options runtime --timestamp --sign "$SIGN_IDENTITY" "build/Raf.app"
else
	echo "warning: No 'Developer ID Application' certificate found; Raf.dmg will not be notarized." >&2
fi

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

if [ -n "$SIGN_IDENTITY" ]; then
	codesign --force --timestamp --sign "$SIGN_IDENTITY" "Raf.dmg"
	if [ -n "${NOTARY_PROFILE:-}" ]; then
		echo "Submitting Raf.dmg for notarization (profile: $NOTARY_PROFILE)..."
		xcrun notarytool submit "Raf.dmg" --keychain-profile "$NOTARY_PROFILE" --wait
		xcrun stapler staple "Raf.dmg"
		echo "Notarized and stapled Raf.dmg"
	else
		echo "warning: NOTARY_PROFILE is not set; skipping notarization. Run: xcrun notarytool store-credentials <profile> ..." >&2
	fi
fi

echo "Built Raf.dmg"
