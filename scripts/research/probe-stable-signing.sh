#!/usr/bin/env bash
# Disposable CI-only code identity experiment. No TCC database or trust changes,
# no launch, no production key/certificate, no installer or release signing.
set -euo pipefail
umask 077
[[ "$(uname -s)" == Darwin && "${GITHUB_ACTIONS:-}" == true ]] || {
  echo "Run only in disposable macOS GitHub Actions"; exit 2;
}
work="$(mktemp -d "${RUNNER_TEMP:-/tmp}/wheelsee-signing-probe.XXXXXXXX")"
kc="$work/probe.keychain-db"
pass="$(openssl rand -hex 24)"
trusted=0
cleanup() {
  if [[ "$trusted" == 1 ]]; then
    for n in correct wrong; do
      security remove-trusted-cert "$work/$n.crt" >/dev/null 2>&1 || true
    done
  fi
  security delete-keychain "$kc" >/dev/null 2>&1 || true
  rm -rf "$work"
}
trap cleanup EXIT
echo "PROBE_CONTEXT macOS=$(sw_vers -productVersion) build=$(sw_vers -buildVersion) arch=$(uname -m)"
id=org.allaloud.wheelsee.identity-probe
make_bundle() {
  local name="$1" version="$2" code="$3"
  local app="$work/$name.app"
  mkdir -p "$app/Contents/MacOS"
  printf 'int main(void) { return %s; }\n' "$code" > "$work/main-$name.c"
  xcrun clang -Wall -Wextra -Werror "$work/main-$name.c" -o "$app/Contents/MacOS/IdentityProbe"
  cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>$id</string>
<key>CFBundleName</key><string>IdentityProbe</string>
<key>CFBundleExecutable</key><string>IdentityProbe</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>$version</string>
<key>CFBundleShortVersionString</key><string>1.$version</string>
</dict></plist>
PLIST
}
get_dr() { codesign -d -r - "$1" 2>&1 | sed -n 's/^[[:space:]]*designated[[:space:]]*=>[[:space:]]*//p'; }
get_cdhash() { codesign -dv --verbose=4 "$1" 2>&1 | sed -n 's/^CDHash=//p'; }
show_sig() {
  local label="$1" app="$2"
  echo "SIGNATURE $label"
  codesign -dv --verbose=4 "$app" 2>&1 | grep -E '^(Identifier=|Signature=|Authority=|TeamIdentifier=|CDHash=)'
  echo "DR $(get_dr "$app")"
}
cat > "$work/check.c" <<'C'
#include <CoreFoundation/CoreFoundation.h>
#include <Security/Security.h>
#include <stdio.h>
#include <string.h>
int main(int argc, char **argv) {
    if (argc != 3) return 2;
    CFURLRef url = CFURLCreateFromFileSystemRepresentation(NULL,
        (const UInt8 *)argv[1], (CFIndex)strlen(argv[1]), true);
    CFStringRef reqString = CFStringCreateWithCString(NULL, argv[2], kCFStringEncodingUTF8);
    SecStaticCodeRef code = NULL;
    SecRequirementRef requirement = NULL;
    OSStatus st = url && reqString ? SecStaticCodeCreateWithPath(url, kSecCSDefaultFlags, &code) : errSecParam;
    if (st == errSecSuccess) st = SecRequirementCreateWithString(reqString, kSecCSDefaultFlags, &requirement);
    if (st == errSecSuccess) st = SecStaticCodeCheckValidity(code, kSecCSStrictValidate, requirement);
    printf("SecStaticCodeCheckValidity=%d\n", (int)st);
    if (requirement) CFRelease(requirement);
    if (code) CFRelease(code);
    if (reqString) CFRelease(reqString);
    if (url) CFRelease(url);
    return st == errSecSuccess ? 0 : 1;
}
C
xcrun clang -Wall -Wextra -Werror -framework CoreFoundation -framework Security "$work/check.c" -o "$work/check"
check_req() {
  local label="$1" app="$2" req="$3" cli=fail api=fail
  if codesign --verify --strict -vv "-R=$req" "$app"; then cli=pass; fi
  if "$work/check" "$app" "$req"; then api=pass; fi
  echo "REQUIREMENT $label cli=$cli api=$api"
  [[ "$cli" == pass && "$api" == pass ]]
}
assess_gatekeeper() {
  local label="$1" app="$2" rc=0
  spctl --assess --type execute -vv "$app" || rc=$?
  echo "GATEKEEPER $label exit=$rc"
  if command -v syspolicy_check >/dev/null; then
    rc=0
    syspolicy_check distribution "$app" || rc=$?
    echo "DISTRIBUTION_ASSESSMENT $label exit=$rc"
  fi
}
make_bundle adhoc1 1 0
make_bundle adhoc2 2 1
make_bundle signed1 1 0
make_bundle signed2 2 1
make_bundle wrongcert 3 2
for name in adhoc1 adhoc2; do
  codesign --force --sign - --timestamp=none "$work/$name.app"
  codesign --verify --strict -vv "$work/$name.app"
  show_sig "$name" "$work/$name.app"
done
ad1="$(get_dr "$work/adhoc1.app")"; ad2="$(get_dr "$work/adhoc2.app")"
# Some macOS versions emit "designated => cdhash ..." only for explicit
# requirements; use the actual observed CDHash as the equivalent ad-hoc
# binding when no textual designated requirement can be extracted.
if [[ -z "$ad1" ]]; then ad1=$(printf 'cdhash H"%s"' "$(get_cdhash "$work/adhoc1.app")"); fi
if [[ -z "$ad2" ]]; then ad2=$(printf 'cdhash H"%s"' "$(get_cdhash "$work/adhoc2.app")"); fi
echo "ADHOC_MATCH_REQUIREMENT $ad1"
[[ "$(get_cdhash "$work/adhoc1.app")" != "$(get_cdhash "$work/adhoc2.app")" ]]
check_req adhoc_self "$work/adhoc1.app" "$ad1"
if check_req adhoc_cross_1_to_2 "$work/adhoc2.app" "$ad1"; then
  echo "UNEXPECTED: distinct ad-hoc builds mutually compatible"; exit 1
