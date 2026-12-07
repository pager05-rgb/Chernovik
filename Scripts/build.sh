#!/bin/bash
set -euo pipefail
project="$(cd "$(dirname "$0")/.." && pwd -P)"
output="${1:-$project/build}"
mkdir -p "$output"
output="$(cd "$output" && pwd -P)"
cache="$(mktemp -d "${TMPDIR:-/tmp}/chernovik-build.XXXXXX")"
trap 'rm -rf -- "$cache"' EXIT
app="$output/Chernovik.app"
if [[ -e "$app" || -L "$app" ]]; then
    printf '%s\n' 'Choose a fresh build folder or move the previous build.' >&2
    exit 1
fi

cd "$project"
staged="$cache/Chernovik.app"
mkdir -p "$staged/Contents"/{MacOS,Resources}
swiftc="$(xcrun --find swiftc)"
sdk="$(xcrun --sdk macosx --show-sdk-path)"
swift_args=(-sdk "$sdk" -module-cache-path "$cache/modules" -file-prefix-map "$project=.")
"$swiftc" "${swift_args[@]}" -target "$(uname -m)-apple-macos14.0" Scripts/DrawIcon.swift -o "$cache/draw-icon"
"$cache/draw-icon" "$staged/Contents/Resources/AppIcon.icns"
/bin/cp Resources/Info.plist "$staged/Contents/Info.plist"
/bin/cp LICENSE "$staged/Contents/Resources/LICENSE"
for language in en ru; do
    mkdir "$staged/Contents/Resources/$language.lproj"
    /bin/cp "Resources/$language.lproj/"*.strings "$staged/Contents/Resources/$language.lproj/"
done
for arch in arm64 x86_64; do
    "$swiftc" "${swift_args[@]}" -target "$arch-apple-macos14.0" -O -whole-module-optimization \
        Sources/*.swift -lsqlite3 -o "$cache/Chernovik-$arch"
done
xcrun lipo -create "$cache/Chernovik-arm64" "$cache/Chernovik-x86_64" -output "$staged/Contents/MacOS/Chernovik"
/usr/bin/codesign --force --sign - --timestamp=none "$staged"
/usr/bin/codesign --verify --strict "$staged"
/bin/mv "$staged" "$app"
printf '%s\n' "$app"
