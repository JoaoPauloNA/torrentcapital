#!/bin/bash
set -euo pipefail
TORRENTCAPITAL_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TORRENTCAPITAL_CACHE="${TORRENTCAPITAL_BUILD_DIR:-$HOME/Library/Caches/TorrentCapitalBuild}"
TORRENTCAPITAL_OUTPUT="${1:-$TORRENTCAPITAL_CACHE/dist}"
export MACOSX_DEPLOYMENT_TARGET=14.0
export CARGO_TARGET_DIR="$TORRENTCAPITAL_CACHE/rust"
export TORRENTCAPITAL_RUST_LIB_DIR="$CARGO_TARGET_DIR/release"
cd "$TORRENTCAPITAL_ROOT"
mkdir -p "$TORRENTCAPITAL_OUTPUT" "$TORRENTCAPITAL_CACHE"
cargo build --release --locked --manifest-path engine/Cargo.toml
swift build -c release --scratch-path "$TORRENTCAPITAL_CACHE/swift"
TORRENTCAPITAL_BIN="$(swift build -c release --scratch-path "$TORRENTCAPITAL_CACHE/swift" --show-bin-path)"
TORRENTCAPITAL_APP="$TORRENTCAPITAL_OUTPUT/TorrentCapital.app"
mkdir -p "$TORRENTCAPITAL_APP/Contents/"{MacOS,Frameworks,Resources}
cp "$TORRENTCAPITAL_BIN/TorrentCapital" "$TORRENTCAPITAL_APP/Contents/MacOS/TorrentCapital"
cp "$TORRENTCAPITAL_RUST_LIB_DIR/libtorrentcapital_engine.dylib" "$TORRENTCAPITAL_APP/Contents/Frameworks/"
cp Info.plist "$TORRENTCAPITAL_APP/Contents/Info.plist"
if [[ -n "${TORRENTCAPITAL_VERSION:-}" ]]; then /usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $TORRENTCAPITAL_VERSION" "$TORRENTCAPITAL_APP/Contents/Info.plist"; fi
if [[ -n "${TORRENTCAPITAL_BUILD:-}" ]]; then /usr/libexec/PlistBuddy -c "Set :CFBundleVersion $TORRENTCAPITAL_BUILD" "$TORRENTCAPITAL_APP/Contents/Info.plist"; fi
SPARKLE_FRAMEWORK="$TORRENTCAPITAL_CACHE/swift/artifacts/sparkle/Sparkle/Sparkle.xcframework/macos-arm64_x86_64/Sparkle.framework"
ditto "$SPARKLE_FRAMEWORK" "$TORRENTCAPITAL_APP/Contents/Frameworks/Sparkle.framework"
install_name_tool -id '@rpath/libtorrentcapital_engine.dylib' "$TORRENTCAPITAL_APP/Contents/Frameworks/libtorrentcapital_engine.dylib"
install_name_tool -change libtorrentcapital_engine.dylib '@rpath/libtorrentcapital_engine.dylib' "$TORRENTCAPITAL_APP/Contents/MacOS/TorrentCapital"
sips -s format png "$TORRENTCAPITAL_ROOT/logo.svg" --out "$TORRENTCAPITAL_CACHE/Brand.png" >/dev/null
cp "$TORRENTCAPITAL_CACHE/Brand.png" "$TORRENTCAPITAL_APP/Contents/Resources/Brand.png"
swift scripts/icon.swift "$TORRENTCAPITAL_CACHE/AppIcon.iconset" "$TORRENTCAPITAL_CACHE/Brand.png"
iconutil -c icns "$TORRENTCAPITAL_CACHE/AppIcon.iconset" -o "$TORRENTCAPITAL_APP/Contents/Resources/AppIcon.icns"
cp LICENSE NOTICE assets/third-party-notices.txt "$TORRENTCAPITAL_APP/Contents/Resources/"
codesign --force --sign - "$TORRENTCAPITAL_APP/Contents/Frameworks/libtorrentcapital_engine.dylib"
codesign --force --sign - "$TORRENTCAPITAL_APP"
codesign --verify --deep --strict "$TORRENTCAPITAL_APP"
printf '\nApp criado: %s\n' "$TORRENTCAPITAL_APP"
