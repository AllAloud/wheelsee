# WheelSee

**Zoom your Mac with a turn of your thumb.**

WheelSee is a free, MIT-licensed macOS accessibility utility that turns the horizontal thumbwheel on a selected compatible mouse into native macOS Accessibility full-screen zoom, without holding a keyboard modifier.

WheelSee is part of the [AllAloud](https://github.com/AllAloud) accessibility ecosystem. It is not a replacement mouse driver, a separate screen magnifier, or an application-specific zoom tool.

## Status

**Release candidate ready for independent review (`HOLD` for public distribution pending Developer ID signing/notarization and owner signoff).**

- **Attended-verified on `MacBookPro18,2` (M1 Max, macOS `27.2.1` build `26B131`) with Logitech MX Master 4**:
  - **Logi Bolt USB Receiver + Logi Options+ `3.10.1050079`** *(mandatory 0.1.0 coexistence — **PASS**)*: WheelSee opens the Logitech HID++ 2.0 vendor collection nonexclusively (`kIOHIDOptionsTypeNone`), discovers the mouse's `0x2150` thumbwheel feature index (`slot=2, feat=0x13`) via strictly read-only `IRoot.getFeature(0x2150)` queries (zero configuration or diversion writes), and correlates decoded `0x2150` rotation notifications (signed delta, direction, and gesture state) with Options+-generated continuous horizontal scroll events (`hidppThumbWheelCorrelation`). Requires **Accessibility** and **Input Monitoring** permissions while keeping all Options+ features intact. Measured idle CPU average: `0.24%` (`106.6 MiB` RSS); 1h05m live soak showed zero RSS growth (`103.4 → 101.8 MiB`).
  - **Logi Bolt USB Receiver (Driver-free)** *(**PASS**)*: uses positive hardware `directSenderID` attribution via DriverKit descendant `IOHIDEventService` (requires **Accessibility** permission only).
  - **Not in 0.1.0 scope (`NOT RUN`)**: Bluetooth, OpenLogi, and other mouse models.
- See [2026-12-23 qualification receipt](docs/qualification/2026-12-23-wheelsee-0.1.0-qualification-receipt.md) and [2026-12-22 feasibility receipt](docs/qualification/2026-12-22-mx-master-4-qualification-receipt.md).

## Build, test, and package locally (macOS 13+ / Swift 5.10+)

```bash
# Build debug & release (-warnings-as-errors), run 12,000+ deterministic tests & core benchmark
./scripts/build-and-test.sh

# Assemble reproducible ad-hoc signed build/WheelSee.app + zip (local development/testing ONLY)
./scripts/package-app.sh

# Assemble a distributable Developer ID signed, notarized, and stapled release (requires Apple Developer credentials)
CODESIGN_IDENTITY="Developer ID Application: <Team Name> (<TEAMID>)" \
NOTARY_PROFILE="<keychain-notarytool-profile>" \
./scripts/package-app.sh
```

> **Signing, Accessibility & distribution note:**
> - **Ad-hoc (`CODESIGN_IDENTITY="-"`, default)** and **Apple Development** signatures are strictly for local development and attended hardware testing — they are **not** distributable releases. Rebuilding an ad-hoc app changes its code signature hash, so macOS Accessibility requires removing (`−`) and re-adding (`+`) `build/WheelSee.app` in **System Settings → Privacy & Security → Accessibility** after a local rebuild.
> - **Distributable releases** require a `Developer ID Application` certificate, hardened runtime (`--options runtime --timestamp`), Apple notarization (`xcrun notarytool submit --wait`), and stapling (`xcrun stapler staple`). No Developer ID certificate or `notarytool` profile is stored in this repository.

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
