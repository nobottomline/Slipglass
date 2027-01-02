#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
SLIPGLASS_BUILD_CONFIG=debug ./script/build_and_run.sh --build
bin=$(swift build --show-bin-path)
out=$(mktemp -d "$PWD/.build/research.XXXXXXXX")
trap 'rm -rf "$out"' EXIT
app="$out/Slipglass.app"
ditto dist/Slipglass.app "$app"
rm -rf "$app/Contents/Frameworks/Sparkle.framework"
plutil -replace CFBundleIdentifier -string com.greatlove.slipglass.qa.research "$app/Contents/Info.plist"
swiftc -j 4 -swift-version 6 -target "$(uname -m)-apple-macos15.0" -D SETUP_CHECK -I "$bin" \
  -F Vendor/TinyASR.xcframework/macos-arm64_x86_64 -framework TinyASR \
  -Xlinker -rpath -Xlinker @executable_path/../Frameworks \
  Sources/Slipglass/*.swift script/ResearchChecks.swift "$bin"/{KeyboardShortcuts,SlipglassCore}.o \
  -o "$app/Contents/MacOS/Slipglass"
./script/sign_app.sh "$app" -
open -W -n "$app"
cat "$out/report"
grep -q '^PASS research' "$out/report"
cp "$out"/*.png dist/
