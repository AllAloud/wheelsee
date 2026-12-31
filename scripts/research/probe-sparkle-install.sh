#!/bin/bash
# On disposable GitHub macOS only: authenticated installation of a harmless
# generated dummy app, never WheelSee, never /Applications, no TCC/trust changes.
set -euo pipefail
umask 077
[[ "${GITHUB_ACTIONS:-}" == true && "$(uname -s)" == Darwin ]]
root="$(cd "$(dirname "$0")/../.." && pwd)"
work="$(mktemp -d "$RUNNER_TEMP/wheelsee-install-probe.XXXXXXXX")"
server=""
probe_pid=""
id="org.allaloud.wheelsee.install-probe.${GITHUB_RUN_ID}.${GITHUB_RUN_ATTEMPT}.$(uname -m)"
cleanup() {
  if [[ -n "$probe_pid" ]]; then kill "$probe_pid" 2>/dev/null || true; fi
  if [[ -n "$server" ]]; then kill "$server" 2>/dev/null || true; fi
  defaults delete "$id" >/dev/null 2>&1 || true
  rm -rf "$work"
}
trap cleanup EXIT
curl --fail --location --silent --show-error --retry 2 \
  https://github.com/sparkle-project/Sparkle/releases/download/2.11.2/Sparkle-for-Swift-Package-Manager.zip \
  -o "$work/sparkle.zip"
echo "0510ce38ba0f7404ea1898c90eb6126990f995fca74e6d0e6145651e5896fa68  $work/sparkle.zip" | shasum -a 256 -c -
ditto -x -k "$work/sparkle.zip" "$work/upstream"
framework="$(find "$work/upstream" -path '*/macos-arm64_x86_64/Sparkle.framework' -type d -print)"
signer="$(find "$work/upstream" -path '*/bin/sign_update' -type f -print)"
[[ -d "$framework" && -x "$signer" ]]
cat > "$work/key.swift" <<'SWIFT'
import Foundation
import CryptoKit
let key = Curve25519.Signing.PrivateKey()
try key.rawRepresentation.base64EncodedString().write(toFile: CommandLine.arguments[1], atomically: true, encoding: .utf8)
print(key.publicKey.rawRepresentation.base64EncodedString())
SWIFT
public="$(swift "$work/key.swift" "$work/seed")"
chmod 600 "$work/seed"
mkdir "$work/http" "$work/staged"
name="DisposableWheelSeeUpdateProbe.app"
app="$work/$name"
make_bundle() {
  local bundle="$1" version="$2"
  mkdir -p "$bundle/Contents/MacOS" "$bundle/Contents/Frameworks"
  ditto "$framework" "$bundle/Contents/Frameworks/Sparkle.framework"
  xcrun clang -fobjc-arc -Wall -Wextra -Werror -DPROBE_BUILD="$version" \
    -F "$(dirname "$framework")" -framework AppKit -framework Sparkle \
    -Wl,-rpath,@executable_path/../Frameworks \
    "$root/scripts/research/sparkle-install-probe.m" -o "$bundle/Contents/MacOS/Probe"
  cat > "$bundle/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>$id</string>
<key>CFBundleExecutable</key><string>Probe</string>
<key>CFBundleName</key><string>DisposableWheelSeeUpdateProbe</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>$version</string>
<key>CFBundleShortVersionString</key><string>0.0.$version</string>
<key>SUFeedURL</key><string>http://localhost:18764/appcast.xml</string>
<key>SUPublicEDKey</key><string>$public</string>
<key>SURequireSignedFeed</key><true/>
<key>SURequireFeedBundleIdentifier</key><true/>
<key>SUVerifyUpdateBeforeExtraction</key><true/>
<key>SUEnableAutomaticChecks</key><false/>
<key>SUAutomaticallyUpdate</key><false/>
<key>LSUIElement</key><true/>
<key>NSAppTransportSecurity</key><dict><key>NSAllowsLocalNetworking</key><true/></dict>
</dict></plist>
PLIST
  local f="$bundle/Contents/Frameworks/Sparkle.framework"
  for helper in "$f/Versions/B/XPCServices/"*.xpc "$f/Versions/B/Updater.app" "$f/Versions/B/Autoupdate"; do
    codesign --force --sign - --timestamp=none "$helper"
  done
  codesign --force --sign - --timestamp=none "$f"
  codesign --force --sign - --timestamp=none "$bundle"
  codesign --verify --deep --strict "$bundle"
}
make_bundle "$app" 5
make_bundle "$work/staged/$name" 6
ditto -c -k --keepParent "$work/staged/$name" "$work/Fixture.zip"
signature="$("$signer" -f "$work/seed" -p "$work/Fixture.zip")"
"$signer" -f "$work/seed" --verify "$work/Fixture.zip" "$signature"
length="$(stat -f %z "$work/Fixture.zip")"
cat > "$work/http/appcast.xml" <<XML
<?xml version="1.0" encoding="UTF-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle"><channel>
<title>Disposable signed install probe</title><sparkle:bundleIdentifier>$id</sparkle:bundleIdentifier>
<item><title>Fixture 6</title><sparkle:version>6</sparkle:version>
<sparkle:shortVersionString>0.0.6</sparkle:shortVersionString>
<enclosure url="http://localhost:18764/Fixture.zip" sparkle:edSignature="$signature" length="$length" type="application/octet-stream"/>
</item></channel></rss>
XML
"$signer" -f "$work/seed" "$work/http/appcast.xml"
"$signer" -f "$work/seed" --verify "$work/http/appcast.xml"
python3 -m http.server 18764 --bind 127.0.0.1 --directory "$work/http" >"$work/server.log" 2>&1 &
server=$!
for i in {1..20}; do curl -fsS http://localhost:18764/ >/dev/null && break; sleep .2; done
hash5="$(shasum -a 256 "$app/Contents/MacOS/Probe" | cut -d' ' -f1)"
hash6="$(shasum -a 256 "$work/staged/$name/Contents/MacOS/Probe" | cut -d' ' -f1)"
[[ "$hash5" != "$hash6" ]]
# A signed, valid choice dismissed at the real update prompt must neither fetch
# nor replace the application. Complete that cycle before the remaining tests.
cp "$work/Fixture.zip" "$work/http/Fixture.zip"
touch "$work/dismiss-request"
"$app/Contents/MacOS/Probe" >"$work/dismiss.log" 2>&1 &
probe_pid=$!
for i in {1..120}; do [[ -e "$work/dismiss-finished" || -e "$work/update-failed" ]] && break; sleep .5; done
[[ -f "$work/dismiss-selected" && -f "$work/dismiss-finished" && ! -e "$work/update-failed" ]]
[[ ! -e "$work/ready" && ! -e "$work/new-relaunched" && ! -e "$work/extraction-started" ]]
[[ "$(shasum -a 256 "$app/Contents/MacOS/Probe" | cut -d' ' -f1)" == "$hash5" ]]
if grep -q 'GET /Fixture.zip' "$work/server.log"; then echo "Unexpected download after dismissal"; exit 1; fi
wait "$probe_pid"
probe_pid=""
rm -f "$work/dismiss-request" "$work/dismiss-selected" "$work/dismiss-finished" "$work/selected" "$work/old-disarmed-before-termination"
echo "REAL_INSTALL user_dismissal_no_download_or_replacement"
# Modify a byte without changing the byte count: feed remains valid, archive does not.
cp "$work/Fixture.zip" "$work/http/Fixture.zip"
python3 - "$work/http/Fixture.zip" <<'PY'
import sys
with open(sys.argv[1], "r+b") as f:
    f.seek(100)
    value = f.read(1)
    f.seek(100)
    f.write(bytes([value[0] ^ 1]))
