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
# The witness suite was admitted with the first 0.2.0 reliability candidate.
# Later tests intentionally use new APIs absent from the old core, so freeze
# the witness source rather than allowing unrelated compile errors to pass.
git show 9fe75d4ac972124d13e09b04ea2018f1ad2d2f10:Tests/WheelSeeCoreTests/WheelSeeCoreTests.swift > "$work/Tests/WheelSeeCoreTests/WheelSeeCoreTests.swift"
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
