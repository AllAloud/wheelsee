#!/usr/bin/env bash
set -euo pipefail
ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
MASTER="$ROOT_DIR/assets/WheelSeeAppIcon.png"
OUTPUT="${1:?Usage: build-app-icon.sh output.icns}"
SCRATCH="$(mktemp -d)"
trap 'rm -rf "$SCRATCH"' EXIT
ICONSET="$SCRATCH/WheelSee.iconset"
mkdir "$ICONSET"
for size in 16 32 128 256 512; do
    sips -s format png -z "$size" "$size" "$MASTER" --out "$ICONSET/icon_${size}x${size}.png" >/dev/null
    doubled=$((size*2))
    sips -s format png -z "$doubled" "$doubled" "$MASTER" --out "$ICONSET/icon_${size}x${size}@2x.png" >/dev/null
done
# Use Apple's native ICNS encoder, including Finder's low-resolution layouts.
iconutil -c icns "$ICONSET" -o "$OUTPUT"
iconutil -c iconset "$OUTPUT" -o "$SCRATCH/Decoded.iconset"
# Test the actual native encoder/decoder output, not PNG chunks in isolation.
swift "$ROOT_DIR/scripts/verify-app-icon.swift" "$OUTPUT" "$SCRATCH/Decoded.iconset"
