## Why

macOS supports native screen magnification with a scroll gesture and modifier key. A horizontal thumbwheel can remove the need to hold the modifier for people who zoom frequently. Existing general-purpose drivers and application zoom tools do not establish this specific standalone free experience. The research identifies a plausible native Zoom event route, not hardware proof.

## What Changes

- Create a minimal native Swift macOS menu-bar app with a testable independent core and isolated macOS adapters.
- Qualify actual native screen zoom and safe device identity first on MX Master 4. Support the existing driver-free, Logi Options+ and OpenLogi configurations only after physical verification, without taking exclusive control of the mouse.
- Transform only selected and calibrated physical thumbwheel events into continuous native screen zoom; preserve all other events.
- Accessible enable/disable and status, selected device, direction, sensitivity, optional launch at login, clear permission onboarding and recovery.
- Establish deterministic test fixtures, hosted macOS compile/unit gates, performance/physical qualification, reproducible packaging and provenance notices.
- Unsupported or unverified input/OS/driver paths SHALL fail open. No app-level pinch, overlay magnifier, fake modifier, broad remapping or platform expansion.

## Capabilities

### New Capabilities

- `native-thumbwheel-zoom`: native zoom, precision, device attribution, input isolation, opt-in, recovery and accessible configuration.
- `wheelsee-release-qualification`: engineering, provenance, physical test evidence, performance and honest distribution/compatibility gates.

### Modified Capabilities

None; first implementation.

## Impact

New SwiftPM core, macOS app bundle/platform adapters, test fixtures, build and packaging scripts, macOS CI, and qualification evidence. No external runtime packages, no network service, no third-party driver installation, no data collection. Selected native event and identity APIs may be private: feasibility is mandatory before implementation commitment. See [architecture](../../../docs/architecture.md), [source admission](../../../docs/research/source-admission.md), [hardware plan](../../../docs/qualification/hardware-test-plan.md) and ADRs. Product status remains pre-release until all blocking gates pass. Release tagging/publishing requires separate maintainer authorization.
