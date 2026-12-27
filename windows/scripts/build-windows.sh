#!/bin/bash
# Cross-compiles Notewake for Windows x64 on a Mac or Linux PC into dist/: a zip and an installer.
# Needs: rustup target add x86_64-pc-windows-gnu, mingw-w64, makensis, node (for the Tauri command).
set -euo pipefail
cd "$(dirname "$0")/.."
T=x86_64-pc-windows-gnu; V=$(sed -n 's/^version = "\(.*\)"/\1/p' Cargo.toml | head -1); SHERPA=1.13.8
FREE=$(df -k . | awk 'END{print int($4/1048576)}'); [ "$FREE" -ge 4 ] || { echo "Only $FREE GB free"; exit 1; }
if [ ! -f vendor/win/sherpa-onnx-c-api.dll ]; then
  W=$(mktemp -d); N=sherpa-onnx-v$SHERPA-win-x64-shared-MT-Release-no-tts-lib
  curl -sSfL "https://github.com/k2-fsa/sherpa-onnx/releases/download/v$SHERPA/$N.tar.bz2" -o "$W/a.tbz"
  echo "a1253e665c4f236119c443c8932a8acfca32a546c78c05962d483c9a0eae21b7  $W/a.tbz" | shasum -a 256 -c -
  tar xjf "$W/a.tbz" -C "$W"; mkdir -p vendor/win; cp "$W/$N/lib/onnxruntime.dll" "$W/$N/lib/sherpa-onnx-c-api.dll" vendor/win/; rm -rf "$W"
fi
# Keeps this computer's folder names out of the exe.
S=$'\x1f'; export CARGO_ENCODED_RUSTFLAGS="--remap-path-prefix=$HOME/.cargo=cargo${S}--remap-path-prefix=$PWD=notewake${S}--remap-path-prefix=$(rustc --print sysroot)=rust"
rm -rf dist; mkdir -p dist
cargo build --release --target $T -p notewake-kit --bin notewake-mcp
cp target/$T/release/notewake-mcp.exe dist/
(cd app && npx --yes @tauri-apps/cli@2.13.1 build --target $T --bundles nsis)
D="dist/Notewake"; mkdir -p "$D"
cp target/$T/release/notewake.exe "$D/Notewake.exe"; mv dist/notewake-mcp.exe "$D/"
cp "$(find target/$T/release -name WebView2Loader.dll -path '*x64*' | head -1)" vendor/win/*.dll THIRD-PARTY.md "$D/"; cp LICENSE "$D/LICENSE.txt"; cp TESTING.md "$D/" 2>/dev/null || true
(cd dist && zip -qr "Notewake-$V-windows-x64.zip" Notewake)
cp target/$T/release/bundle/nsis/Notewake_${V}_x64-setup.exe "dist/Notewake-$V-windows-x64-setup.exe"
(cd dist && shasum -a 256 *.zip *.exe > SHA256SUMS.txt); ls -la dist "$D"
