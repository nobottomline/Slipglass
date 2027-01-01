#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

allow_dev_sign=0
universal=1
notary_profile="${NOTARY_PROFILE:-}"
sparkle_account="${SPARKLE_ACCOUNT:-slipglass}"
sparkle_key_file="${SPARKLE_ED_KEY_FILE:-}"
repo="${SLIPGLASS_REPO:-nobottomline/Slipglass}"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --allow-dev-sign) allow_dev_sign=1; shift ;;
    --arm64-only) universal=0; shift ;;
    --universal) universal=1; shift ;;
    --notary-profile) notary_profile="${2:-}"; shift 2 ;;
    --ed-key-file) sparkle_key_file="${2:-}"; shift 2 ;;
    --repo) repo="${2:-}"; shift 2 ;;
    -h|--help)
      cat <<'EOF'
Usage: ./script/release.sh [options]

Builds a signed release archive (.zip), installer (.dmg), and Sparkle 2 appcast.xml
under dist/release/.

Options:
  --notary-profile <name>  Notarize and staple with `xcrun notarytool` keychain profile
                           (or set NOTARY_PROFILE env var).
  --ed-key-file <path>     Path to Sparkle EdDSA private key file (or set
                           SPARKLE_ED_KEY_FILE; defaults to
                           ~/.config/slipglass/sparkle_ed25519.key if present,
                           otherwise uses login Keychain account "slipglass").
  --arm64-only             Build Apple Silicon only instead of Universal (arm64 + x86_64).
  --allow-dev-sign         Permit local dry-run signing with Apple Development when
                           Developer ID Application is not installed yet.
  --repo <owner/name>      GitHub repository slug (default: nobottomline/Slipglass).
EOF
      exit 0
      ;;
    *) echo "Unknown option: $1" >&2; exit 2 ;;
  esac
done

version=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" Assets/Info.plist)
build_number=$(/usr/libexec/PlistBuddy -c "Print :CFBundleVersion" Assets/Info.plist)
min_os=$(/usr/libexec/PlistBuddy -c "Print :LSMinimumSystemVersion" Assets/Info.plist)
public_key=$(/usr/libexec/PlistBuddy -c "Print :SUPublicEDKey" Assets/Info.plist)

if [[ -z "$version" || -z "$build_number" || -z "$public_key" ]]; then
  echo "Assets/Info.plist is missing version, build number, or SUPublicEDKey." >&2
  exit 1
fi

sign_identity="${LUMA_SIGN_IDENTITY:-}"
is_developer_id=0
if [[ -z "$sign_identity" ]]; then
  sign_identity=$(security find-identity -v -p codesigning 2>/dev/null \
    | awk '/"Developer ID Application:/ { print $2; exit }')
fi
if [[ -n "$sign_identity" ]] && security find-identity -v -p codesigning 2>/dev/null \
  | grep -F "$sign_identity" | grep -q '"Developer ID Application:'; then
  is_developer_id=1
fi

if [[ "$is_developer_id" -ne 1 ]]; then
  if [[ "$allow_dev_sign" -ne 1 ]]; then
    cat >&2 <<'EOF'
Error: No "Developer ID Application" signing certificate found in login Keychain.

To create one for notarized public GitHub releases:
  1. Open Xcode -> Settings -> Accounts -> select your paid Apple Developer team
  2. Click "Manage Certificates..." -> "+" -> "Developer ID Application"
  3. Re-run ./script/release.sh

For a local dry-run build without Developer ID, pass --allow-dev-sign.
EOF
    exit 1
  fi
  if [[ -z "$sign_identity" ]]; then
    sign_identity=$(security find-identity -v -p codesigning 2>/dev/null \
      | awk '/"Apple Development:/ { print $2; exit }')
  fi
  if [[ -z "$sign_identity" ]]; then
    echo "Error: No signing identity found in login Keychain." >&2
    exit 1
  fi
  echo "Warning: Building dry-run release signed with local development identity (not for public distribution)." >&2
