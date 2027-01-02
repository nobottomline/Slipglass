#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mode=${1:-run}
config=${SLIPGLASS_BUILD_CONFIG:-release}
if [[ "$mode" == "--debug" ]]; then
  config="debug"
fi
mkdir -p "$PWD/dist"
stage=$(mktemp -d "$PWD/dist/build.XXXXXXXX")
trap 'rm -rf "$stage"' EXIT
app="$stage/Slipglass.app"
contents="$app/Contents"
if [[ ! -e node_modules/.slipglass-lock ]] || ! cmp -s package-lock.json node_modules/.slipglass-lock; then
  npm ci --ignore-scripts --no-audit --no-fund
  cp package-lock.json node_modules/.slipglass-lock
fi
npm run build
arch_flags=()
if [[ "${SLIPGLASS_UNIVERSAL:-0}" == "1" ]]; then
  arch_flags=(--arch arm64 --arch x86_64)
fi
swift build -c "$config" -j 4 ${arch_flags[@]+"${arch_flags[@]}"} --product Slipglass
bin=$(swift build -c "$config" ${arch_flags[@]+"${arch_flags[@]}"} --show-bin-path)
mkdir -p "$contents"/{MacOS,Resources,Frameworks}
cp "$bin/Slipglass" "$contents/MacOS/Slipglass"
while IFS= read -r rpath; do
  if [[ "$rpath" == /Applications/Xcode*.app/* ]]; then
    install_name_tool -delete_rpath "$rpath" "$contents/MacOS/Slipglass" 2>/dev/null || true
  fi
done < <(otool -l "$contents/MacOS/Slipglass" | awk '/cmd LC_RPATH/{f=1;next} f && /path /{print $2; f=0}')
if ! otool -l "$contents/MacOS/Slipglass" | grep -q '@executable_path/../Frameworks'; then
  install_name_tool -add_rpath '@executable_path/../Frameworks' "$contents/MacOS/Slipglass"
fi
cp Assets/Info.plist "$contents"
cp Assets/AppIcon.icns "$contents/Resources/AppIcon.icns"
cp -R "$bin/KeyboardShortcuts_KeyboardShortcuts.bundle" "$contents/Resources/"
sparkle_fw=""
for candidate in \
  "$bin/Sparkle.framework" \
  ".build/artifacts/sparkle/Sparkle/Sparkle.xcframework/macos-arm64_x86_64/Sparkle.framework"
do
  if [[ -d "$candidate" ]]; then
    sparkle_fw="$candidate"
    break
  fi
done
if [[ -z "$sparkle_fw" ]]; then
  echo "Sparkle.framework not found in build output or SwiftPM artifacts." >&2
  exit 1
fi
ditto "$sparkle_fw" "$contents/Frameworks/Sparkle.framework"
tinyasr_fw="Vendor/TinyASR.xcframework/macos-arm64_x86_64/TinyASR.framework"
if [[ ! -d "$tinyasr_fw" ]]; then
  echo "TinyASR.framework not found at $tinyasr_fw (run ./script/build_tinyasr.sh)." >&2
  exit 1
fi
ditto "$tinyasr_fw" "$contents/Frameworks/TinyASR.framework"
cp -R web/dist/* "$contents/Resources/"
if [[ -f .build/checkouts/KeyboardShortcuts/license ]]; then
  cp .build/checkouts/KeyboardShortcuts/license "$contents/Resources/KeyboardShortcuts-LICENSE"
fi
if [[ -f .build/artifacts/sparkle/Sparkle/LICENSE ]]; then
  cp .build/artifacts/sparkle/Sparkle/LICENSE "$contents/Resources/Sparkle-LICENSE"
fi
if [[ -f "$tinyasr_fw/Versions/A/Resources/LICENSE" ]]; then
  cp "$tinyasr_fw/Versions/A/Resources/LICENSE" "$contents/Resources/TinyASR-LICENSE"
fi
sign_identity="${SLIPGLASS_SIGN_IDENTITY:-}"
if [[ -z "$sign_identity" ]]; then
  sign_identity=$(security find-identity -v -p codesigning 2>/dev/null \
    | awk '/"Developer ID Application:/ { print $2; exit }')
fi
if [[ -z "$sign_identity" ]]; then
  sign_identity=$(security find-identity -v -p codesigning 2>/dev/null \
    | awk '/"Apple Development:/ { print $2; exit }')
fi
sign_identity="${sign_identity:--}"
hardened_flag=()
if [[ "${SLIPGLASS_HARDENED_RUNTIME:-0}" == "1" ]]; then
  hardened_flag=(--hardened)
elif [[ "$sign_identity" != "-" ]] && security find-identity -v -p codesigning 2>/dev/null \
  | grep -F "$sign_identity" | grep -q '"Developer ID Application:'; then
  hardened_flag=(--hardened)
fi
./script/sign_app.sh "$app" "$sign_identity" ${hardened_flag[@]+"${hardened_flag[@]}"}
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
