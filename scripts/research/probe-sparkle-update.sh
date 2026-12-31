#!/bin/bash
# Disposable hosted macOS only. Local signed appcast / data fixture. No install.
set -euo pipefail
umask 077
[[ "${GITHUB_ACTIONS:-}" == true && "$(uname -s)" == Darwin ]]
root="$(cd "$(dirname "$0")/../.." && pwd)"
cd "$root"
work="$(mktemp -d "$RUNNER_TEMP/wheelsee-update-probe.XXXXXXXX")"
server=""
cleanup() {
  if [[ -n "$server" ]]; then kill "$server" 2>/dev/null || true; fi
  rm -rf "$work"
}
trap cleanup EXIT
framework="$root/build/WheelSee.app/Contents/Frameworks/Sparkle.framework"
signer="$(find "$root/.build/artifacts" -path '*/bin/sign_update' -type f -print)"
[[ -x "$signer" && -d "$framework" ]]
# Throwaway EdDSA seed generated without Keychain; never print or export it.
cat > "$work/key.swift" <<'SWIFT'
import Foundation
import CryptoKit
let key = Curve25519.Signing.PrivateKey()
try key.rawRepresentation.base64EncodedString().write(toFile: CommandLine.arguments[1], atomically: true, encoding: .utf8)
print(key.publicKey.rawRepresentation.base64EncodedString())
SWIFT
public="$(swift "$work/key.swift" "$work/seed")"
chmod 600 "$work/seed"
mkdir "$work/http"
printf 'local deterministic archive content\n' > "$work/http/Archive-arm64.zip"
signature="$("$signer" -f "$work/seed" -p "$work/http/Archive-arm64.zip")"
"$signer" -f "$work/seed" --verify "$work/http/Archive-arm64.zip" "$signature"
cp "$work/http/Archive-arm64.zip" "$work/tampered.zip"; printf 'modified\n' >> "$work/tampered.zip"
if "$signer" -f "$work/seed" --verify "$work/tampered.zip" "$signature"; then
  echo "UNSAFE tampered archive accepted"; exit 1
fi
echo "ARCHIVE_SIGNATURE positive_and_tamper_negative"
# Separate harmless application. HTTP loopback is test-only, no trust change.
app="$work/Probe.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Frameworks"
ditto "$framework" "$app/Contents/Frameworks/Sparkle.framework"
xcrun clang -fobjc-arc -Wall -Wextra -Werror -F "$(dirname "$framework")" \
  -framework AppKit -framework Sparkle -Wl,-rpath,@executable_path/../Frameworks \
  "$root/scripts/research/sparkle-check-probe.m" -o "$app/Contents/MacOS/Probe"
cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>org.allaloud.wheelsee.disposable-updater-probe</string>
<key>CFBundleExecutable</key><string>Probe</string>
<key>CFBundleName</key><string>Probe</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>5</string>
<key>CFBundleShortVersionString</key><string>0.1.0</string>
<key>SUFeedURL</key><string>http://localhost:18763/appcast.xml</string>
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
codesign --force --sign - "$app"
length="$(stat -f %z "$work/http/Archive-arm64.zip")"
feed() {
  cat > "$work/http/appcast.xml" <<XML
<?xml version="1.0" encoding="UTF-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle"><channel>
<title>Disposable signed update fixture</title>
<sparkle:bundleIdentifier>${2:-org.allaloud.wheelsee.disposable-updater-probe}</sparkle:bundleIdentifier>
<item><title>$1</title><sparkle:version>$1</sparkle:version>
<sparkle:shortVersionString>0.2.0</sparkle:shortVersionString>
<enclosure url="http://localhost:18763/Archive-arm64.zip" sparkle:edSignature="$signature" length="$length" type="application/octet-stream"/>
</item></channel></rss>
XML
  "$signer" -f "$work/seed" "$work/http/appcast.xml"
  "$signer" -f "$work/seed" --verify "$work/http/appcast.xml"
}
python3 -m http.server 18763 --bind 127.0.0.1 --directory "$work/http" >"$work/server.log" 2>&1 &
server=$!
for try in {1..20}; do curl -fsS http://localhost:18763/ >/dev/null && break; sleep 0.2; done
feed 6
"$app/Contents/MacOS/Probe" found
echo "UPDATE_ENTRYPOINT signed_newer_metadata PASS"
# Mutate actual signed content without updating signature.
sed -i '' 's/Disposable signed update fixture/Tampered signed update fixture/' "$work/http/appcast.xml"
if "$signer" -f "$work/seed" --verify "$work/http/appcast.xml"; then
  echo "UNSAFE tampered feed accepted"; exit 1
fi
"$app/Contents/MacOS/Probe" notfound
echo "UPDATE_ENTRYPOINT tampered_feed_rejected PASS"
feed 4
"$app/Contents/MacOS/Probe" notfound
echo "UPDATE_ENTRYPOINT downgrade_rejected PASS"
# A genuinely signed feed for a different bundle must not be admitted.
feed 6 org.allaloud.wheelsee.disposable-other-product
"$app/Contents/MacOS/Probe" notfound
echo "UPDATE_ENTRYPOINT wrong_bundle_rejected PASS"
# The archive was never fetched/installed. No real update/relaunch claim.
if grep -q 'GET /Archive-' "$work/server.log"; then echo "Unexpected archive fetch"; exit 1; fi
