#!/bin/bash
set -euo pipefail
project="$(cd "$(dirname "$0")/.." && pwd -P)"
cache="$(mktemp -d "${TMPDIR:-/tmp}/chernovik-installer.XXXXXX")"
trap 'rm -rf "$cache"' EXIT
sdk="$(xcrun --sdk macosx --show-sdk-path)"
xcrun swiftc -sdk "$sdk" -module-cache-path "$cache/modules" "$project/Scripts/Install.swift" -o "$cache/install"
"$cache/install" "${1:-$project/build/Chernovik.app}" "${2:-$HOME/Applications}"
