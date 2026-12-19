#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build desktop/ui/art desktop/src-tauri/icons
swiftc -O Sources/TokenDragon/DragonArt.swift Scripts/WebArt.swift -o .build/web-art
.build/web-art
