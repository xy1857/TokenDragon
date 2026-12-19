#!/bin/bash
# Build on the current Mac. No network dependencies or signing account required.
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p .build
swift build -c release
BIN="$(swift build -c release --show-bin-path)/TokenDragon"
WORK="$(mktemp -d "$PWD/.build/pack.XXXXXXXX")"
trap 'rm -rf "$WORK"' EXIT
APP="$WORK/TokenDragon.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
swiftc -O Sources/TokenDragon/DragonArt.swift Scripts/ExportArt.swift -o "$WORK/export-art"
"$WORK/export-art" "$WORK/art"
iconutil -c icns "$WORK/art/AppIcon.iconset" -o "$APP/Contents/Resources/AppIcon.icns"
install -m 755 "$BIN" "$APP/Contents/MacOS/TokenDragon"
install -m 644 Scripts/Info.plist "$APP/Contents/Info.plist"
plutil -lint "$APP/Contents/Info.plist"
codesign --force --sign - --identifier local.tokendragon.menubar --timestamp=none "$APP"
codesign --verify --strict --verbose=2 "$APP"
if [[ -e TokenDragon.app ]]; then
    [[ "$(plutil -extract CFBundleIdentifier raw TokenDragon.app/Contents/Info.plist)" == local.tokendragon.menubar ]] || {
        echo "输出位置存在其他应用，已保留。" >&2
        exit 1
    }
    mv TokenDragon.app "$WORK/previous.app"
fi
if ! mv "$APP" TokenDragon.app; then
    if [[ -d "$WORK/previous.app" ]]; then mv "$WORK/previous.app" TokenDragon.app; fi
    exit 1
fi
echo "Built $PWD/TokenDragon.app"
