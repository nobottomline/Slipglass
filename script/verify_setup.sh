#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
LUMA_BUILD_CONFIG=debug ./script/build_and_run.sh --build
bin=$(swift build --show-bin-path)
out=$(mktemp -d "$PWD/.build/check.XXXXXXXX")
trap 'rm -rf "$out"' EXIT
app="$out/LumaKey.app"
ditto dist/LumaKey.app "$app"
plutil -replace CFBundleIdentifier -string app.lumakey.qa.setup "$app/Contents/Info.plist"
swiftc -swift-version 6 -target "$(uname -m)-apple-macos15.0" -D SETUP_CHECK -I "$bin" \
  Sources/LumaKey/*.swift script/SetupChecks.swift script/CheckCapture.swift "$bin"/{KeyboardShortcuts,LumaCore}.o \
  -o "$app/Contents/MacOS/LumaKey"
codesign --force --sign - "$app"
if [[ $# -gt 0 ]]; then open -W -n "$app" --args "$@"; else open -W -n "$app"; fi
cat "$out/report"
grep -q '^PASS complete' "$out/report"
cp "$out"/*.png dist/
