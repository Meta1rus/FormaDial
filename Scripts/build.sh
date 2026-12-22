#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mode="release"
if [[ "$#" -gt 0 && "$1" == "--debug" ]]; then mode="debug"; fi
swift build -c "$mode" --product FormaDial
bin="$(swift build -c "$mode" --show-bin-path)"
app="dist/FormaDial.app"
contents="$app/Contents"
mkdir -p "$contents/MacOS" "$contents/Resources/ru.lproj" .build/AppIcon.iconset
swift Scripts/icon.swift .build/AppIcon.iconset
iconutil -c icns .build/AppIcon.iconset -o "$contents/Resources/AppIcon.icns"
cp Resources/Info.plist "$contents/Info.plist"
cp LICENSE "$contents/Resources/LICENSE"
cp -f "$bin/FormaDial" "$contents/MacOS/FormaDial"
plutil -lint "$contents/Info.plist"
codesign --force --sign - --timestamp=none "$app"
codesign --verify --strict "$app"
echo "$PWD/$app"
