# WheelSee Physical Qualification Receipt (MX Master 4 — Attended Session)

- **Receipt Date**: 2026-12-22 (local session spanning 2026-12-22 to 2026-12-23)
- **Tested Code Commit SHA**: `885ca2effcd89734892fece6e23e8d5fba36ebd8` (branch `feat/implement-native-thumbwheel-zoom`; started from `ed1f7070cab8ea00b28807c6003e759aac4771b8`)
- **Passing GitHub Actions CI on Code SHA**:
  - `OpenSpec validation`: Run `51206280997` (PASS)
  - `macOS build, test and package`: Run `51206280982` (PASS)
- **Tester**: Project owner (attended) + local macOS qualification engineer
- **Reference Mac**: `MacBookPro18,2` (`arm64`)
- **macOS Version & Build**: macOS `27.2.1` (Build `26B131`)
- **Xcode / Swift Version**: Xcode `27.0` (`27A266a`), Apple Swift `6.4` (`swiftlang-6.4.0.34.1 clang-2100.3.34.1`)
- **Mouse Hardware**: Logitech MX Master 4 (via Logi Bolt USB Receiver `vid=0x046D pid=0xC548`; serial numbers never read or recorded)

## Gate A — Feasibility Probe Results

- `wheelsee-probe check-env`: **PASS**
  - `Accessibility granted`: `true`
  - `Input Monitoring`: `true`
  - `SPI field55->28 check`: `true` (in-memory readback)
  - `Sender ID dlsym bridge`: `true`
  - `Nonexclusive HID open`: `true`
  - Detected devices:
    - `Apple Internal Keyboard / Trackpad (Other)` (`vid=0x05AC pid=0x0343`, `hwheel=no`, `trackpad=yes`)
    - `USB Receiver (USB)` (`vid=0x046D pid=0xC548`, `hwheel=yes`, `trackpad=no`, DriverKit descendant `IOHIDEventService` sender ID mapped after fix `db9bb05`)
- `wheelsee-probe listen` attribution observation (zero interception, zero keyboard events, zero log files):
  - **Logi Bolt / Driver-free** (`logioptionsplus_agent` temporarily unloaded via `launchctl bootout`): **`directSenderID`** — macOS DriverKit reports `IOHIDEventGetSenderID` from the descendant `AppleUserHIDEventDriver` (`IOHIDEventService`) under `AppleUserUSBHostHIDDevice`, plus raw HID AC Pan (`0x0C:0x0238`) on the parent `IOHIDDevice`. Discrete scroll events (`cont=0`, `phase=(0,0)`, `pid=0`).
  - **Logi Bolt / Logi Options+ `3.10.1050079`**: Initially `stripped-uncorrelatable` on `ed1f707` because `logioptionsplus_agent` diverts the thumbwheel via vendor HID++ (zero standard HID AC Pan events) and injects synthetic continuous `CGEvent` horizontal scrolls (`sender=0x0`, `cont=1`, `phase=(1,0)/(2,0)/(4,0)`). Nonexclusive sibling-interface probing confirmed that the Bolt receiver's vendor interface (`usagePage=0xFF00`) opens cleanly (`kIOHIDOptionsTypeNone`) alongside Options+ and delivers raw input reports every ~15–45 ms during thumbwheel motion (and zero reports during trackpad swipes). Implementing **`boundedVendorReportCorrelation`** (nonexclusive vendor report arrival timing within 150 ms, zero payload reading, zero HID++ commands, requiring Input Monitoring) enabled live full-screen thumbwheel zoom alongside Logi Options+ `3.10.1050079`.
  - **Bluetooth / Driver-free, Options+, OpenLogi**: `NOT RUN`
- `wheelsee-probe zoom-test --confirm-attended --reverse`:
  - `--tap session` (`+4/-4 px`, `+20/-20 px`, and `+200/-200 px`): **ACTUAL FULL-SCREEN ZOOM** visually confirmed by owner (smooth native macOS Accessibility full-screen magnification in and out, zero modifier injection).
  - `--tap hid`: `NOT RUN` (not needed; `--tap session` succeeded).
  - Prerequisite confirmed: **System Settings → Accessibility → Zoom → "Use scroll gesture with modifier keys to zoom"** ON, style **Full screen**.

## Real-Hardware Bugs Uncovered & Fixed During Session

1. **DriverKit `IOHIDEventService` sender ID mismatch** (`db9bb05`): `IOHIDDeviceGetService` returns `AppleUserUSBHostHIDDevice` while `IOHIDEventGetSenderID` returns its descendant `AppleUserHIDEventDriver`. Fixed by walking descendant `IOHIDEventService` entries off the hot path at device discovery time; added regression test.
2. **Calibration window focus & Accessibility-only discovery** (`9f3c77b`): `LSUIElement` `MenuBarExtra(.window)` did not elevate window focus reliably, `HIDDeviceMonitor.stop()/start()` had an async cleanup race, and `IOHIDManagerOpen` returns `kIOReturnNotPermitted` without Input Monitoring even though `directSenderID` only needs Accessibility. Fixed with explicit activation/ordering, synchronized shutdown, read-only IORegistry pointing-device enumeration, and `+20/-20 px` calibration pulse.
3. **USB disconnect/reconnect stale registry IDs & Stop Listening UX** (`7d90de8`): In Accessibility-only mode, unplugging/replugging Bolt assigned fresh IORegistry/sender IDs not picked up by the stale device list, and Stop Listening cleared matched attribution. Fixed by refreshing read-only IORegistry snapshots on topology change and preserving matched calibration on Stop Listening; added regression test.
4. **Automatic reconnect rebind across USB ports & relaunch** (`bd2e33c`): After one-time attended `directSenderID` calibration, unplugging and replugging the Bolt receiver (including into a different USB port) now automatically rebinds the fresh live `registryEntryID` and `senderRegistryIDs` strictly when exactly one unambiguous matching non-trackpad device is connected (failing open on duplicate/ambiguous devices). Verified live on physical Mac by owner across different USB ports; added regression test.
5. **Logi Options+ `3.10.1050079` coexistence via `boundedVendorReportCorrelation`**: Added nonexclusive (`kIOHIDOptionsTypeNone`) observation of sibling `usagePage >= 0xFF00` vendor HID interface report arrivals (zero payload bytes read or logged, zero HID++ commands sent) correlated within a bounded 150 ms window against `senderID == 0, momentumPhase == 0` synthetic horizontal scrolls. Trackpad (`senderID != 0`), main vertical wheel (`deltaY != 0`), and modifier+scroll remain strictly isolated. Verified live on physical Mac alongside Logi Options+ `3.10.1050079`; added regression test.

