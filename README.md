<p align="center">
  <img src="assets/wheelsee-mark.png" alt="WheelSee: an eye with a scroll-wheel pupil" width="144" height="144">
</p>
<h1 align="center">WheelSee</h1>
<p align="center"><strong>Zoom your Mac with a turn of your thumb.</strong></p>

<p align="center">
  <a href="LICENSE"><img alt="MIT license" src="https://img.shields.io/badge/license-MIT-55DDBB"></a>
  <img alt="Native macOS app" src="https://img.shields.io/badge/macOS-native-263F50">
  <img alt="Apple Silicon and Intel build targets" src="https://img.shields.io/badge/build_targets-Apple_Silicon_%7C_Intel-263F50">
</p>
<p align="center">
  <a href="#getting-started">Install</a> · <a href="https://github.com/AllAloud/wheelsee/releases">Releases</a> ·
  <a href="#compatibility">Compatibility</a> ·
  <a href="https://github.com/AllAloud/wheelsee/issues">Feedback</a>
</p>

WheelSee is a small, free, open-source accessibility utility for macOS. It turns a compatible horizontal mouse thumbwheel into the system’s native full-screen Accessibility Zoom. Turn the wheel to zoom in and out without holding Control or another keyboard modifier.

Created for people who rely on screen magnification throughout the day, WheelSee makes that everyday interaction simpler for people with low vision and anyone who finds full-screen magnification useful.

## Why WheelSee?

