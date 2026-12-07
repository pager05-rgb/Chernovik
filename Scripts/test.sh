#!/bin/bash
set -euo pipefail
project="$(cd "$(dirname "$0")/.." && pwd -P)"
directory="$(mktemp -d /private/tmp/chernovik-tests.XXXXXX)"
trap 'rm -rf -- "$directory"' EXIT
swiftc="$(xcrun --find swiftc)"
sdk="$(xcrun --sdk macosx --show-sdk-path)"
arch="${TEST_ARCH:-$(uname -m)}"
args=(-sdk "$sdk" -target "$arch-apple-macos14.0" -module-cache-path "$directory/modules")
store=("$project/Sources/Localization.swift" "$project/Sources/SQLite.swift" "$project/Sources/Archive.swift")
interface=("$project/Sources/Editor.swift" "$project/Sources/HistoryView.swift"
    "$project/Sources/EditSheet.swift" "$project/Sources/MainWindow.swift")
"$swiftc" "${args[@]}" "${store[@]}" "$project/Tests/StorageChecks.swift" -lsqlite3 -o "$directory/storage"
"$directory/storage" "$directory/storage-fixture"
app="$directory/ChernovikTests.app"
mkdir -p "$app/Contents"/{MacOS,Resources}
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "https://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>org.chernovik.mac.interface-tests</string>
  <key>CFBundleExecutable</key><string>ChernovikTests</string>
  <key>CFBundleName</key><string>Chernovik Tests</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleDevelopmentRegion</key><string>en</string>
  <key>LSUIElement</key><true/>
</dict></plist>
PLIST
for language in en ru; do
    mkdir "$app/Contents/Resources/$language.lproj"
    /bin/cp "$project/Resources/$language.lproj/Localizable.strings" "$app/Contents/Resources/$language.lproj/"
done
"$swiftc" "${args[@]}" "${store[@]}" "${interface[@]}" "$project/Tests/InterfaceChecks.swift" \
    -lsqlite3 -o "$app/Contents/MacOS/ChernovikTests"
/usr/bin/codesign --force --sign - --timestamp=none "$app"
for pass in first reopen russian; do
    out="$directory/$pass.stdout"
    err="$directory/$pass.stderr"
    preferred='(en)'
    if [[ "$pass" == russian ]]; then preferred='(ru)'; fi
    touch "$out" "$err"
    /usr/bin/open -g -n -W -a "$app" --stdout "$out" --stderr "$err" \
        --args "$directory/ui-fixture" "$pass" -AppleLanguages "$preferred"
    cat "$out" "$err"
    /usr/bin/grep -q '^OK:' "$out"
done
