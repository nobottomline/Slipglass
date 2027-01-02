#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

# Reproducibly builds Vendor/TinyASR.xcframework (Universal macOS arm64 + x86_64)
# from Telegram's zero-dependency Apache-2.0 Rust library (dkaraush/tinyasr).
TINYASR_COMMIT="1aeee83863b9fd795a8b994965d379735dfdab67"
TINYASR_VERSION="0.2.0"

export PATH="$HOME/.cargo/bin:$PATH"
if ! command -v cargo >/dev/null 2>&1; then
  echo "Error: cargo/rustup is required to rebuild Vendor/TinyASR.xcframework." >&2
  exit 1
fi

rustup target add aarch64-apple-darwin x86_64-apple-darwin >/dev/null

stage=$(mktemp -d "${TMPDIR:-/tmp}/tinyasr-xcf.XXXXXXXX")
trap 'rm -rf "$stage"' EXIT

src="$stage/tinyasr"
git clone --depth 1 --filter=blob:none --no-checkout https://github.com/dkaraush/tinyasr.git "$src"
git -C "$src" sparse-checkout set --no-cone Cargo.toml LICENSE README.md /src/ /include/
git -C "$src" checkout "$TINYASR_COMMIT"

for pair in "aarch64-apple-darwin:arm64" "x86_64-apple-darwin:x86_64"; do
  rust_target="${pair%%:*}"
  mac_arch="${pair##*:}"
  (
    cd "$src"
    MACOSX_DEPLOYMENT_TARGET=15.0 \
      RUSTFLAGS="-C strip=symbols -C lto=fat" \
      cargo rustc --release --features c-api --target "$rust_target" --crate-type cdylib -- \
      -C link-arg=-Wl,-install_name,@rpath/TinyASR.framework/Versions/A/TinyASR \
      -C link-arg=-Wl,-dead_strip
  )
  cp "$src/target/$rust_target/release/libtinyasr.dylib" "$stage/TinyASR-${mac_arch}"
done

fw="$stage/TinyASR.framework"
ver="$fw/Versions/A"
mkdir -p "$ver/Headers" "$ver/Modules" "$ver/Resources"

lipo -create "$stage/TinyASR-arm64" "$stage/TinyASR-x86_64" -output "$ver/TinyASR"
cp "$src/include/tinyasr.h" "$ver/Headers/tinyasr.h"
cp "$src/include/tinylid.h" "$ver/Headers/tinylid.h"
cp "$src/LICENSE" "$ver/Resources/LICENSE"

cat > "$ver/Modules/module.modulemap" <<'EOF'
framework module TinyASR {
  header "tinyasr.h"
  header "tinylid.h"
  export *
}
EOF

cat > "$ver/Resources/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleDevelopmentRegion</key><string>en</string>
<key>CFBundleExecutable</key><string>TinyASR</string>
<key>CFBundleIdentifier</key><string>com.greatlove.slipglass.TinyASR</string>
<key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
<key>CFBundleName</key><string>TinyASR</string>
<key>CFBundlePackageType</key><string>FMWK</string>
<key>CFBundleShortVersionString</key><string>${TINYASR_VERSION}</string>
<key>CFBundleVersion</key><string>11</string>
<key>MinimumOSVersion</key><string>15.0</string>
</dict></plist>
EOF

ln -s A "$fw/Versions/Current"
ln -s Versions/Current/TinyASR "$fw/TinyASR"
ln -s Versions/Current/Headers "$fw/Headers"
ln -s Versions/Current/Modules "$fw/Modules"
ln -s Versions/Current/Resources "$fw/Resources"

mkdir -p Vendor
rm -rf Vendor/TinyASR.xcframework
xcodebuild -create-xcframework -framework "$fw" -output Vendor/TinyASR.xcframework

echo "Built Vendor/TinyASR.xcframework:"
lipo -archs Vendor/TinyASR.xcframework/macos-arm64_x86_64/TinyASR.framework/Versions/A/TinyASR
ls -lh Vendor/TinyASR.xcframework/macos-arm64_x86_64/TinyASR.framework/Versions/A/TinyASR