- **One-handed native zoom.** Use macOS Accessibility Zoom, not app-specific zoom or a separate magnifier.
- **Keep your existing setup.** Designed to work alongside Logitech Options+ and preserve regular vertical scrolling, trackpad gestures and keyboard shortcuts.
- **Make it yours.** Choose a compatible mouse, calibrate it, invert the direction, adjust sensitivity and enable or pause from the menu bar.
- **Small and private.** Native Swift, no runtime third-party dependencies, no accounts, telemetry or persistent input recordings.
- **Free and open source.** MIT-licensed, part of the [AllAloud](https://github.com/AllAloud) accessibility ecosystem.

> **[Version 0.1.0 is available](https://github.com/AllAloud/wheelsee/releases/tag/v0.1.0)** for Apple Silicon and Intel. Designed for Logitech MX Master 4 with Logi Bolt; tested in everyday use on Apple Silicon. Install via a DMG or Homebrew.

### Menu bar

<p align="center">
  <img src="assets/menu-screenshot.png" width="340" alt="WheelSee active menu showing enable and immediate pass-through, selected mouse and calibration, zoom direction, sensitivity, launch at login, diagnostics and quit controls.">
</p>

### Menu-bar states

<img src="assets/menu-bar-states.png" width="360" height="144" alt="Outlined eye: disabled. Filled eye: active. Eye with exclamation mark: attention. Each shown in light and dark menu bars.">

The icon changes shape to indicate whether zoom is active or paused, or if setup needs attention. Color is not required to distinguish the states.

## Compatibility

WheelSee currently focuses on one physical mouse: **Logitech MX Master 4**. Other horizontal-wheel devices are candidates for future testing, not supported models by assumption.

| Mouse | Connection and software | Evidence |
| --- | --- | --- |
| Logitech MX Master 4 | Logi Bolt + Logi Options+ | Native zoom demonstrated and owner-confirmed in everyday use |
| Logitech MX Master 4 | Logi Bolt, without Options+ | Native zoom and reconnect demonstrated in attended testing |
| Logitech MX Master 4 | Bluetooth | Not tested |
| Logitech MX Master 4 | OpenLogi | Not tested |
| Other MX Master models and other mice | Any | Not tested |

The physical test machine is a MacBook Pro M1 Max running macOS 27.2.1. The project targets macOS 13 and later and builds for Apple Silicon (arm64) and Intel (x86_64). A build target is not a guarantee of physical compatibility on every OS version or architecture.

See the [0.1.0 release disposition](docs/qualification/2026-12-26-release-disposition.md), the [2026-12-23 qualification receipt](docs/qualification/2026-12-23-wheelsee-0.1.0-qualification-receipt.md), the [initial 2026-12-22 device test](docs/qualification/2026-12-22-mx-master-4-qualification-receipt.md), and the [active qualification plan](openspec/changes/implement-native-thumbwheel-zoom/proposal.md).

## Getting started

### Install with Homebrew

```bash
brew install --cask allaloud/tap/wheelsee
```

The [AllAloud tap](https://github.com/AllAloud/homebrew-tap) selects the correct native DMG for your Mac. New stable releases are synchronized automatically after both macOS installation checks pass. This is a project-maintained tap, not the official Homebrew catalog.

### Install manually

Choose your Mac architecture from the [latest GitHub release](https://github.com/AllAloud/wheelsee/releases/latest):

- [**Apple Silicon (M-series)** — 0.1.0 DMG](https://github.com/AllAloud/wheelsee/releases/download/v0.1.0/WheelSee-0.1.0-arm64.dmg)
- [**Intel** — 0.1.0 DMG](https://github.com/AllAloud/wheelsee/releases/download/v0.1.0/WheelSee-0.1.0-x86_64.dmg)

Check About This Mac if unsure. Verify the DMG against [SHA256SUMS.txt](https://github.com/AllAloud/wheelsee/releases/download/v0.1.0/SHA256SUMS.txt), open it, drag WheelSee into Applications, then eject the disk image. Launch from Applications, not the mounted image.

**Signing:** WheelSee 0.1.0 is ad-hoc signed and not Apple-notarized. macOS Gatekeeper may block downloaded apps, whether installed manually or by Homebrew. Only run a build you trust and have verified. Follow [Apple’s guidance for an individual app](https://support.apple.com/en-us/102445), if available, or build from source. Do not disable macOS security globally.

### Configure

1. In **System Settings → Accessibility → Zoom**, enable the scroll gesture with modifier keys and choose **Full screen** zoom.
2. In Logi Options+ (if installed), leave the thumbwheel assigned to **Horizontal scroll**.
3. Open WheelSee from Applications or your local build and find its menu-bar icon.
4. Grant **Accessibility** permission, plus **Input Monitoring** only if required by the selected input mode.
5. Select your mouse and follow the short calibration. Already granted permissions are skipped; after a permission-triggered quit and reopen, setup resumes automatically. Verify actual screen zoom before enabling it.
6. Turn the thumbwheel to adjust system magnification. Pause or quit WheelSee to restore normal horizontal scrolling.

You can adjust direction and sensitivity in the menu bar. If the mouse or native Zoom settings change, pause and recalibrate. WheelSee is designed to pass through input when attribution or the native route cannot be verified. A system update or driver change may require requalification.

### Update or uninstall

Quit WheelSee before updating. With Homebrew:

```bash
brew update
brew upgrade --cask allaloud/tap/wheelsee
```

For a manual update, replace WheelSee.app in Applications with the new version. Calibration and preferences are saved locally, but macOS may ask for permissions again after an update. An in-app updater is not included in 0.1.0.

To uninstall, quit WheelSee and run `brew uninstall --cask allaloud/tap/wheelsee`, or move the manually installed app to Trash. Local preferences are retained.

### Build from source

On macOS, install the Xcode Command Line Tools and a compatible Swift toolchain (SwiftPM manifest version 5.10, see the project CI for tested toolchains).

```bash
git clone https://github.com/AllAloud/wheelsee.git
cd wheelsee
./scripts/build-and-test.sh
./scripts/package-app.sh
open build/WheelSee.app
```

Release and local builds are ad-hoc signed by default. After updating or rebuilding, macOS may require you to remove and re-add the app in **Privacy & Security → Accessibility** (and **Input Monitoring** when using Logi Options+). No paid Apple Developer account is required. Optional Developer ID signing and Apple notarization remain supported via `CODESIGN_IDENTITY` and `NOTARY_PROFILE` in `scripts/package-app.sh`.

**Options+ and macOS Accessibility Zoom:** On one owner-tested MX Master 4 configuration, Logitech Options+ directed ordinary vertical scrolling to the wrong pane while screen magnification was active, even with WheelSee quit. Disabling Logitech Smooth Scrolling reduced but did not eliminate it; temporarily stopping the Logitech agent restored correct targeting. This is an external compatibility observation, not a requirement to disable Options+ or an assertion about every setup. WheelSee does not remap ordinary vertical scrolling.

## How it works

WheelSee listens to scroll events, attributes input to the selected mouse, and translates qualified horizontal movement into native macOS Zoom events. It uses nonexclusive input observation rather than installing a driver or taking control of the mouse. The Options+ hardening work uses read-only Logitech HID++ thumbwheel discovery and observation. It does not write device configuration.

The native zoom bridge uses private macOS event metadata, so compatibility is established through actual device and OS testing, not just successful compilation.

## Troubleshooting and compatibility reports

If the thumbwheel does not zoom, verify the system Zoom setting, permissions and horizontal-scroll mapping. Pause WheelSee before changing driver settings and recalibrate afterward. If input is not working as expected, disable or quit WheelSee first.

Have a different thumbwheel mouse? [Open a compatibility report](https://github.com/AllAloud/wheelsee/issues/new) with its model, connection, macOS build and driver version. Please do not include serial numbers, private input logs or personal desktop screenshots.

## Project and development

- [Product strategy](docs/product-strategy.md) · [Architecture](docs/architecture.md) · [Architecture decisions](openspec/adr/README.md)
- [Active OpenSpec change](openspec/changes/implement-native-thumbwheel-zoom/proposal.md) · [Qualification plan](docs/qualification/hardware-test-plan.md) · [2026-12-23 receipt](docs/qualification/2026-12-23-wheelsee-0.1.0-qualification-receipt.md)
- [Release workflow](docs/release-workflow.md) · [Contributing](CONTRIBUTING.md) · [Source admission](docs/research/source-admission.md) · [Security and privacy](SECURITY.md)

## License

[MIT](LICENSE). See [third-party notices](THIRD_PARTY_NOTICES.md). WheelSee is an independent AllAloud project and is not affiliated with Apple or Logitech.

### Update research

An optional signed Sparkle updater is under qualification. Current ad-hoc downloads are
not notarized; macOS can require renewed Accessibility and Input Monitoring approval
after an update. No stable self-signed or automatic update release is admitted yet.
