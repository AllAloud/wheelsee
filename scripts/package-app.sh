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
UPDATER="${WHEELSEE_ENABLE_UPDATER:-0}"
SIGNING_MODE="${WHEELSEE_SIGNING_MODE:-auto}"
if [[ "$UPDATER" != 0 && "$UPDATER" != 1 ]]; then exit 2; fi
if [[ "$SIGNING_MODE" == auto ]]; then
    if [[ "$SIGN_IDENTITY" == "-" ]]; then SIGNING_MODE=adhoc
    elif [[ "$SIGN_IDENTITY" == *"Developer ID Application"* ]]; then SIGNING_MODE=developer-id
    else SIGNING_MODE=development; fi
fi
case "$SIGNING_MODE" in
    adhoc) [[ "$SIGN_IDENTITY" == "-" ]] ;;
    self-signed) [[ "$SIGN_IDENTITY" =~ ^[A-Fa-f0-9]{40}$ ]] ;;
    developer-id|development) [[ "$SIGN_IDENTITY" != "-" ]] ;;
    *) echo "Invalid signing mode"; exit 2 ;;
esac
if [[ "$UPDATER" == 1 && "$SIGNING_MODE" != self-signed && "$SIGNING_MODE" != developer-id ]]; then
    # Narrow disposable CI-only build. Never turns on a production endpoint.
    [[ "${GITHUB_ACTIONS:-}" == true && "${WHEELSEE_UPDATER_TEST_ONLY:-}" == 1 &&
       "${WHEELSEE_UPDATE_FEED_URL:-}" == "https://updates.invalid/appcast-$ARCH.xml" ]] ||
       { echo "Updater requires explicit stable signing mode"; exit 2; }
fi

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

if [[ "$UPDATER" == 1 ]]; then
    python3 "$ROOT_DIR/scripts/configure-updater-plist.py" "$CONTENTS/Info.plist" "$ARCH"
    FRAMEWORK="$BIN_DIR/Sparkle.framework"
    if [[ ! -d "$FRAMEWORK" ]]; then
        FRAMEWORK="$(find "$ROOT_DIR/.build/artifacts" -path '*/macos-arm64_x86_64/Sparkle.framework' -type d -print)"
    fi
    [[ -f "$FRAMEWORK/Versions/B/Sparkle" ]] || { echo "Missing exact Sparkle framework"; exit 1; }
    mkdir -p "$CONTENTS/Frameworks"
    ditto "$FRAMEWORK" "$CONTENTS/Frameworks/Sparkle.framework"
    cp "$ROOT_DIR/licenses/Sparkle-LICENSE.txt" "$RESOURCES_DIR/Sparkle-LICENSE.txt"
fi
echo "== Validating Info.plist =="
plutil -lint "$CONTENTS/Info.plist"

echo "== Inspecting dynamic library closure (Apple frameworks and admitted Sparkle only) =="
otool -L "$MACOS_DIR/WheelSee"
ALLOWED_DYLIBS='^[[:space:]]*(/System/Library/|/usr/lib/)'
if [[ "$UPDATER" == 1 ]]; then
    ALLOWED_DYLIBS='^[[:space:]]*(/System/Library/|/usr/lib/|@rpath/Sparkle.framework/Versions/B/Sparkle[[:space:]])'
fi
if otool -L "$MACOS_DIR/WheelSee" | tail -n +2 | grep -Ev "$ALLOWED_DYLIBS" ; then
    echo "ERROR: Unexpected non-system dynamic library linked into WheelSee" >&2
    exit 1
fi

echo "== Code signing (mode: $SIGNING_MODE) =="
SIGNING_TIER="AD-HOC (NOT APPLE-NOTARIZED)"
SIGN_ARGS=(--force --sign "$SIGN_IDENTITY")
if [[ -n "${CODESIGN_KEYCHAIN:-}" ]]; then SIGN_ARGS+=(--keychain "$CODESIGN_KEYCHAIN"); fi
case "$SIGNING_MODE" in
    adhoc) SIGN_ARGS+=(--timestamp=none) ;;
    self-signed)
        SIGN_ARGS+=(--timestamp=none)
        SIGNING_TIER="SELF-SIGNED (UNNOTARIZED; GATEKEEPER AND TCC NOT GUARANTEED)"
        ;;
    developer-id)
        SIGN_ARGS+=(--options runtime --timestamp)
        SIGNING_TIER="DEVELOPER ID SIGNED (UNNOTARIZED)"
        ;;
    development)
        SIGN_ARGS+=(--timestamp=none)
        SIGNING_TIER="DEVELOPMENT SIGNED (LOCAL ONLY)"
        ;;
esac
if [[ "$UPDATER" == 1 ]]; then
    FRAMEWORK="$CONTENTS/Frameworks/Sparkle.framework"
    # Sign nested code inside-out, never --deep signing.
    for helper in "$FRAMEWORK/Versions/B/XPCServices/"*.xpc \
                  "$FRAMEWORK/Versions/B/Updater.app" "$FRAMEWORK/Versions/B/Autoupdate"; do
        [[ -e "$helper" ]] || { echo "Missing admitted Sparkle helper"; exit 1; }
        codesign "${SIGN_ARGS[@]}" "$helper"
    done
    codesign "${SIGN_ARGS[@]}" "$FRAMEWORK"
fi
codesign "${SIGN_ARGS[@]}" --entitlements "$ROOT_DIR/Resources/WheelSee.entitlements" "$APP_BUNDLE"
if [[ "$SIGNING_MODE" == developer-id ]]; then
    codesign -dv --verbose=4 "$APP_BUNDLE" 2>&1 | grep -q '^Authority=Developer ID Application:'
fi

codesign --verify --deep --strict --verbose=2 "$APP_BUNDLE"

DIST_ZIP="$BUILD_DIR/WheelSee-$RELEASE_VERSION-$ARCH.zip"
rm -f "$DIST_ZIP"
ditto -c -k --keepParent "$APP_BUNDLE" "$DIST_ZIP"

if [[ -n "${NOTARY_PROFILE:-}" ]]; then
    if [[ "$SIGNING_MODE" != developer-id ]]; then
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