fi

LUMA_BUILD_CONFIG=release \
  LUMA_UNIVERSAL="$universal" \
  LUMA_SIGN_IDENTITY="$sign_identity" \
  LUMA_HARDENED_RUNTIME=1 \
  ./script/build_and_run.sh --build

sign_update=".build/artifacts/sparkle/Sparkle/bin/sign_update"
if [[ ! -x "$sign_update" ]]; then
  echo "Error: Sparkle sign_update tool not found at $sign_update" >&2
  exit 1
fi

out_dir="$PWD/dist/release"
rm -rf "$out_dir"
mkdir -p "$out_dir"

stage=$(mktemp -d "$PWD/dist/release-stage.XXXXXXXX")
trap 'rm -rf "$stage"' EXIT

app="$stage/Slipglass.app"
ditto dist/Slipglass.app "$app"

zip_name="Slipglass-${version}.zip"
dmg_name="Slipglass-${version}.dmg"
zip_path="$out_dir/$zip_name"
dmg_path="$out_dir/$dmg_name"
appcast_path="$out_dir/appcast.xml"

build_zip() {
  rm -f "$zip_path"
  ditto -c -k --sequesterRsrc --keepParent "$app" "$zip_path"
}

build_dmg() {
  rm -f "$dmg_path"
  if command -v dmgbuild >/dev/null 2>&1; then
    dmgbuild -s script/dmg_settings.py \
      -D "app=$app" \
      -D "icon=$PWD/Assets/AppIcon.icns" \
      -D "background=$PWD/Assets/dmg-background.tiff" \
      "Slipglass" "$dmg_path"
  elif command -v uvx >/dev/null 2>&1; then
    uvx --from dmgbuild dmgbuild -s script/dmg_settings.py \
      -D "app=$app" \
      -D "icon=$PWD/Assets/AppIcon.icns" \
      -D "background=$PWD/Assets/dmg-background.tiff" \
      "Slipglass" "$dmg_path"
  else
    echo "Error: dmgbuild (or uvx) is required to package styled Slipglass.dmg." >&2
    exit 1
  fi

  if [[ "$is_developer_id" -eq 1 ]]; then
    codesign --force --timestamp --sign "$sign_identity" "$dmg_path"
  else
    codesign --force --sign "$sign_identity" "$dmg_path"
  fi
}

build_zip

if [[ -n "$notary_profile" ]]; then
  if [[ "$is_developer_id" -ne 1 ]]; then
    echo "Error: Notarization requires a Developer ID Application certificate." >&2
    exit 1
  fi
  echo "Submitting $zip_name for Apple notarization..."
  xcrun notarytool submit "$zip_path" --keychain-profile "$notary_profile" --wait
  xcrun stapler staple "$app"
  xcrun stapler validate "$app"
  build_zip
fi

build_dmg

if [[ -n "$notary_profile" ]]; then
  echo "Submitting $dmg_name for Apple notarization..."
  xcrun notarytool submit "$dmg_path" --keychain-profile "$notary_profile" --wait
  xcrun stapler staple "$dmg_path"
  xcrun stapler validate "$dmg_path"
fi

if [[ "$is_developer_id" -eq 1 && -n "$notary_profile" ]]; then
  spctl --assess --type execute --verbose=2 "$app"
  spctl --assess --type open --context context:primary-signature --verbose=2 "$dmg_path"
fi

if [[ -z "$sparkle_key_file" && -f "$HOME/.config/slipglass/sparkle_ed25519.key" ]]; then
  sparkle_key_file="$HOME/.config/slipglass/sparkle_ed25519.key"
fi
sign_args=(--account "$sparkle_account")
if [[ -n "$sparkle_key_file" ]]; then
  sign_args=(--ed-key-file "$sparkle_key_file")
fi

