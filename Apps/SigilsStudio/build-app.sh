#!/bin/sh
set -eu

studio_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
app="$studio_dir/.build/Sigils Studio.app"

swift build --package-path "$studio_dir" --build-system native --product sigils-studio
build_dir=$(swift build --package-path "$studio_dir" --build-system native --show-bin-path)

mkdir -p "$app/Contents/MacOS" "$app/Sigils_Sigils.bundle"
cp "$studio_dir/Info.plist" "$app/Contents/Info.plist"
cp "$build_dir/sigils-studio" "$app/Contents/MacOS/sigils-studio.new"
mv -f "$app/Contents/MacOS/sigils-studio.new" "$app/Contents/MacOS/sigils-studio"
rsync -a --delete "$build_dir/Sigils_Sigils.bundle/" "$app/Sigils_Sigils.bundle/"

printf 'Built %s\n' "$app"
