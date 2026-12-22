# WheelSee Software & Hosted CI Qualification Receipt (Pre-Hardware HOLD)

- **Receipt Date**: 2026-12-22
- **Branch**: `feat/implement-native-thumbwheel-zoom`
- **Foundation `main` Revision**: `a4cc23dfe1190471ada0a715e0790078609f24f5`
- **Code Revision Verified on Both Architectures**:
  - `0290653136d7232ff18552af094863ea22811d08` (passed on both `macos-26` arm64 and `macos-15-intel` x86_64)
  - `a2684f9661837720b8614d73a2b9280b32b961aa` (passed on `macos-15-intel` x86_64; final candidate CI runs recorded in handoff)
- **Overall Release Disposition**: **HOLD** — All automated software, deterministic safety, provenance, and macOS packaging checks pass. Mandatory physical Mac / Logitech MX Master 4 feasibility (Gate A) and hardware qualification matrix (Gate B/C) have **NOT** been run yet.

## Hosted Runner & Toolchain Evidence

### 1. Apple Silicon (`macos-26`, arm64) — Run `51136221576` (`0290653`)
- **OS**: macOS `26.7.3` (Build `25G342`), `arm64`
- **Toolchain**: Xcode `26.6`, Apple Swift `6.3.3` (`swiftlang-6.3.3.1.3 clang-2100.1.1.101`)
- **Commands executed**:
  - `./scripts/build-and-test.sh` (debug `-warnings-as-errors`, `swift test`, release `-warnings-as-errors`, `wheelsee-bench --iterations 20000`)
  - `./scripts/package-app.sh` (release `WheelSee.app`, `plutil -lint`, `otool -L` Apple-system-only closure, ad-hoc `codesign --verify --deep --strict`)
  - `./scripts/verify-repo.sh --no-openspec`
- **Results**:
  - Unit tests: `15/15` passed (including `12,000` mixed synthetic classifications: `0` unintended captures, `0` recursive events, in-memory SPI `field 55 = 28` readback verified).
  - Deterministic core classifier release microbenchmark (`20,000` events, NOT a substitute for physical tap latency): `p50 = 0.0001 ms (83 ns)`, `p95 = 0.0001 ms (125 ns)`, `p99 = 0.0001 ms (125 ns)`, `max = 0.0390 ms`.
  - App bundle: `WheelSee.app` valid on disk, satisfies Designated Requirement, Apple system frameworks only.

### 2. Intel (`macos-15-intel`, x86_64) — Run `51137210433` (`a2684f9`)
- **OS**: macOS `15.8.3` (Build `24H241`), `x86_64`
- **Toolchain**: Xcode `16.4`, Apple Swift `6.1.2` (`swiftlang-6.1.2.1.2 clang-1700.0.13.5`)
- **Results**:
  - Unit tests: `16/16` passed (`WheelSeeConstantsTests` 1, `WheelSeeCoreTests` 11 including 12,000 mixed synthetic cases, `WheelSeeMacOSTests` 4 including continuous/discrete/negative native zoom construction, self-event recursion guard, and preferences round-trip/legacy decode).
  - Deterministic core classifier release microbenchmark (`20,000` events): `p50 = 0.0001 ms (98 ns)`, `p95 = 0.0001 ms (145 ns)`, `p99 = 0.0002 ms (173 ns)`, `max = 0.0242 ms`.
  - App bundle: `WheelSee.app` valid on disk, satisfies Designated Requirement, Apple system frameworks only (`WheelSee` binary SHA-256 on x86_64 runner: `8dd5059200d4646413a32076bc40f5dd00edba189a201931efc68450f5f9a909`).

### 3. OpenSpec & Provenance Hygiene
- `openspec validate --all --strict --no-interactive` (OpenSpec `1.13.0`): `1 passed, 0 failed`.
- `git diff --check`: clean.
- Zero external SwiftPM package dependencies (`Package.swift`).
- Zero quarantined/forbidden identifiers (`CGEventField(87)`, CalmMouse, Mac Mouse Fix, OpenLogi zoom-fix code).
- Zero hardware serial number reads (`kIOHIDSerialNumberKey` / `SerialNumber`).
- All relative documentation links verified.

## Mandatory Unrun Physical Gates (HOLD)

The following gates require an attended session on the owner's physical Mac with a real Logitech MX Master 4 (see [attended-hardware-runbook.md](attended-hardware-runbook.md) and [hardware-test-plan.md](hardware-test-plan.md)):

1. **Gate A (Feasibility)**: Real visible macOS full-screen Accessibility Zoom via `wheelsee-probe` (`--tap session` and/or `--tap hid`), plus real Bluetooth & Logi Bolt attribution observation across driver-free, Logi Options+, and OpenLogi.
2. **Gate B (Hardware Matrix & Recovery)**: >= 1,000 deliberate alternating physical scroll events across qualified cells, zero unintended captures/stuck input, Natural Scrolling ON/OFF, sleep/wake, disconnect/reconnect, driver restart, permission revocation, and manual VoiceOver/keyboard UI audit.
3. **Gate B (Real-Mac Performance & Soak)**: Release-mode hot callback `p50/p95/p99` (`p95 < 1 ms`), 10-minute idle CPU (`<= 0.5%`), and 1-hour mixed active/idle soak RSS/queue bounds.
4. **Gate C (Packaging & Release Signoff)**: Local Mac installation/uninstall verification, Developer ID signing/notarization decision, and explicit maintainer approval before merge, tag, publication, or OpenSpec archive.
