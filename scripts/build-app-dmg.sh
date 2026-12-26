#!/usr/bin/env bash
set -euo pipefail

# Build a drag-install image and verify the exact app inside the mounted result.
if [[ $# -ne 2 || ! -d "$1/Contents" || "$2" != *.dmg ]]; then
    echo "Usage: $0 WheelSee.app output.dmg" >&2
    exit 1
fi
app="$(cd "$(dirname "$1")" && pwd)/$(basename "$1")"
output="$(cd "$(dirname "$2")" && pwd)/$(basename "$2")"
tmp="$(mktemp -d)"
stage="$tmp/stage"
mount="$tmp/mount"
mounted=0
cleanup() {
    if [[ "$mounted" == 1 ]]; then
        if ! hdiutil detach "$mount"; then
            echo "ERROR: could not detach verification image; leaving $tmp intact" >&2
            return 1
        fi
    fi
    rm -rf "$tmp"
}
trap cleanup EXIT
mkdir "$stage" "$mount"
ditto "$app" "$stage/WheelSee.app"
ln -s /Applications "$stage/Applications"
hdiutil create -volname WheelSee -fs HFS+ -format UDZO -srcfolder "$stage" "$tmp/WheelSee.dmg"
hdiutil verify "$tmp/WheelSee.dmg"
hdiutil attach -readonly -nobrowse -mountpoint "$mount" "$tmp/WheelSee.dmg"
mounted=1
test -L "$mount/Applications"
test "$(readlink "$mount/Applications")" = /Applications
test -d "$mount/WheelSee.app"
codesign --verify --deep --strict --verbose=2 "$mount/WheelSee.app"
diff -r "$app" "$mount/WheelSee.app"
hdiutil detach "$mount"
mounted=0
mv -f "$tmp/WheelSee.dmg" "$output"
echo "Verified read-only WheelSee disk image and Applications shortcut: $output"
