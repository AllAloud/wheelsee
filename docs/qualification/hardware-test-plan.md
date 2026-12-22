# Physical device qualification (planned)

**No physical device results are recorded yet.** Automated tests cannot establish that macOS actually magnifies the screen or that a particular driver preserves identity.

## Safety

Attended, explicitly authorized sessions only. Keep existing input and native zoom controls available. Show a reliable stop/quit path before any interception. Begin with a listen-only diagnostic restricted to scroll and anonymized device attribution. Do not record raw keyboard input or personal UI contents. Never change driver settings, OS permissions or zoom preferences silently; guide the tester. Use small reversible zoom movements; restore initial scale with native user controls. If regular input is affected, stop and pass through. Do not execute physical tests on hosted CI.

## Matrix

- MX Master 4: Bluetooth and Logi Bolt, each with no vendor driver, Options+ and OpenLogi (individually, not competing drivers simultaneously); record exact software versions and horizontal scroll mapping. Test all intended combinations or explicitly hold unsupported/unavailable cells. No claimed compatibility based on a substitute mouse.
- Built-in trackpad and at least one other pointing device; MX4 main wheel, native modifier+vertical wheel, trackpad horizontal and momentum gestures, Shift-derived horizontal scroll; alternate and overlap sources.
- Native full-screen Accessibility Zoom, natural scrolling both directions, slow/fine input, fast rolls, repeated reversals, focus/cursor behavior, ordinary applications and external display if available. Other native zoom modes only if separately qualified.
- Disabled, no permission, permission revoked, app restart, driver restart/config change, device reconnect, sleep/wake, multiple displays/clamshell if available. Confirm nothing is swallowed while unqualified.

## Acceptance and evidence

For each qualified combination provide macOS version/build, Mac architecture/model, mouse model, transport, driver/version/config, app commit, results, unavailable cases and failure notes. Every supported cell must demonstrate actual visible native zoom both directions and precise repeated control. Perform at least 1,000 alternating deliberate scroll events across the qualified matrix (record per-cell count), including simultaneous mixed inputs; zero unintended captures or stuck input. Synthetic deterministic suite shall replay at least 10,000 mixed classifications with zero unexpected interceptions and no recursive events. Test partial failure and permission revocation.

Measure p50/p95/p99 callback duration on release build, p95 target <1 ms; idle CPU target <=0.5% over 10 min; mixed 1h soak with bounded queue and stable memory after warm-up, recording baseline/peak/end and measurement method. Compare user-observed responsiveness with physical modifier+scroll, not marketing claims. Record deviations and owner decision; any erroneous capture, native zoom failure on claimed setup, or unhandled recovery is a release blocker.

Store anonymized summarized results and immutable evidence references under docs/qualification/. Keep personal data, serials, screenshots and raw input traces local; disclose only consented redacted evidence. Use status PASS, FAIL, or NOT RUN per cell. CI verifies pure core and macOS builds; actual device results require separate manual receipt.
