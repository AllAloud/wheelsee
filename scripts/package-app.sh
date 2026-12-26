#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT_DIR"

BUILD_DIR="$ROOT_DIR/build"
APP_BUNDLE="$BUILD_DIR/WheelSee.app"
CONTENTS="$APP_BUNDLE/Contents"
MACOS_DIR="$CONTENTS/MacOS"
RESOURCES_DIR="$CONTENTS/Resources"
SIGN_IDENTITY="${CODESIGN_IDENTITY:--}"
RELEASE_VERSION="${WHEELSEE_VERSION:-$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" "$ROOT_DIR/Resources/Info.plist")}"
BUILD_NUMBER="${WHEELSEE_BUILD_NUMBER:-$(/usr/libexec/PlistBuddy -c "Print CFBundleVersion" "$ROOT_DIR/Resources/Info.plist")}"
ARCH="$(uname -m)"

if [[ ! "$RELEASE_VERSION" =~ ^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$ ]]; then
    echo "ERROR: version must be a stable MAJOR.MINOR.PATCH (no v prefix)." >&2
    exit 1
fi
if [[ ! "$BUILD_NUMBER" =~ ^[1-9][0-9]*$ ]]; then
    echo "ERROR: build number must be a positive integer." >&2
    exit 1
fi
if [[ "$ARCH" != "arm64" && "$ARCH" != "x86_64" ]]; then
    echo "ERROR: unsupported build architecture: $ARCH" >&2
    exit 1
fi


echo "== Building release binaries (warnings as errors) =="
swift build -c release -Xswiftc -warnings-as-errors

BIN_DIR="$(swift build -c release --show-bin-path)"
WHEELSEE_BIN="$BIN_DIR/WheelSee"

if [[ ! -x "$WHEELSEE_BIN" ]]; then
    echo "ERROR: Expected release binary at $WHEELSEE_BIN" >&2
    exit 1
fi

echo "== Assembling reproducible $APP_BUNDLE =="
rm -rf "$APP_BUNDLE"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"

cp "$WHEELSEE_BIN" "$MACOS_DIR/WheelSee"
chmod 755 "$MACOS_DIR/WheelSee"
cp "$ROOT_DIR/Resources/Info.plist" "$CONTENTS/Info.plist"
cp "$ROOT_DIR/LICENSE" "$RESOURCES_DIR/LICENSE"
cp "$ROOT_DIR/THIRD_PARTY_NOTICES.md" "$RESOURCES_DIR/THIRD_PARTY_NOTICES.md"
printf 'APPL????' > "$CONTENTS/PkgInfo"
/usr/libexec/PlistBuddy -c "Set CFBundleShortVersionString $RELEASE_VERSION" "$CONTENTS/Info.plist"
/usr/libexec/PlistBuddy -c "Set CFBundleVersion $BUILD_NUMBER" "$CONTENTS/Info.plist"
"$ROOT_DIR/scripts/build-app-icon.sh" "$RESOURCES_DIR/WheelSee.icns"
for artwork in WheelSeeMenuBarIdle.png WheelSeeMenuBarActive.png WheelSeeMenuBarAttention.png; do
    if [[ ! -s "$ROOT_DIR/assets/$artwork" ]]; then
        echo "ERROR: Missing required icon artwork: $artwork" >&2
        exit 1
    fi
    cp "$ROOT_DIR/assets/$artwork" "$RESOURCES_DIR/$artwork"
done
if [[ "$(lipo -archs "$MACOS_DIR/WheelSee")" != "$ARCH" ]]; then
    echo "ERROR: built executable does not match $ARCH runner" >&2
    exit 1
fi

echo "== Validating Info.plist =="
plutil -lint "$CONTENTS/Info.plist"

echo "== Inspecting dynamic library closure (must contain Apple system frameworks only) =="
otool -L "$MACOS_DIR/WheelSee"
if otool -L "$MACOS_DIR/WheelSee" | tail -n +2 | grep -Ev '^\s*(/System/Library/|/usr/lib/)' ; then
    echo "ERROR: Unexpected non-system dynamic library linked into WheelSee" >&2
    exit 1
fi

echo "== Code signing (identity: $SIGN_IDENTITY) =="
SIGNING_TIER="AD-HOC (NOT APPLE-NOTARIZED)"
if [[ "$SIGN_IDENTITY" == "-" ]]; then
    codesign --force --sign - --entitlements "$ROOT_DIR/Resources/WheelSee.entitlements" "$APP_BUNDLE"
    echo "NOTE: Ad-hoc signed; not Apple-notarized. Downloaded builds may be blocked by Gatekeeper."
else
    codesign --force --options runtime --timestamp --sign "$SIGN_IDENTITY" --entitlements "$ROOT_DIR/Resources/WheelSee.entitlements" "$APP_BUNDLE"
    if [[ "$SIGN_IDENTITY" == *"Developer ID Application"* ]]; then
        SIGNING_TIER="DEVELOPER ID SIGNED (UNNOTARIZED)"
    else
        SIGNING_TIER="DEVELOPMENT SIGNED (LOCAL ONLY — NOT DISTRIBUTABLE)"
    fi
fi

codesign --verify --deep --strict --verbose=2 "$APP_BUNDLE"

DIST_ZIP="$BUILD_DIR/WheelSee-$RELEASE_VERSION-$ARCH.zip"
rm -f "$DIST_ZIP"
ditto -c -k --keepParent "$APP_BUNDLE" "$DIST_ZIP"

if [[ -n "${NOTARY_PROFILE:-}" ]]; then
    if [[ "$SIGN_IDENTITY" != *"Developer ID Application"* ]]; then
        echo "ERROR: NOTARY_PROFILE requires a 'Developer ID Application' CODESIGN_IDENTITY." >&2
        exit 1
    fi
    echo "== Submitting to Apple Notary Service (profile: $NOTARY_PROFILE) =="
    xcrun notarytool submit "$DIST_ZIP" --keychain-profile "$NOTARY_PROFILE" --wait
    echo "== Stapling notarization ticket =="
    xcrun stapler staple "$APP_BUNDLE"
    xcrun stapler validate "$APP_BUNDLE"
    spctl --assess --type execute --verbose=4 "$APP_BUNDLE"
    rm -f "$DIST_ZIP"
    ditto -c -k --keepParent "$APP_BUNDLE" "$DIST_ZIP"
    SIGNING_TIER="DEVELOPER ID SIGNED, NOTARIZED, AND STAPLED (DISTRIBUTABLE)"
fi

# The public download is a read-only drag-to-Applications disk image.
# Keep the local ZIP for existing source-build and optional app notarization workflows.
DIST_DMG="$BUILD_DIR/WheelSee-$RELEASE_VERSION-$ARCH.dmg"
"$ROOT_DIR/scripts/build-app-dmg.sh" "$APP_BUNDLE" "$DIST_DMG"

echo "== Signing & notarization disposition =="
echo "Tier: $SIGNING_TIER"

echo "== SHA-256 checksums =="
shasum -a 256 "$MACOS_DIR/WheelSee" "$CONTENTS/Info.plist" "$DIST_ZIP" "$DIST_DMG"

echo "Packaging complete: $APP_BUNDLE ($DIST_DMG; local archive: $DIST_ZIP)"
