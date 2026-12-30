#!/usr/bin/env bash
# Verify the actual published-era core fails the deterministic 0.2.0 regressions.
# No OS event taps, permissions, drivers or native input are involved.
set -euo pipefail
cd "$(dirname "$0")/.."
baseline=61e048beb9be0d07285ebb9b64048c3d1090992f
work="$(mktemp -d)"
trap 'rm -rf -- "$work"' EXIT
mkdir -p "$work/Tests/WheelSeeCoreTests"
git archive "$baseline" Sources/WheelSeeCore | tar -x -C "$work"
cp Tests/WheelSeeCoreTests/WheelSeeCoreTests.swift "$work/Tests/WheelSeeCoreTests/"
cat > "$work/Package.swift" <<'PACKAGE'
// swift-tools-version: 5.10
import PackageDescription
let package = Package(name: "WheelSeeRegressionWitness", platforms: [.macOS(.v13)], targets: [
    .target(name: "WheelSeeCore"),
    .testTarget(name: "WheelSeeCoreTests", dependencies: ["WheelSeeCore"])
])
PACKAGE
set +e
swift test --package-path "$work" --filter 'testNewThumbGestureAfterVerticalMomentumDoesNotBlockFreshBegin|testHIDPPDelayedReportsAndZeroBeginsCannotReopenEarlierRotation' > "$work/log" 2>&1
status=$?
set -e
cat "$work/log"
# An ordinary compile failure does NOT satisfy the witness. Demand both executed
# named regression failures and the previous veto/budget classifications.
test "$status" -ne 0
grep -E "testNewThumbGestureAfterVerticalMomentumDoesNotBlockFreshBegin.*failed" "$work/log"
grep -E "testHIDPPDelayedReportsAndZeroBeginsCannotReopenEarlierRotation.*failed" "$work/log"
grep -F 'hidCorrelationConcurrentVerticalActivity' "$work/log"
grep -F 'hidCorrelationGestureBudgetExhausted' "$work/log"
echo "Expected old-core regression witnesses reproduced at $baseline"
