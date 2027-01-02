#!/bin/bash
set -euo pipefail

if [[ $# -lt 2 ]]; then
  echo "Usage: $0 <App.app> <identity> [--hardened]" >&2
  exit 2
fi

app="$1"
identity="$2"
hardened=0
if [[ "${3:-}" == "--hardened" ]]; then
  hardened=1
fi

repo_root="$(cd "$(dirname "$0")/.." && pwd)"
entitlements="$repo_root/Assets/Entitlements.plist"

sign_item() {
  local target="$1"
  shift
  if [[ "$hardened" -eq 1 && "$identity" != "-" ]]; then
    codesign --force --options runtime --timestamp --sign "$identity" "$@" "$target"
  else
    codesign --force --sign "$identity" "$@" "$target"
  fi
}

sparkle="$app/Contents/Frameworks/Sparkle.framework"
if [[ -d "$sparkle" ]]; then
  version_dir="$sparkle/Versions/B"
  for nested in \
    "$version_dir/XPCServices/Installer.xpc" \
    "$version_dir/XPCServices/Downloader.xpc" \
    "$version_dir/Autoupdate" \
    "$version_dir/Updater.app"
  do
    if [[ -e "$nested" ]]; then
      sign_item "$nested"
    fi
  done
  sign_item "$sparkle"
fi

tinyasr="$app/Contents/Frameworks/TinyASR.framework"
if [[ -d "$tinyasr" ]]; then
  sign_item "$tinyasr"
fi

if [[ "$hardened" -eq 1 && "$identity" != "-" && -f "$entitlements" ]]; then
  sign_item "$app" --entitlements "$entitlements"
else
  sign_item "$app"
fi

codesign --verify --deep --strict "$app"