## Gate B — Transport x Driver Matrix (MX Master 4)

| Transport | Driver Configuration | Driver Version | Attribution Mode | Visual Full-Screen Zoom | Event Count | Unintended Captures | Recovery (Reconnect) | Status |
| --- | --- | --- | --- | --- | ---: | ---: | --- | --- |
| Bluetooth | Driver-free | N/A | — | — | 0 | 0 | — | NOT RUN |
| Bluetooth | Logi Options+ | — | — | — | 0 | 0 | — | NOT RUN |
| Bluetooth | OpenLogi | — | — | — | 0 | 0 | — | NOT RUN |
| Logi Bolt | Driver-free | N/A | `directSenderID` | **YES** (smooth full-screen in/out, direction & sensitivity verified) | Attended live test (formal >= 1,000 counter not recorded) | 0 observed | **PASS** (USB unplug/replug & different USB port auto-rebind verified; sleep/wake & permission-revoke NOT RUN) | **HOLD (Partial PASS)** |
| Logi Bolt | Logi Options+ | `3.10.1050079` | `boundedVendorReportCorrelation` (requires Input Monitoring) | **YES** (smooth continuous zoom; slower/inverted vs driver-free due to Options+ pixel scaling & direction setting, tunable via WheelSee Sensitivity/Direction) | Attended live test (formal >= 1,000 counter not recorded) | 0 observed | Fail-open without Input Monitoring; auto-rebind supported | **HOLD (Partial PASS)** |
| Logi Bolt | OpenLogi | — | — | — | 0 | 0 | — | NOT RUN |

**Total formal recorded alternating physical scroll events**: `NOT RUN` (owner confirmed smooth live thumbwheel zoom and USB-port reconnect, but deferred the formal >= 1,000 counter run).

## Gate B — Performance, Soak & Accessibility

- **Listen-only probe callback latency (real MX Master 4 input)**:
  - Driver-free Bolt (`n = 173`): `p50 = 0.0608 ms`, `p95 = 0.1231 ms`, `p99 = 0.2057 ms`
  - Options+ Bolt (`n = 295`): `p50 = 0.0771 ms`, `p95 = 0.3928 ms`, `p99 = 1.2425 ms`
- **Active release `WheelSee.app` callback latency histogram**: `NOT RUN`
- **Idle CPU (10 min average, method: `ps`)**: `NOT RUN` (point-in-time observation on active release `WheelSee.app` via `ps -o %cpu,rss,etime`: `0.0% CPU`, `115.3 MiB` RSS at `04:06` uptime)
- **1-hour mixed soak RSS**: `NOT RUN`
- **VoiceOver & keyboard navigation audit**: `NOT RUN`
- **Preferences & privacy audit (`~/Library/Application Support/WheelSee/preferences.json`)**: **PASS** — inspected on disk; contains only non-PII preferences (`direction`, `sensitivity`, `postDestination`, `isEnabled`, `launchAtLogin`, and non-serial device `vid/pid/transport/location/registryIDs`); zero serial numbers or input traces.
- **Automated unit & synthetic suite (`./scripts/build-and-test.sh`)**: **PASS** (`20/20` tests passing on local macOS `27.2.1` `arm64`, including `12,000` mixed synthetic classifications, DriverKit descendant sender IDs, USB reconnect/auto-rebind, Logi Options+ `boundedVendorReportCorrelation` + trackpad isolation, and in-memory SPI `field 55 = 28` readback).

## Disposition

- **Gate A (Feasibility)**: **PASS** for Logitech MX Master 4 over **Logi Bolt (Driver-free)** and **Logi Bolt (Logi Options+ `3.10.1050079`, with Input Monitoring and thumbwheel mapped to Horizontal Scroll)** on macOS `27.2.1` (`arm64`).
- **Overall Release Gate Status**: **OWNER-ACCEPTED (NARROWED SCOPE)** — Remaining `NOT RUN` items explicitly retained below as known limitations until executed.
- **Outstanding Items (Deferred / Narrowed Out of Initial Scope)**:
  1. Untested matrix cells (`Bluetooth` driver-free/Options+/OpenLogi; `Logi Bolt` OpenLogi).
  2. Formal >= 1,000 mixed physical scroll event count, Natural Scrolling ON/OFF matrix, sleep/wake & permission-revocation recovery checks.
  3. Release-mode active tap latency histogram, 10-minute idle CPU average, and 1-hour mixed soak.
  4. Manual VoiceOver & full keyboard navigation audit.
  5. Local clean uninstall/config removal verification and Developer ID signing/notarization decision for public distribution.
- **Maintainer Signoff**: Accepted by project owner on 2026-12-23 (attended local qualification session; Logi Options+ Horizontal Scroll mapping requirement accepted).