PY
"$app/Contents/MacOS/Probe" >"$work/negative.log" 2>&1 &
probe_pid=$!
for i in {1..120}; do [[ -e "$work/update-failed" || -e "$work/new-relaunched" ]] && break; sleep .5; done
if [[ -e "$work/update-failed" ]]; then cat "$work/update-failed"; fi
[[ -f "$work/selected" && -f "$work/update-failed" && ! -e "$work/new-relaunched" ]]
[[ ! -e "$work/ready" && "$(shasum -a 256 "$app/Contents/MacOS/Probe" | cut -d' ' -f1)" == "$hash5" ]]
grep -q 'GET /Fixture.zip' "$work/server.log"
echo "REAL_INSTALL tampered_archive_rejected old_executable_unchanged"
# Only disposable dummy preference and cache state; a separate application
# launch initiates a manually requested fresh check of the valid same item.
wait "$probe_pid" || true
probe_pid=""
rm -f "$work/update-failed" "$work/selected" "$work/extraction-started" "$work/old-disarmed-before-termination"
cp "$work/Fixture.zip" "$work/http/Fixture.zip"
"$app/Contents/MacOS/Probe" >"$work/positive.log" 2>&1 &
probe_pid=$!
for i in {1..180}; do [[ -e "$work/new-relaunched" || -e "$work/update-failed" ]] && break; sleep .5; done
if [[ -e "$work/update-failed" ]]; then cat "$work/update-failed"; fi
if [[ ! -e "$work/new-relaunched" ]]; then cat "$work/positive.log"; exit 1; fi
[[ -f "$work/old-disarmed-before-termination" ]]
[[ "$(cat "$work/new-relaunched")" == 6 ]]
[[ "$(/usr/libexec/PlistBuddy -c 'Print CFBundleVersion' "$app/Contents/Info.plist")" == 6 ]]
[[ "$(shasum -a 256 "$app/Contents/MacOS/Probe" | cut -d' ' -f1)" == "$hash6" ]]
codesign --verify --deep --strict "$app"
echo "REAL_INSTALL valid_archive_installed_and_relaunched exact_binary_match old_termination_callback_observed"
