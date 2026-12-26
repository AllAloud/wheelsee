# WheelSee 0.1.0 release disposition

December 26, 2026. Runtime baseline: `82f7891c860c80a67da7106e9e44039c0b96a0ff`.
The accompanying release packaging changes do not change runtime source or dependencies.

- [Dual-architecture CI 51793095951](https://github.com/AllAloud/wheelsee/actions/runs/51793095951): 35 tests on each architecture, passed.
- [Preview 51793098862](https://github.com/AllAloud/wheelsee/actions/runs/51793098862): both architecture packages passed, native iconutil round-trip verified ten representations and transparent corners, signatures and ZIP checksums verified. ARM runner allocation timed out twice before the successful attempt; not a test failure.
- Owner Dec 25: after reinstall, closing and reopening preserved the enabled state and zoom worked. Owner isolated the incorrect vertical scrolling to Options+ with macOS magnification; behavior persisted while WheelSee was quit and resolved when the Logitech agent was unloaded. See design for limitations of this observation.
- Owner Dec 26: reported WheelSee working fine, confirmed the scroll issue unrelated, and authorized 0.1.0 release with DMG rather than ZIP distribution. Updater deferred to the next version. This is acceptance of the practical release scope, not an assertion that all formal manual checks were completed.
- Supported evidence is limited to MX Master 4 via Logi Bolt on the owner's Apple Silicon Mac, with and without Options+. Bluetooth, other mice, OpenLogi, physical Intel operation, formal keyboard/VoiceOver audit, permission-driven restart, cold-reboot verification, 1,000 counted physical mixed events, and formal long-window resource measurements are not newly verified. Existing observations are in the December 22 and 23 receipts; unchecked historical tasks remain open and may not be represented as passed. No additional mouse or Apple subscription is required for this narrowly scoped first release.
- Final tagged DMG builds must independently pass packaging and checksum verification before publishing. The build number and archive digests can differ from the runtime preview. No OpenSpec archival while manual evidence is incomplete.
- Applications remain ad-hoc signed and not Apple-notarized. macOS may require reauthorization after updates; no bypass of Gatekeeper or privacy controls is attempted.
