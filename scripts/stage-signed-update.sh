#!/usr/bin/env bash
# Local/protected release environment only. No publication or credentials creation.
set -euo pipefail
umask 077
[[ "$(uname -s)" == Darwin ]]
[[ "$#" == 4 ]] || { echo "Usage: stage-signed-update.sh DMG SIGN_UPDATE HTTPS_ARCHIVE_URL NEW_OUTPUT_DIR"; exit 2; }
archive="$1"; signer="$2"; url="$3"; out="$4"
[[ -f "$archive" && -x "$signer" && ! -e "$out" ]]
keyfile="${WHEELSEE_UPDATE_PRIVATE_KEY_FILE:?Specify the protected EdDSA seed file}"
[[ -f "$keyfile" && ! -L "$keyfile" && "$(stat -f %Lp "$keyfile")" == 600 ]]
previous="${WHEELSEE_PREVIOUS_PUBLISHED_BUILD:?Supply the verified previously published numeric build (0 for first)}"
expected_cert="${WHEELSEE_PUBLISHER_CERT_SHA1:?Supply the reviewed publisher signing leaf fingerprint}"
[[ "$expected_cert" =~ ^[A-Fa-f0-9]{40}$ ]]
work="$(mktemp -d "${TMPDIR:-/tmp}/wheelsee-signed-stage.XXXXXXXX")"
mounted=0
cleanup() {
    if [[ "$mounted" == 1 ]]; then hdiutil detach "$work/mount" >/dev/null 2>&1 || true; fi
    rm -rf "$work"
}
trap cleanup EXIT
mkdir "$work/mount"
hdiutil attach -readonly -nobrowse -mountpoint "$work/mount" "$archive" >/dev/null
mounted=1
app="$work/mount/WheelSee.app"
[[ -d "$app" ]]
codesign --verify --deep --strict "$app"
codesign -d --extract-certificates "$work/cert" "$app"
finger="$(openssl x509 -inform DER -in "$work/cert0" -noout -fingerprint -sha1 | cut -d= -f2 | tr -d ':')"
[[ "$(printf '%s' "$finger" | tr '[:lower:]' '[:upper:]')" == "$(printf '%s' "$expected_cert" | tr '[:lower:]' '[:upper:]')" ]]
arch="$(lipo -archs "$app/Contents/MacOS/WheelSee")"
[[ "$arch" == arm64 || "$arch" == x86_64 ]]
# Derive the public key in memory, no key output, no Keychain.
cat > "$work/public.swift" <<'SWIFT'
import CryptoKit
import Foundation
let value = try String(contentsOfFile: CommandLine.arguments[1], encoding: .utf8)
guard let seed = Data(base64Encoded: value.trimmingCharacters(in: .whitespacesAndNewlines)), seed.count == 32 else { exit(2) }
let privateKey = try Curve25519.Signing.PrivateKey(rawRepresentation: seed)
print(privateKey.publicKey.rawRepresentation.base64EncodedString())
SWIFT
public="$(swift "$work/public.swift" "$keyfile")"
signature="$("$signer" -f "$keyfile" -p "$archive")"
"$signer" -f "$keyfile" --verify "$archive" "$signature"
length="$(stat -f %z "$archive")"
python3 - "$app/Contents/Info.plist" "$arch" "$previous" "$public" "$url" "$archive" "$signature" "$length" "$work/appcast-$arch.xml" <<'PY'
import pathlib, plistlib, re, sys
from urllib.parse import urlparse
import xml.etree.ElementTree as ET
info_path, arch, prior, public, url, archive, sig, length, output = sys.argv[1:]
with open(info_path, "rb") as f: info = plistlib.load(f)
build = info["CFBundleVersion"]
version = info["CFBundleShortVersionString"]
assert re.fullmatch(r"[1-9][0-9]*", build) and re.fullmatch(r"0|[1-9][0-9]*", prior) and int(build) > int(prior)
assert re.fullmatch(r"(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)", version)
assert info["CFBundleIdentifier"] == "org.allaloud.wheelsee"
assert info["SUPublicEDKey"] == public
assert all(info.get(name) is True for name in ("SURequireSignedFeed", "SURequireFeedBundleIdentifier", "SUVerifyUpdateBeforeExtraction"))
parsed = urlparse(url)
feed = urlparse(info["SUFeedURL"])
assert feed.scheme == "https" and feed.path.endswith(f"/appcast-{arch}.xml")
assert parsed.scheme == "https" and parsed.hostname and not parsed.username and not parsed.password and not parsed.query and not parsed.fragment
assert pathlib.Path(archive).name == f"WheelSee-{version}-{arch}.dmg" == parsed.path.rsplit("/", 1)[-1]
ns = "http://www.andymatuschak.org/xml-namespaces/sparkle"
ET.register_namespace("sparkle", ns)
rss = ET.Element("rss", version="2.0")
channel = ET.SubElement(rss, "channel")
ET.SubElement(channel, "title").text = "WheelSee"
ET.SubElement(channel, f"{{{ns}}}bundleIdentifier").text = info["CFBundleIdentifier"]
item = ET.SubElement(channel, "item")
ET.SubElement(item, "title").text = f"WheelSee {version}"
ET.SubElement(item, f"{{{ns}}}version").text = build
ET.SubElement(item, f"{{{ns}}}shortVersionString").text = version
ET.SubElement(item, f"{{{ns}}}minimumSystemVersion").text = info["LSMinimumSystemVersion"]
ET.SubElement(item, "enclosure", {"url": url, "length": length, "type": "application/octet-stream", f"{{{ns}}}edSignature": sig})
ET.ElementTree(rss).write(output, encoding="utf-8", xml_declaration=True)
PY
"$signer" -f "$keyfile" "$work/appcast-$arch.xml"
"$signer" -f "$keyfile" --verify "$work/appcast-$arch.xml"
mkdir "$out"
cp "$archive" "$work/appcast-$arch.xml" "$out/"
shasum -a 256 "$out/"*
echo "Staged authenticated archive and feed only; nothing uploaded. Publish archive before signed feed after owner approval."