ed_sig=$("$sign_update" "${sign_args[@]}" -p "$zip_path")
"$sign_update" "${sign_args[@]}" --verify "$zip_path" "$ed_sig" >/dev/null
swift - "$public_key" "$ed_sig" "$zip_path" <<'SWIFT'
import CryptoKit
import Foundation

guard CommandLine.arguments.count == 4,
  let pubData = Data(base64Encoded: CommandLine.arguments[1]),
  let sigData = Data(base64Encoded: CommandLine.arguments[2]),
  let pub = try? Curve25519.Signing.PublicKey(rawRepresentation: pubData),
  let archive = try? Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[3])),
  pub.isValidSignature(sigData, for: archive)
else {
  fputs("Error: EdDSA signature does not match SUPublicEDKey in Assets/Info.plist.\n", stderr)
  exit(1)
}
SWIFT
zip_length=$(stat -f%z "$zip_path")
pub_date=$(LC_ALL=C date -u "+%a, %d %b %Y %H:%M:%S +0000")
download_url="https://github.com/${repo}/releases/download/v${version}/${zip_name}"
notes_url="https://github.com/${repo}/releases/tag/v${version}"

python3 - "$version" "$build_number" "$min_os" "$pub_date" "$download_url" "$notes_url" "$ed_sig" "$zip_length" "$appcast_path" <<'PY'
import html, os, re, sys

version, build, min_os, pub_date, download_url, notes_url, ed_sig, length, out_path = sys.argv[1:]

bullets = []
if os.path.exists("CHANGELOG.md"):
    with open("CHANGELOG.md", encoding="utf-8") as f:
        text = f.read()
    m = re.search(rf"^##\s+\[?v?{re.escape(version)}\]?[^\n]*\n(.*?)(?=^##\s|\Z)", text, re.M | re.S)
    if m:
        for line in m.group(1).splitlines():
            s = line.strip()
            if s.startswith("- "):
                bullets.append(s[2:].strip())

if bullets:
    def fmt(line: str) -> str:
        escaped = html.escape(line)
        return re.sub(r"`([^`]+)`", r"<code>\1</code>", escaped)
    items = "".join(f"<li>{fmt(b)}</li>" for b in bullets)
    description_html = f"<ul>{items}</ul>"
else:
    description_html = f"<p>Slipglass {html.escape(version)}.</p>"

xml = f"""<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle" xmlns:dc="http://purl.org/dc/elements/1.1/">
  <channel>
    <title>Slipglass Updates</title>
    <link>https://github.com/{html.escape(download_url.split('/releases/')[0].split('github.com/')[1])}</link>
    <description>Latest Slipglass releases for macOS.</description>
    <language>en</language>
    <item>
      <title>Slipglass {html.escape(version)}</title>
      <link>{html.escape(notes_url)}</link>
      <sparkle:fullReleaseNotesLink>{html.escape(notes_url)}</sparkle:fullReleaseNotesLink>
      <pubDate>{html.escape(pub_date)}</pubDate>
      <sparkle:version>{html.escape(build)}</sparkle:version>
      <sparkle:shortVersionString>{html.escape(version)}</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>{html.escape(min_os)}</sparkle:minimumSystemVersion>
      <description><![CDATA[{description_html}]]></description>
      <enclosure url="{html.escape(download_url)}" sparkle:edSignature="{html.escape(ed_sig)}" length="{html.escape(length)}" type="application/octet-stream" />
    </item>
  </channel>
</rss>
"""
with open(out_path, "w", encoding="utf-8") as f:
    f.write(xml)
PY

echo ""
echo "Release artifacts ready in dist/release/:"
ls -lh "$zip_path" "$dmg_path" "$appcast_path"
echo "Binary architectures: $(lipo -archs "$app/Contents/MacOS/Slipglass")"
echo "EdDSA signature verified: OK"
echo ""
echo "Next step (when ready to publish):"
echo "  gh release create v${version} dist/release/${dmg_name} dist/release/${zip_name} dist/release/appcast.xml --title \"Slipglass ${version}\" --generate-notes"
