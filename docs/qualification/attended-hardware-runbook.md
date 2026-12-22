# Attended Physical Hardware Qualification Runbook (MX Master 4)

**Status: HOLD — Physical hardware evidence is NOT yet recorded.**
Automated CI tests verify deterministic classification (12,000+ mixed cases), in-memory SPI field-55 readback, build cleanliness, and `.app` bundle integrity, but **cannot** prove that macOS visually magnifies the screen or how Logitech drivers interact with your MX Master 4.

## Safety rules before starting

1. Keep your built-in trackpad or keyboard zoom shortcut (`Option+Command+8` and `Control+scroll`) ready at all times.
2. WheelSee NEVER silently changes macOS Accessibility Zoom settings, mouse driver settings, or permissions.
3. Run Gate A (`wheelsee-probe`) first in listen-only mode before testing any zoom pulse.
4. Stop immediately (`Ctrl-C` in CLI or **Disable Immediately** / `Cmd+Q` in WheelSee) if normal scrolling is ever disrupted.

## Prerequisites on the test Mac

1. In **System Settings → Accessibility → Zoom**, manually enable **"Use scroll gesture with modifier keys to zoom"** and select **Full screen** zoom style.
2. In your mouse driver (if testing Logi Options+ or OpenLogi), ensure the MX Master 4 thumbwheel is mapped to **Horizontal Scroll**.
3. Checkout the exact candidate commit on your Mac and build in release mode:
   ```bash
   git fetch origin feat/implement-native-thumbwheel-zoom
   git checkout feat/implement-native-thumbwheel-zoom
   git rev-parse HEAD
   ./scripts/build-and-test.sh
   ./scripts/package-app.sh
   ```
4. Grant **Accessibility** (and **Input Monitoring** if prompted for raw HID observation) to Terminal (for `wheelsee-probe`) or `build/WheelSee.app` (for the menu-bar app).

## Gate A — Mandatory real-device feasibility probe

### A1. Environment & device discovery (read-only)
```bash
.build/release/wheelsee-probe check-env
```
Confirm:
- `Accessibility granted: true`
- `SPI field55->28 check: true`
- `Sender ID dlsym bridge: true`
- Your MX Master 4 appears with `hwheel=yes` and `trackpad=no`.

### A2. Listen-only scroll & attribution diagnostic (zero interception)
```bash
.build/release/wheelsee-probe listen --seconds 20
```
During the 20-second window, perform in order:
1. 3 slow ticks on the **MX Master 4 thumbwheel** (left, then right).
2. 3 ticks on the **MX Master 4 main vertical wheel**.
3. 2 **Control+main-wheel** native zoom gestures (observe `f55=28` vs `f55=22`).
4. 2 horizontal two-finger swipes on the **built-in trackpad** (observe non-zero `phase`).

Inspect the printed output:
- Does MX Master 4 thumbwheel report non-zero `sender=0x...` matching `regID` (`directSenderID`), or `sender=0x0(none(stripped))` accompanied within 25 ms by `[HID ...] axis=horizontal` (`boundedHIDCorrelation`)?
- Verify zero raw keyboard events appear and no files are written.

### A3. Controlled bounded native zoom pulse
```bash
# Test session tap post first (single +4 px pulse, auto-reverses after 1.5s):
.build/release/wheelsee-probe zoom-test --confirm-attended --delta 4 --tap session --reverse

# If session tap did not visually magnify, test hid tap post:
.build/release/wheelsee-probe zoom-test --confirm-attended --delta 4 --tap hid --reverse
```
Record whether the Mac screen **actually zoomed smoothly in and back out** (full-screen Accessibility Zoom, NOT browser/app pinch zoom). Restore zoom to 100% with `Option+Command+8` or `Control+scroll` if needed.

## Gate B & C — Full hardware qualification matrix

Launch the packaged app:
```bash
open build/WheelSee.app
```
1. Complete the **Attended Calibration** window for your MX Master 4.
2. Execute the full matrix from `docs/qualification/hardware-test-plan.md`:
   - Transports: **Bluetooth** and **Logi Bolt**
   - Driver states (tested individually, never simultaneously): **Driver-free**, **Logi Options+**, **OpenLogi**
   - At least **1,000 deliberate alternating scroll events** distributed across qualified cells, mixing MX4 thumbwheel, MX4 main wheel, trackpad horizontal/momentum, another mouse, Shift+vertical, and Control+scroll. Verify **zero unintended captures** and **zero stuck input**.
   - Test both directions of macOS **Natural Scrolling**, fine slow rolls, rapid rolls, immediate reversals, sleep/wake, mouse disconnect/reconnect, driver restart, permission revocation, and VoiceOver + keyboard navigation of every menu-bar and calibration control.
3. Performance & soak measurements (release build):
   - Callback latency (`p50`/`p95`/`p99` from WheelSee's Setup Guide & Session Diagnostics or `wheelsee-probe`; target `p95 < 1 ms`).
   - Idle CPU over 10 minutes via `ps -o %cpu,rss,etime -p $(pgrep -x WheelSee)` sampled every 30s (target average `<= 0.5%`).
   - 1-hour mixed active/idle soak recording baseline/peak/end RSS via `footprint` or `ps` and confirming bounded memory and responsive input.

Record anonymized results in a dated receipt under `docs/qualification/` using `docs/qualification/qualification-receipt-template.md`.