fi
if check_req adhoc_cross_2_to_1 "$work/adhoc1.app" "$ad2"; then
  echo "UNEXPECTED: distinct ad-hoc builds mutually compatible"; exit 1
fi
assess_gatekeeper adhoc "$work/adhoc1.app"
# Use a dedicated keychain; no global trust or search-list/default changes.
security create-keychain -p "$pass" "$kc"
security unlock-keychain -p "$pass" "$kc"
cat > "$work/cert.cnf" <<CONF
[req]
distinguished_name = dn
prompt = no
x509_extensions = codesign
[dn]
CN = WheelSee Disposable Signing Probe
[codesign]
basicConstraints = critical,CA:FALSE
keyUsage = critical,digitalSignature
extendedKeyUsage = codeSigning
subjectKeyIdentifier = hash
CONF
for n in correct wrong; do
  openssl req -x509 -newkey rsa:2048 -nodes -days 2 -sha256 \
    -config "$work/cert.cnf" -keyout "$work/$n.key" -out "$work/$n.crt" >/dev/null 2>&1
  openssl pkcs12 -export -inkey "$work/$n.key" -in "$work/$n.crt" -out "$work/$n.p12" \
    -keypbe PBE-SHA1-3DES -certpbe PBE-SHA1-3DES -macalg sha1 -passout "pass:$pass"
  security import "$work/$n.p12" -k "$kc" -P "$pass" -T /usr/bin/codesign
done
# Confine key access to Apple signing tools in this disposable keychain.
security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$pass" "$kc" >/dev/null
security find-identity -p codesigning "$kc"
fingerprint() { openssl x509 -in "$1" -noout -fingerprint -sha1 | cut -d= -f2 | tr -d ':'; }
finger="$(fingerprint "$work/correct.crt")"
wrong="$(fingerprint "$work/wrong.crt")"
[[ "$finger" != "$wrong" ]]
echo "PUBLIC_CERT_FINGERPRINT $finger (discarded after test)"
# Explicit separate narrowly scoped signing-runner trust experiment. The
# certificate is unique, exists only in the ephemeral keychain, and is trusted
# exclusively for code signing. No administrator or system trust settings.
if [[ "${WHEELSEE_PROBE_CODESIGN_TRUST:-}" == 1 ]]; then
  trusted=1
  for n in correct wrong; do
    if ! perl -e 'alarm 15; exec @ARGV' security add-trusted-cert -r trustRoot -p codeSign -k "$kc" "$work/$n.crt"; then
      echo "PROBE_RESULT signing_policy_trust_unavailable; no owner trust or TCC changes"
      exit 0
    fi
  done
  security find-identity -p codesigning "$kc"
fi
sign_ok=1
for name in signed1 signed2 wrongcert; do
  cert="$finger"; [[ "$name" == wrongcert ]] && cert="$wrong"
  if codesign --force --sign "$cert" --keychain "$kc" --timestamp=none "$work/$name.app"; then
    echo "SIGN_RESULT $name pass"
    show_sig "$name" "$work/$name.app"
  else
    echo "SIGN_RESULT $name fail (no trust additions attempted)"
    sign_ok=0
  fi
done
if [[ "$sign_ok" != 1 ]]; then
  echo "PROBE_RESULT self_signed_unavailable_without_trust_change; physical_TCC_not_tested"
  exit 0
fi
dr1="$(get_dr "$work/signed1.app")"; dr2="$(get_dr "$work/signed2.app")"
[[ -n "$dr1" && -n "$dr2" ]]
[[ "$(get_cdhash "$work/signed1.app")" != "$(get_cdhash "$work/signed2.app")" ]]
if check_req self_cross_1_to_2 "$work/signed2.app" "$dr1" && \
   check_req self_cross_2_to_1 "$work/signed1.app" "$dr2"; then
  echo "SAME_CERT_CROSS_REQUIREMENT pass"
else
  echo "SAME_CERT_CROSS_REQUIREMENT fail"
fi
# Identical Common Name, different private key and certificate; must fail.
if check_req wrong_same_name_cert "$work/wrongcert.app" "$dr1"; then
    echo "UNSAFE: default requirement accepted different certificate"; exit 1
fi
if check_req adhoc_impostor "$work/adhoc2.app" "$dr1"; then
    echo "UNSAFE: default requirement accepted ad-hoc impersonator"; exit 1
fi
if [[ "$trusted" == 1 ]]; then
  # Remove signing trust before distribution assessment and verify the
  # application's cryptographic identity without the publisher's trust setting.
  for n in correct wrong; do security remove-trusted-cert "$work/$n.crt"; done
  trusted=0
  echo "PUBLISHER_CODESIGN_TRUST_REMOVED"
  if check_req untrusted_recipient_same_cert "$work/signed2.app" "$dr1"; then
    echo "RECIPIENT_CROSS_REQUIREMENT pass"
  else
    echo "RECIPIENT_CROSS_REQUIREMENT fail"
  fi
fi
assess_gatekeeper self_signed "$work/signed2.app"
echo "PROBE_RESULT completed; physical_TCC_not_tested; no_retained_trust"
