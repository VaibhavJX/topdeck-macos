#!/bin/bash
set -euo pipefail

source_directory="$(cd "$(dirname "$0")" && pwd)"
destination="${1:-$source_directory/dist}"
mkdir -p "$destination"
destination="$(cd "$destination" && pwd)"
scratch="$(mktemp -d "${TMPDIR:-/tmp}/topdeck-build.XXXXXX")"
trap 'rm -rf "$scratch"' EXIT
mkdir -p "$scratch/Topdeck.app/Contents/"{MacOS,Resources}
xcrun swiftc -module-cache-path "$scratch/modules" "$source_directory/DrawIcon.swift" -o "$scratch/draw-icon"
"$scratch/draw-icon" "$scratch/Topdeck.app/Contents/Resources/Topdeck.icns"
xcrun swiftc -O -module-cache-path "$scratch/modules" -target "$(uname -m)-apple-macosx14.0" \
    "$source_directory"/Sources/Topdeck/*.swift -o "$scratch/Topdeck.app/Contents/MacOS/Topdeck"
cp "$source_directory/Info.plist" "$scratch/Topdeck.app/Contents/Info.plist"
codesign --force --sign - --timestamp=none "$scratch/Topdeck.app"
codesign --verify --strict "$scratch/Topdeck.app"
ditto "$scratch/Topdeck.app" "$destination/Topdeck.app"
echo "$destination/Topdeck.app"
