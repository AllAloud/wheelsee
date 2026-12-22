# WheelSee Physical Qualification Receipt (Template)

- **Receipt Date**: YYYY-MM-DD
- **Candidate Commit SHA**: `<full 40-char SHA>`
- **Tester**: `<name / handle>`
- **Reference Mac**: `<model, chip/architecture, e.g., MacBook Pro M3 Pro arm64>`
- **macOS Version & Build**: `<e.g., macOS 15.x (24Xxxx)>`
- **Xcode / Swift Version**: `<output of swift --version>`
- **Mouse Hardware**: Logitech MX Master 4 (firmware version if known; do NOT include serial numbers)

## Gate A — Feasibility Probe Results

- `wheelsee-probe check-env`: `PASS / FAIL`
  - `SPI field55->28 check`: `true / false`
  - `Sender ID dlsym bridge`: `true / false`
- `wheelsee-probe listen` attribution observation:
  - Bluetooth / Driver-free: `directSenderID / boundedHIDCorrelation / stripped-uncorrelatable`
  - Logi Bolt / Driver-free: `...`
- `wheelsee-probe zoom-test --confirm-attended --delta 4 --reverse`:
  - `--tap session`: `ACTUAL FULL-SCREEN ZOOM / NO VISUAL EFFECT`
  - `--tap hid`: `ACTUAL FULL-SCREEN ZOOM / NO VISUAL EFFECT`
  - Observed behavior with Natural Scrolling ON & OFF: `<notes>`

## Gate B — Transport x Driver Matrix (MX Master 4)

| Transport | Driver Configuration | Driver Version | Attribution Mode | Visual Full-Screen Zoom | Event Count | Unintended Captures | Recovery (Sleep/Reconnect/Revoke) | Status |
| --- | --- | --- | --- | --- | ---: | ---: | --- | --- |
| Bluetooth | Driver-free | N/A | | | 0 | 0 | | NOT RUN |
| Bluetooth | Logi Options+ | | | | 0 | 0 | | NOT RUN |
| Bluetooth | OpenLogi | | | | 0 | 0 | | NOT RUN |
| Logi Bolt | Driver-free | N/A | | | 0 | 0 | | NOT RUN |
| Logi Bolt | Logi Options+ | | | | 0 | 0 | | NOT RUN |
| Logi Bolt | OpenLogi | | | | 0 | 0 | | NOT RUN |

**Total deliberate alternating physical scroll events**: `0` (required >= 1,000 across qualified cells)

## Gate B — Performance, Soak & Accessibility

- **Release callback latency** (`n = ...`): `p50 = ... ms`, `p95 = ... ms` (target `< 1 ms`), `p99 = ... ms`
- **Idle CPU (10 min average, method: `ps`)**: `... %` (target `<= 0.5%`)
- **1-hour mixed soak RSS**: baseline `... MiB`, peak `... MiB`, end `... MiB`
- **VoiceOver & keyboard navigation audit**: `PASS / FAIL / NOT RUN`
- **Immediate Disable & Quit restoration**: `PASS / FAIL / NOT RUN`

## Disposition

- **Gate Status**: `HOLD` (pending physical evidence)
- **Deviations / Limitations**: `<list any unsupported cells or anomalies>`
- **Maintainer Signoff**: `<pending>`
