#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mode=${1:-run}
config=${LUMA_BUILD_CONFIG:-release}
if [[ "$mode" == "--debug" ]]; then
  config="debug"
fi
mkdir -p "$PWD/dist"
stage=$(mktemp -d "$PWD/dist/build.XXXXXXXX")
trap 'rm -rf "$stage"' EXIT
app="$stage/Slipglass.app"
contents="$app/Contents"
if [[ ! -e node_modules/.lumakey-lock ]] || ! cmp -s package-lock.json node_modules/.lumakey-lock; then
  npm ci --ignore-scripts --no-audit --no-fund
  cp package-lock.json node_modules/.lumakey-lock
fi
npm run build
swift build -c "$config" -j 4 --product LumaKey
bin=$(swift build -c "$config" --show-bin-path)
mkdir -p "$contents"/{MacOS,Resources}
cp "$bin/LumaKey" "$contents/MacOS/Slipglass"
cp Assets/Info.plist "$contents"
cp Assets/AppIcon.icns "$contents/Resources/AppIcon.icns"
cp -R "$bin/KeyboardShortcuts_KeyboardShortcuts.bundle" "$contents/Resources/"
cp -R web/dist/* "$contents/Resources/"
if [[ -f .build/checkouts/KeyboardShortcuts/license ]]; then
  cp .build/checkouts/KeyboardShortcuts/license "$contents/Resources/KeyboardShortcuts-LICENSE"
fi
sign_identity="${LUMA_SIGN_IDENTITY:-}"
if [[ -z "$sign_identity" ]]; then
  sign_identity=$(security find-identity -v -p codesigning 2>/dev/null \
    | awk '/"Apple Development:/ { print $2; exit }')
fi
sign_identity="${sign_identity:--}"
codesign --force --sign "$sign_identity" "$app"
codesign --verify --strict "$app"
target="$PWD/dist/Slipglass.app"
if [[ -d "$target" ]]; then mv "$target" "$stage/previous.app"; fi
if ! mv "$app" "$target"; then
    if [[ -d "$stage/previous.app" ]]; then mv "$stage/previous.app" "$target"; fi
    exit 1
fi
app="$target"
contents="$app/Contents"
case "$mode" in
  --build) ;;
  --verify) rm -f dist/verified; /usr/bin/open -W -n "$app" --args --verify; test -f dist/verified ;;
  --demo) /usr/bin/open -n "$app" --args --demo ;;
  --debug) lldb "$contents/MacOS/Slipglass" ;;
  --logs|--telemetry) open "$app"; /usr/bin/log stream --level info --predicate 'process == "Slipglass"' ;;
  run) open "$app" ;;
  *) exit 2 ;;
esac
