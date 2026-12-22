#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT_DIR"

echo "== Toolchain =="
if command -v sw_vers >/dev/null 2>&1; then
    sw_vers
fi
uname -m
if command -v xcodebuild >/dev/null 2>&1; then
    xcodebuild -version || true
fi
swift --version

echo "== Debug build (warnings as errors) =="
swift build -c debug -Xswiftc -warnings-as-errors

echo "== Deterministic Core + macOS SPI unit tests =="
swift test

echo "== Release build (warnings as errors) =="
swift build -c release -Xswiftc -warnings-as-errors

echo "== Deterministic core classifier release benchmark (20,000 events) =="
BIN_DIR="$(swift build -c release --show-bin-path)"
"$BIN_DIR/wheelsee-bench" --iterations 20000
