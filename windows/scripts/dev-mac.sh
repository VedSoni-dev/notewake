#!/bin/bash
# Runs the Windows app's window on a Mac for development, as "Notewake Windows Dev", away from the real Mac app and its meetings.
set -euo pipefail
cd "$(dirname "$0")/.."
cargo build -p notewake -p notewake-kit
A="target/Notewake Windows Dev.app"; mkdir -p "$A/Contents/MacOS"
cp target/debug/notewake "$A/Contents/MacOS/notewake-windows-dev"; cp target/debug/notewake-mcp "$A/Contents/MacOS/"
cat > "$A/Contents/Info.plist" <<'P'
<?xml version="1.0" encoding="UTF-8"?><!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd"><plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>notewake-windows-dev</string><key>CFBundleIdentifier</key><string>com.vedsoni.notewake.windowsdev</string><key>CFBundleName</key><string>Notewake Windows Dev</string>
<key>CFBundlePackageType</key><string>APPL</string><key>CFBundleVersion</key><string>1</string><key>LSMinimumSystemVersion</key><string>14.0</string><key>NSHighResolutionCapable</key><true/>
<key>NSMicrophoneUsageDescription</key><string>Testing Notewake for Windows. Audio is not saved.</string><key>NSAudioCaptureUsageDescription</key><string>Testing Notewake for Windows. Audio is not saved.</string>
</dict></plist>
P
codesign --force -s - "$A" 2>/dev/null
ENVS=(); for v in NOTEWAKE_HOME NOTEWAKE_MODELS NOTEWAKE_GATE NOTEWAKE_OLLAMA NOTEWAKE_SCRIPT; do [ -n "${!v:-}" ] && ENVS+=(--env "$v=${!v}"); done
open -n ${ENVS[@]+"${ENVS[@]}"} "$A" ${1+--args "$@"}
