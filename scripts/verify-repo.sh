#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT_DIR"

SKIP_OPENSPEC=0
if [[ "${1:-}" == "--no-openspec" ]]; then
    SKIP_OPENSPEC=1
fi

echo "== git diff --check =="
git diff --check

if [[ "$SKIP_OPENSPEC" -eq 0 ]]; then
    echo "== OpenSpec strict validation =="
    if command -v openspec >/dev/null 2>&1; then
        openspec validate --all --strict --no-interactive
    else
        npx --yes @fission-ai/openspec@1.13.0 validate --all --strict --no-interactive
    fi
fi

echo "== Verify zero third-party runtime dependencies in Package.swift =="
if grep -Eq '\.package\s*\(' Package.swift; then
    echo "ERROR: Unexpected external package dependency declared in Package.swift" >&2
    exit 1
fi

echo "== Verify no quarantined/forbidden identifiers in Sources/ or Tests/ =="
if grep -RInE 'kMFCGEventFieldSenderID|kWheelSeeCGEventFieldSenderID|CalmMouse|mac-mouse-fix|CGEventField\(rawValue:\s*87\)' Sources/ Tests/ 2>/dev/null; then
    echo "ERROR: Forbidden/quarantined identifier found" >&2
    exit 1
fi

echo "== Verify no serial-number reading in Sources/ =="
if grep -RInE 'kIOHIDSerialNumberKey|SerialNumber' Sources/ 2>/dev/null; then
    echo "ERROR: Hardware serial number access is prohibited in WheelSee" >&2
    exit 1
fi

echo "Repository checks passed."
