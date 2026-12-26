#!/bin/bash
# Builds build/Notewake.app. CONFIG=debug|release. SIGN="identity" signs it; without SIGN it is ad-hoc signed.
set -euo pipefail
cd "$(dirname "$0")/.."
CONFIG=${CONFIG:-release}; SIGN=${SIGN:--}; APP=build/Notewake.app
swift build -c "$CONFIG"
BIN=$(swift build -c "$CONFIG" --show-bin-path)
rm -rf "$APP"; mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN/Notewake" "$BIN/notewake-mcp" "$APP/Contents/MacOS/"
cp Resources/Info.plist "$APP/Contents/"
[ -f publik-app-token.txt ] && cp publik-app-token.txt "$APP/Contents/Resources/"
swift scripts/icon.swift build/Notewake.iconset && iconutil -c icns build/Notewake.iconset -o "$APP/Contents/Resources/Notewake.icns"
STAMP=(); [ "$SIGN" != "-" ] && STAMP=(--timestamp)
codesign --force --options runtime ${STAMP[@]+"${STAMP[@]}"} -s "$SIGN" "$APP/Contents/MacOS/notewake-mcp"
codesign --force --options runtime ${STAMP[@]+"${STAMP[@]}"} --entitlements Resources/Notewake.entitlements -s "$SIGN" "$APP"
codesign --verify --strict "$APP" && echo "Built $APP"
