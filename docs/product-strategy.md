# WheelSee product strategy

## Why

The built-in macOS screen magnifier supports scrolling with a keyboard modifier. For someone who magnifies constantly, holding that modifier is unnecessary friction when a mouse already has a second wheel. WheelSee should be an unobtrusive utility that makes zooming feel like an original mouse capability.

**Promise:** Zoom your Mac with a turn of your thumb. Make one deliberately small feature excellent before expanding.

## Audience and positioning

Primary: low-vision macOS users who rely on native Accessibility Zoom and have a compatible horizontal wheel. Secondary: anyone who prefers one-handed full-screen magnification. The user keeps their current mouse driver, desktop behavior and native Zoom preferences. WheelSee belongs to AllAloud but has a standalone identity; it is not a screen reader or an AllAloud runtime dependency.

## 0.1 scope

- Selected-device thumbwheel to continuous native system zoom.
- Positive identification, explicit activation/calibration and accessible status.
- Enable/disable, direction and sensitivity, optional start at login.
- Qualify MX Master 4 over Logi Bolt with and without Options+. Bluetooth is optional, and OpenLogi and other mouse models are not first-release blockers. Verify actual combinations, publish the support matrix and leave untested configurations unclaimed.
- Local, offline, no account, no ads, no paid dependency. MIT; GitHub release distribution after qualification.

Out of scope: arbitrary button/key remapping; ordinary vertical wheel control; app-level pinch or Command +/-; own magnifier/overlay; keyboard shortcut replacement; smooth-scrolling engine; proprietary driver or exclusive HID++ control; Windows/Linux; analytics; automatic updates; domain/website; broad marketing campaign. Additional devices only after independent compatibility evidence.

## Success

Success is native zoom that is as intuitively controllable as physical modifier+scroll, no errant input interception, predictable recovery and a small resource footprint. Measure the evidence defined in the change, not speculative claims. A minimal working probe is more valuable than a polished but unqualified UI.

## Release strategy

Initially source and transparent planning, followed by hardware-qualified GitHub releases with separate Apple Silicon and Intel archives and SHA-256 checksums. The owner accepts free ad-hoc-signed, unnotarized distribution for 0.1.0 without a paid Apple Developer account. Document Gatekeeper limitations and source-build instructions. Optional Developer ID signing and notarization may be added later. Never advise disabling macOS security globally. App Store is not a target because the candidate native event mechanism is private. A short, accessible README and optional demonstration are sufficient. Any public outreach must be individually approved; no automated promotional comments.
