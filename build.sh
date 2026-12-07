#!/bin/bash
set -euo pipefail
source_root="$(cd "$(dirname "$0")" && pwd)"
destination="${1:-$source_root/Build}"
target_app="$destination/协作台.app"
mkdir -p "$target_app/Contents/MacOS" "$target_app/Contents/Resources"
if [[ -z "${DEVELOPER_DIR:-}" && -d /Applications/Xcode.app/Contents/Developer ]]; then
    export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
fi
arch_name="$(uname -m)"
xcrun swiftc -swift-version 5 -parse-as-library -O -target "$arch_name-apple-macosx13.0" \
    "$source_root"/Sources/*.swift \
    -o "$target_app/Contents/MacOS/RelayDesk"
cp "$source_root/Info.plist" "$target_app/Contents/Info.plist"
cp "$source_root/Resources/RelayCA.icns" "$source_root/Resources/RelayMark.png" "$source_root/Resources/relay.py" \
    "$source_root/Resources/workspace.py" "$target_app/Contents/Resources/"
/usr/bin/codesign --force --sign - --timestamp=none "$target_app"
/usr/bin/codesign --verify --strict "$target_app"
echo "$target_app"
