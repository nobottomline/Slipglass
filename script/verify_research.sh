#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
LUMA_BUILD_CONFIG=debug ./script/build_and_run.sh --build
bin=$(swift build --show-bin-path)
out=$(mktemp -d "$PWD/.build/research.XXXXXXXX")
trap 'rm -rf "$out"' EXIT
app="$out/LumaKey.app"
ditto dist/LumaKey.app "$app"
plutil -replace CFBundleIdentifier -string app.lumakey.qa.research "$app/Contents/Info.plist"
swiftc -j 4 -swift-version 6 -target "$(uname -m)-apple-macos15.0" -D SETUP_CHECK -I "$bin" \
  Sources/LumaKey/*.swift script/ResearchChecks.swift "$bin"/{KeyboardShortcuts,LumaCore}.o \
  -o "$app/Contents/MacOS/LumaKey"
codesign --force --sign - "$app"
open -W -n "$app"
cat "$out/report"
grep -q '^PASS research' "$out/report"
cp "$out"/*.png dist/
