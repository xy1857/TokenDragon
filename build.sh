#!/bin/bash
# Build with SwiftPM and the same locked Rust library used by the tray app.
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p .build/dragon-core
export MACOSX_DEPLOYMENT_TARGET=14.0
export CARGO_TARGET_DIR="$PWD/core/target"
case "${1:-}" in
  --universal) arches=(arm64 x86_64) ;;
  --test|"") arches=("$(uname -m)") ;;
  *) echo "usage: bash build.sh [--test|--universal]" >&2; exit 2 ;;
esac
libs=()
for arch in "${arches[@]}"; do
    target="${arch/arm64/aarch64}-apple-darwin"
    cargo build --manifest-path core/Cargo.toml --locked --release --target "$target"
    libs+=("$CARGO_TARGET_DIR/$target/release/libdragon_core.a")
done
lipo -create "${libs[@]}" -output .build/dragon-core/libdragon_core.a
# SwiftPM doesn't track changes to an external static archive. Pass its
# digest to the driver to invalidate the cached link even on Rust-only edits.
fingerprint="$(shasum -a 256 .build/dragon-core/libdragon_core.a | cut -c1-16)"
flags=(-Xswiftc "-DCORE_$fingerprint")
if [[ "${1:-}" == --test ]]; then
    swift test "${flags[@]}"
    exit
fi
WORK="$(mktemp -d "$PWD/.build/pack.XXXXXXXX")"
trap 'rm -rf "$WORK"' EXIT
bins=()
for arch in "${arches[@]}"; do
    triple="$arch-apple-macosx14.0"
    swift build -c release --triple "$triple" "${flags[@]}"
    # Some SwiftPM versions reuse the same Release directory across triples.
    cp "$(swift build -c release --triple "$triple" --show-bin-path)/TokenDragon" "$WORK/$arch"
    lipo "$WORK/$arch" -verify_arch "$arch"
    bins+=("$WORK/$arch")
done
APP="$WORK/TokenDragon.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
swiftc -O Sources/TokenDragon/DragonArt.swift Scripts/ExportArt.swift -o "$WORK/export-art"
"$WORK/export-art" "$WORK/art"
iconutil -c icns "$WORK/art/AppIcon.iconset" -o "$APP/Contents/Resources/AppIcon.icns"
lipo -create "${bins[@]}" -output "$APP/Contents/MacOS/TokenDragon"
chmod 755 "$APP/Contents/MacOS/TokenDragon"
install -m 644 Scripts/meter_bridge.py "$APP/Contents/Resources/meter_bridge.py"
install -m 644 LICENSE "$APP/Contents/Resources/LICENSE.txt"
python3 ci/notices.py core/Cargo.toml "$APP/Contents/Resources/THIRD-PARTY.txt"
install -m 644 Scripts/Info.plist "$APP/Contents/Info.plist"
plutil -lint "$APP/Contents/Info.plist"
codesign --force --sign - --identifier local.tokendragon.menubar --timestamp=none "$APP"
codesign --verify --strict --verbose=2 "$APP"
if [[ -e TokenDragon.app ]]; then
    [[ "$(plutil -extract CFBundleIdentifier raw TokenDragon.app/Contents/Info.plist)" == local.tokendragon.menubar ]] || {
        echo "输出位置存在其他应用，已保留。" >&2
        exit 1
    }
    previous="$(mktemp -d "$PWD/.build/previous.XXXXXXXX")/TokenDragon.app"
    mv TokenDragon.app "$previous"
fi
if ! mv "$APP" TokenDragon.app; then
    if [[ -n "${previous:-}" ]]; then mv "$previous" TokenDragon.app; fi
    exit 1
fi
echo "Built $PWD/TokenDragon.app"
