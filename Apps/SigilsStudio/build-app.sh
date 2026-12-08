#!/bin/sh
set -eu

studio_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
app="$studio_dir/.build/Sigils Studio.app"
iconset="$studio_dir/.build/SigilsStudio.iconset"

swift build --package-path "$studio_dir" --build-system native --product sigils-studio
build_dir=$(swift build --package-path "$studio_dir" --build-system native --show-bin-path)

rm -rf "$app/Sigils_Sigils.bundle"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources/Sigils_Sigils.bundle"
cp "$studio_dir/Info.plist" "$app/Contents/Info.plist"
cp "$build_dir/sigils-studio" "$app/Contents/MacOS/sigils-studio.new"
mv -f "$app/Contents/MacOS/sigils-studio.new" "$app/Contents/MacOS/sigils-studio"
rsync -a --delete "$build_dir/Sigils_Sigils.bundle/" "$app/Contents/Resources/Sigils_Sigils.bundle/"

rm -rf "$iconset"
swift "$studio_dir/Scripts/BuildIcon.swift" "$iconset"
mkdir -p "$app/Contents/Resources"
iconutil -c icns "$iconset" -o "$app/Contents/Resources/SigilsStudio.icns"
codesign --force --deep --sign - "$app" >/dev/null

printf 'Built %s\n' "$app"
