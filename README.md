# WheelSee

**Zoom your Mac with a turn of your thumb.**

WheelSee is a free, MIT-licensed macOS accessibility utility that turns the horizontal thumbwheel on a selected compatible mouse into native macOS Accessibility full-screen zoom, without holding a keyboard modifier.

WheelSee is part of the [AllAloud](https://github.com/AllAloud) accessibility ecosystem. It is not a replacement mouse driver, a separate screen magnifier, or an application-specific zoom tool.

## Status

**Release candidate ready for owner signoff (`0.1.0`, ad-hoc signed, not Apple-notarized).**

- **Attended-verified on `MacBookPro18,2` (M1 Max, macOS `27.2.1` build `26B131`) with Logitech MX Master 4**:
  - **Logi Bolt USB Receiver + Logi Options+ `3.10.1050079`** *(**PASS**)*: WheelSee opens the Logitech HID++ 2.0 vendor collection nonexclusively (`kIOHIDOptionsTypeNone`), discovers the mouse's `0x2150` thumbwheel feature index (`slot=2, feat=0x13`) via strictly read-only `IRoot.getFeature(0x2150)` queries (zero configuration or diversion writes), and correlates decoded `0x2150` rotation notifications (signed delta, direction, gesture state, bounded per-report frame budget) with independently verified Options+ continuous horizontal scroll events (`hidppThumbWheelCorrelation`). Requires **Accessibility** and **Input Monitoring** permissions while keeping all Options+ features intact. Measured idle CPU average: `0.24%` (`106.6 MiB` RSS); 1h05m live soak showed zero RSS growth (`103.4 → 101.8 MiB`).
  - **Logi Bolt USB Receiver (Driver-free)** *(**PASS**)*: uses positive hardware `directSenderID` attribution via DriverKit descendant `IOHIDEventService` (requires **Accessibility** permission only).
  - **Not claimed in 0.1.0 (`NOT RUN`)**: Bluetooth transport, OpenLogi, and other mouse models.
- See [2026-12-23 qualification receipt](docs/qualification/2026-12-23-wheelsee-0.1.0-qualification-receipt.md) and [2026-12-22 feasibility receipt](docs/qualification/2026-12-22-mx-master-4-qualification-receipt.md).

## Build, test, and package from source (macOS 13+ / Swift 5.10+)

```bash
# Build debug & release (-warnings-as-errors), run 12,000+ deterministic tests & core benchmark
./scripts/build-and-test.sh

# Assemble reproducible ad-hoc signed build/WheelSee.app + build/WheelSee-0.1.0-<arch>.zip
./scripts/package-app.sh

# Optional: Developer ID signing + Apple notarization/stapling (not required for 0.1.0)
CODESIGN_IDENTITY="Developer ID Application: <Team Name> (<TEAMID>)" \
NOTARY_PROFILE="<keychain-notarytool-profile>" \
./scripts/package-app.sh
```

> **Signing, Gatekeeper & Permissions (0.1.0 ad-hoc release policy):**
> - WheelSee 0.1.0 is distributed as a free MIT-licensed **ad-hoc signed, non-notarized** macOS app (no paid Apple Developer membership is required).
> - Because the build is not Apple-notarized, macOS Gatekeeper may warn on first launch of a downloaded ZIP. To open it without weakening system-wide security, use **System Settings → Privacy & Security → Open Anyway** after the first launch attempt, or build directly from source with `./scripts/package-app.sh`. **Never** disable Gatekeeper globally or disable SIP.
> - Because rebuilding an ad-hoc app changes its code signature hash, macOS requires removing (`−`) and re-adding (`+`) `WheelSee.app` in **System Settings → Privacy & Security → Accessibility** (and **Input Monitoring** when using Logi Options+) after a local rebuild, then reopening the app.

## Intended experience (once hardware-qualified)

1. Enable native macOS Accessibility Zoom (**System Settings → Accessibility → Zoom → Use scroll gesture with modifier keys to zoom**, Full screen).
2. Keep the mouse thumbwheel mapped to **Horizontal Scroll** in your existing mouse software (if installed).
3. Launch WheelSee, grant **Accessibility** (and **Input Monitoring** if raw HID correlation is needed), select your mouse, and complete the short attended calibration.
4. Roll the thumbwheel to zoom smoothly in and out without holding a modifier key.

Ordinary vertical scrolling, built-in trackpad gestures, other mice, keyboard shortcuts, and native `Control+scroll` remain untouched. Whenever permissions, device identity, or the native zoom route are unavailable, WheelSee fails open and passes all input through unchanged.

## Project documentation

- [Product strategy](docs/product-strategy.md)
- [Architecture](docs/architecture.md)
- [Research and source admission](docs/research/source-admission.md)
- [Physical device qualification plan](docs/qualification/hardware-test-plan.md)
- [Attended hardware runbook](docs/qualification/attended-hardware-runbook.md)
- [Qualification receipt (2026-12-23 hardened candidate)](docs/qualification/2026-12-23-wheelsee-0.1.0-qualification-receipt.md)
- [MX Master 4 physical feasibility receipt (2026-12-22)](docs/qualification/2026-12-22-mx-master-4-qualification-receipt.md)
- [Software & CI qualification receipt (pre-hardware HOLD)](docs/qualification/ci-software-qualification-receipt.md)
- [Architecture decision records](openspec/adr/README.md)
- [Active OpenSpec change](openspec/changes/implement-native-thumbwheel-zoom/proposal.md)
- [Contributing](CONTRIBUTING.md)
- [Security and privacy](SECURITY.md)

## License

[MIT](LICENSE). WheelSee has zero third-party runtime dependencies. See [third-party notices](THIRD_PARTY_NOTICES.md).

WheelSee is independent of Apple and Logitech. Product names identify the relevant platforms and devices, not endorsements.
