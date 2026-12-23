# WheelSee

**Zoom your Mac with a turn of your thumb.**

WheelSee is a free, MIT-licensed macOS accessibility utility that turns the horizontal thumbwheel on a selected compatible mouse into native macOS Accessibility full-screen zoom, without holding a keyboard modifier.

WheelSee is part of the [AllAloud](https://github.com/AllAloud) accessibility ecosystem. It is not a replacement mouse driver, a separate screen magnifier, or an application-specific zoom tool.

## Status

**Pre-release candidate (Gate A feasible on Logi Bolt Driver-free and Logi Bolt + Logi Options+ `3.10.1050079`; overall release HOLD pending remaining Gate B/C qualification or owner scope narrowing).**

- **Physically verified (attended on `MacBookPro18,2` arm64, macOS `27.2.1` build `26B131`)**:
  - **Logitech MX Master 4 via Logi Bolt USB Receiver (Driver-free)**: smooth native macOS full-screen Accessibility Zoom in and out via `Session Tap` (`field 55 = 28`, zero keyboard modifier injection), `directSenderID` attribution via DriverKit descendant `IOHIDEventService`, direction/sensitivity tuning, and automatic reconnect rebinding across USB ports.
  - **Logitech MX Master 4 via Logi Bolt USB Receiver + Logi Options+ `3.10.1050079`**: live full-screen Accessibility Zoom alongside Options+ using nonexclusive `boundedVendorReportCorrelation` (requires **Input Monitoring** permission; zero HID++ commands sent and zero payload bytes read). Because Options+ sends continuous pixel deltas with its own speed/direction settings, tune WheelSee's **Sensitivity** and **Zoom Direction** controls to taste.
- **Not yet qualified (`NOT RUN / HOLD`)**: Bluetooth transport, OpenLogi, formal >= 1,000 mixed physical event count, 10-minute idle CPU / 1-hour soak, VoiceOver/keyboard audit, and Developer ID signing/notarization. See [2026-12-22 MX Master 4 qualification receipt](docs/qualification/2026-12-22-mx-master-4-qualification-receipt.md).

## Build, test, and package locally (macOS 13+ / Swift 5.10+)

```bash
# Build debug & release (-warnings-as-errors), run 12,000+ deterministic tests & core benchmark
./scripts/build-and-test.sh

# Assemble reproducible ad-hoc signed build/WheelSee.app (for local testing only)
./scripts/package-app.sh
```

> **Signing, Accessibility & distribution note:** Local builds created by `./scripts/package-app.sh` default to an ad-hoc signature (`-`) intended strictly for local development and attended hardware testing. Because rebuilding an ad-hoc app changes its code signature hash, macOS Accessibility requires removing (`−`) and re-adding (`+`) `build/WheelSee.app` in **System Settings → Privacy & Security → Accessibility** after a local rebuild. Distributable releases require Developer ID signing and Apple notarization (`CODESIGN_IDENTITY="..." ./scripts/package-app.sh`) after physical qualification and maintainer signoff.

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
- [MX Master 4 physical qualification receipt (2026-12-22)](docs/qualification/2026-12-22-mx-master-4-qualification-receipt.md)
- [Software & CI qualification receipt (pre-hardware HOLD)](docs/qualification/ci-software-qualification-receipt.md)
- [Architecture decision records](openspec/adr/README.md)
- [Active OpenSpec change](openspec/changes/implement-native-thumbwheel-zoom/proposal.md)
- [Contributing](CONTRIBUTING.md)
- [Security and privacy](SECURITY.md)

## License

[MIT](LICENSE). WheelSee has zero third-party runtime dependencies. See [third-party notices](THIRD_PARTY_NOTICES.md).

WheelSee is independent of Apple and Logitech. Product names identify the relevant platforms and devices, not endorsements.
