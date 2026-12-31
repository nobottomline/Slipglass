#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mode=${1:-run}
mkdir -p "$PWD/dist"
stage=$(mktemp -d "$PWD/dist/build.XXXXXXXX")
trap 'rm -rf "$stage"' EXIT
app="$stage/LumaKey.app"
contents="$app/Contents"
if [[ ! -e node_modules/.lumakey-lock ]] || ! cmp -s package-lock.json node_modules/.lumakey-lock; then
  npm ci --ignore-scripts --no-audit --no-fund
  cp package-lock.json node_modules/.lumakey-lock
fi
swift build -j 4 --product LumaKey
bin=$(swift build --show-bin-path)
mkdir -p "$contents"/{MacOS,Resources}
cp "$bin/LumaKey" "$contents/MacOS/LumaKey"
cp Assets/Info.plist "$contents"
cp -R "$bin/KeyboardShortcuts_KeyboardShortcuts.bundle" "$contents/Resources/"
cp Assets/plot.{css,js} Assets/answer.* node_modules/marked/lib/marked.umd.js node_modules/dompurify/dist/purify.min.js node_modules/katex/dist/katex.min.{js,css} "$contents/Resources/"
cp -R node_modules/katex/dist/fonts "$contents/Resources/"
cp Assets/research.{html,css} "$contents/Resources/"
node_modules/.bin/esbuild Assets/research.jsx --bundle --jsx=automatic --minify --target=safari18 \
  --outfile="$contents/Resources/research.js"
for dep in katex marked dompurify react react-dom scheduler lucide-react; do cp "node_modules/$dep/LICENSE" "$contents/Resources/$dep-LICENSE"; done
cp .build/checkouts/KeyboardShortcuts/license "$contents/Resources/KeyboardShortcuts-LICENSE"
codesign --force --sign "${LUMA_SIGN_IDENTITY:--}" "$app"
codesign --verify --strict "$app"
target="$PWD/dist/LumaKey.app"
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
  --debug) lldb "$contents/MacOS/LumaKey" ;;
  --logs|--telemetry) open "$app"; /usr/bin/log stream --level info --predicate 'process == "LumaKey"' ;;
  run) open "$app" ;;
  *) exit 2 ;;
esac
