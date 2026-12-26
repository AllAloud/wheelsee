# WheelSee 0.1.0 release disposition

December 26, 2026. Runtime baseline: `82f7891c860c80a67da7106e9e44039c0b96a0ff`.
The accompanying release packaging changes do not change runtime source or dependencies.

- [Dual-architecture CI 51793095951](https://github.com/AllAloud/wheelsee/actions/runs/51793095951): 35 tests on each architecture, passed.
- [Preview 51793098862](https://github.com/AllAloud/wheelsee/actions/runs/51793098862): both architecture packages passed, native iconutil round-trip verified ten representations and transparent corners, signatures and ZIP checksums verified. ARM runner allocation timed out twice before the successful attempt; not a test failure.
- Owner Dec 25: after reinstall, closing and reopening preserved the enabled state and zoom worked. Owner isolated the incorrect vertical scrolling to Options+ with macOS magnification; behavior persisted while WheelSee was quit and resolved when the Logitech agent was unloaded. See design for limitations of this observation.
- Owner Dec 26: reported WheelSee working fine, confirmed the scroll issue unrelated, and authorized 0.1.0 release with DMG rather than ZIP distribution. Updater deferred to the next version. This is acceptance of the practical release scope, not an assertion that all formal manual checks were completed.
- Supported evidence is limited to MX Master 4 via Logi Bolt on the owner's Apple Silicon Mac, with and without Options+. Bluetooth, other mice, OpenLogi, physical Intel operation, formal keyboard/VoiceOver audit, permission-driven restart, cold-reboot verification, 1,000 counted physical mixed events, and formal long-window resource measurements are not newly verified. Existing observations are in the December 22 and 23 receipts; unchecked historical tasks remain open and may not be represented as passed. No additional mouse or Apple subscription is required for this narrowly scoped first release.
- Final tagged DMG builds independently passed packaging and checksum verification before publication. The build number and archive digests can differ from the runtime preview. No OpenSpec archival while manual evidence is incomplete.
- Applications remain ad-hoc signed and not Apple-notarized. macOS may require reauthorization after updates; no bypass of Gatekeeper or privacy controls is attempted.

## Published release and Homebrew qualification

- [WheelSee 0.1.0](https://github.com/AllAloud/wheelsee/releases/tag/v0.1.0) published December 26, 2026 (17:04 UTC) from tag `v0.1.0`, peeled commit `e7092d29a3dd2e6638becaa2f78e6e12c2c32230`. The tag remains immutable.
- [Tagged release run 51976104461](https://github.com/AllAloud/wheelsee/actions/runs/51976104461) passed strict validation and both native architectures (35 tests each). Apple Silicon job `160709502374` succeeded after an initial runner-allocation cancellation; Intel job `160701925817` passed on the first attempt. Both verified native icon sizes and transparent corners, app code signature, read-only mounted DMG contents, Applications shortcut, bundle version and architecture. Published assets were independently downloaded and checked against `SHA256SUMS.txt`.
- `WheelSee-0.1.0-arm64.dmg`: `13e3b0babcb8439d7ca48270591ccf5631427dcdde79b055bc1bb89360eb5689`.
- `WheelSee-0.1.0-x86_64.dmg`: `c3a8cb2fbd01d9f1dc93d5fbfada946dbd4d7d3436e72762c57561ae20435969`.
- [Homebrew tap qualification 51979747216](https://github.com/AllAloud/homebrew-tap/actions/runs/51979747216) passed generation, checksums, install and uninstall on both macOS architectures (jobs `160724554227`, `160724553858`), followed by verified cask publication at `a32481f719d3e5be0c3db2fb230836308afc5467` in AllAloud/homebrew-tap. App launch, macOS permission prompts and hardware operation were not tested by the cask CI. The matching cask is publicly available via `brew install --cask allaloud/tap/wheelsee`.
- OpenSpec remains active: unexecuted physical and accessibility gates remain unmarked. Owner-approved narrow release scope does not retroactively qualify them. A reported thumbwheel delay during vertical momentum is deferred for investigation, without relaxing the fail-open input isolation.
