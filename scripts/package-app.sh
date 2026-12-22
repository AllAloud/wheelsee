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

echo "== Validating Info.plist =="
plutil -lint "$CONTENTS/Info.plist"

echo "== Inspecting dynamic library closure (must contain Apple system frameworks only) =="
otool -L "$MACOS_DIR/WheelSee"
if otool -L "$MACOS_DIR/WheelSee" | tail -n +2 | grep -Ev '^\s*(/System/Library/|/usr/lib/)' ; then
    echo "ERROR: Unexpected non-system dynamic library linked into WheelSee" >&2
    exit 1
fi

echo "== Code signing (identity: $SIGN_IDENTITY) =="
if [[ "$SIGN_IDENTITY" == "-" ]]; then
    codesign --force --sign - --entitlements "$ROOT_DIR/Resources/WheelSee.entitlements" "$APP_BUNDLE"
    echo "NOTE: Built with ad-hoc signature for local development/testing only (NOT a notarized release)."
else
    codesign --force --options runtime --timestamp --sign "$SIGN_IDENTITY" --entitlements "$ROOT_DIR/Resources/WheelSee.entitlements" "$APP_BUNDLE"
fi

codesign --verify --deep --strict --verbose=2 "$APP_BUNDLE"

echo "== SHA-256 checksums =="
shasum -a 256 "$MACOS_DIR/WheelSee" "$CONTENTS/Info.plist"

echo "Packaging complete: $APP_BUNDLE"
