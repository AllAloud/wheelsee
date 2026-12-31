#!/bin/bash
# Exact nonpublishing test-only DMG, isolated hosted macOS runner. Never launch or install.
set -euo pipefail
[[ "${GITHUB_ACTIONS:-}" == true && "$(uname -s)" == Darwin && "${WHEELSEE_UPDATER_TEST_ONLY:-}" == 1 ]]
root="$(cd "$(dirname "$0")/../.." && pwd)"
arch="$(uname -m)"
archive="$root/build/WheelSee-${WHEELSEE_VERSION:?}-$arch.dmg"
expected_feed="https://updates.invalid/appcast-$arch.xml"
[[ "${WHEELSEE_UPDATE_FEED_URL:-}" == "$expected_feed" ]]
work="$(mktemp -d "$RUNNER_TEMP/wheelsee-preview-verify.XXXXXXXX")"
mounted=0
cleanup() { if [[ "$mounted" == 1 ]]; then hdiutil detach "$work/mount" >/dev/null 2>&1 || true; fi; rm -rf "$work"; }
trap cleanup EXIT
mkdir "$work/mount"
hdiutil verify "$archive"
hdiutil attach -readonly -nobrowse -mountpoint "$work/mount" "$archive" >/dev/null
mounted=1
app="$work/mount/WheelSee.app"
[[ -d "$app" && -L "$work/mount/Applications" && "$(readlink "$work/mount/Applications")" == /Applications ]]
codesign --verify --deep --strict "$app"
[[ "$(lipo -archs "$app/Contents/MacOS/WheelSee")" == "$arch" ]]
cmp "$app/Contents/MacOS/WheelSee" "$root/build/WheelSee.app/Contents/MacOS/WheelSee"
cmp "$app/Contents/Info.plist" "$root/build/WheelSee.app/Contents/Info.plist"
[[ -s "$app/Contents/Resources/Sparkle-LICENSE.txt" ]]
python3 - "$app/Contents/Info.plist" "$expected_feed" <<'PY'
import os, plistlib, sys
with open(sys.argv[1], 'rb') as f: info = plistlib.load(f)
assert info['CFBundleIdentifier'] == 'org.allaloud.wheelsee'
assert info['CFBundleShortVersionString'] == os.environ['WHEELSEE_VERSION']
assert info['CFBundleVersion'] == os.environ['WHEELSEE_BUILD_NUMBER']
assert info['SUFeedURL'] == sys.argv[2]
assert info['SUPublicEDKey'] == os.environ['WHEELSEE_UPDATE_PUBLIC_KEY']
for key in ['SURequireSignedFeed', 'SUVerifyUpdateBeforeExtraction', 'SURequireFeedBundleIdentifier', 'SUAllowsAutomaticUpdates']:
    assert info.get(key) is True, key
for key in ['SUEnableAutomaticChecks', 'SUAutomaticallyUpdate', 'SUEnableSystemProfiling', 'SUSendProfileInfo']:
    assert info.get(key) is False, key
assert 'NSAppTransportSecurity' not in info  # no loopback/ATS exception in WheelSee
print('PREVIEW_DMG verified identity, version, architecture, opt-in, authenticated feed, no ATS bypass')
PY
shasum -a 256 "$archive" "$app/Contents/MacOS/WheelSee" "$app/Contents/Info.plist"
