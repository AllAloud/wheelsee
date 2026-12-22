## 1. Foundation and provenance

- [ ] 1.1 Read project docs, ADRs and reviewed source-admission ledger; verify exact relevant source/license revisions before reuse. Record selected independent or admitted implementation approach. Keep original notices and no restricted dependencies.
- [ ] 1.2 Pin Swift/Xcode and baseline deployment target after inspecting target Mac; establish minimal SwiftPM core + app bundle, stable bundle ID and reproducible build/test commands. No production feature claim yet.
- [ ] 1.3 Establish hosted macOS build and core test jobs (least privilege, no real input/credentials) and strict OpenSpec validation. Record exact commands and runner OS/toolchain.

## 2. Mandatory real-device feasibility gate (before polished UI)

- [ ] 2.1 Create attended listen-only scroll diagnostic and controlled bounded native zoom probe. No keyboard capture, persistent raw logs or hidden changes. Document stop and restoration procedure.
- [ ] 2.2 Demonstrate native full-screen zoom in/out from the proposed event mechanism, without modifier injection, preserving fine/fast movements, sign and reversal. Record observed physical result, native Zoom settings prerequisites and output construction/field order.
- [ ] 2.3 Validate actual MX Master 4 device attribution for Bluetooth and Logi Bolt, compare driver-free/Options+/OpenLogi separately, including driver-generated horizontal scroll, competing mice and trackpads. If attribution is ambiguous, prove fail-open. For missing cells record NOT RUN/HOLD; no unsupported shortcut to solve it.
- [ ] 2.4 Produce dated feasibility receipt naming commit, macOS build, driver versions, transport and direct evidence. Obtain maintainer review of unresolved mandatory cells before broad development; do not declare feasible based on event construction alone.

## 3. Core input and output implementation

- [ ] 3.1 Implement pure typed input classification, positive selected-device identity and deterministic normalization with one authoritative delta unit; preserve precision, direction and sensitivity; reject ambiguous/mixed input.
- [ ] 3.2 Implement nonexclusive device discovery/cache and qualified provenance-safe attribution with expiry, collision handling and invalidation. No device-name/PID/last-active-only attribution.
- [ ] 3.3 Implement minimal active scroll-only session tap, run loop, permissions checks and safe recovery. Exclude ordinary scroll, trackpad phase/momentum, modifier-transformed scroll and own synthetic events; no keyboard tap.
- [ ] 3.4 Isolate qualified native zoom adapter and origin marker; construct/post only under qualified state. Guard failure, stop/disarm, pass original when construction/handoff is not possible; no app zoom/keyboard fallback.
- [ ] 3.5 Add deterministic tests including at least 10,000 mixed event classifications, both directions, zero/fractional deltas, malformed/mixed/stale identity, loop and failure cases, permission/lifecycle state. Assert zero unintended captures and unchanged non-target events.
- [ ] 3.6 Run reproducible macOS build/tests, inspect dependencies and code for permissions, provenance, resource bounds and failure behavior. Record output.

## 4. Accessible app and lifecycle

- [ ] 4.1 Create small accessible menu-bar UI with status, explicit enable/disable, quit, device selection, calibration, direction and sensitivity controls. Test VoiceOver and keyboard navigation.
- [ ] 4.2 Guide user to native Zoom settings and horizontal-scroll driver mapping without changing settings automatically. Request only required permissions; fail open if revoked or unavailable.
- [ ] 4.3 Persist minimal local config, optional launch at login, bounded tap recovery, reconnect/sleep/wake/driver-change invalidation. Verify immediate disable and safe restart. No telemetry, account, network or persistent input traces.

## 5. Independent hardware and performance qualification

- [ ] 5.1 Run complete supported-device matrix in docs/qualification/hardware-test-plan.md on actual MX Master 4: Bluetooth and Bolt, driver-free, Options+ and OpenLogi separately. Record PASS/FAIL/NOT RUN for each; support narrowing needs explicit maintainer decision.
- [ ] 5.2 Verify native full-screen Zoom, fine/rapid/reversal movement, natural scrolling, common apps, displays as available; preserve main-wheel, trackpad, other mouse, native modifier+scroll and mixed input. Perform at least 1,000 alternating deliberate events across qualified matrix, log counts and zero unintended captures.
- [ ] 5.3 Validate disabled/unavailable state, permission revocation, device/driver reconnect, sleep/wake, crash/quit recovery and no stuck modifier or input. Record manual accessible controls signoff.
- [ ] 5.4 Measure release callback p50/p95/p99 (p95 <1 ms target), idle CPU <=0.5% over 10 min target, and 1h mixed soak with baseline/peak/end RSS and bounded queue. Record workload, tool, build and failures; compare subjective responsiveness to native physical gesture.
- [ ] 5.5 Review qualification independently; resolve concrete bugs and all blocking failures or obtain explicit owner scope decision. Do not mark unsupported or unrun cells passed.

## 6. Packaging, documentation and handoff

- [ ] 6.1 Build reproducible minimal .app with stable ID, correct entitlements/permissions and no embedded private information; test local installation, disable/uninstall and clean user configuration. Document development/ad hoc vs Developer ID signed and notarized release; do not bypass security or publish without approval.
- [ ] 6.2 Audit source notices, imported code, zero runtime third-party dependencies, assets, privacy, supported-device matrix and exact claims; update README with honest installation and troubleshooting instructions based on actual evidence.
- [ ] 6.3 Run final macOS CI/build/test and strict OpenSpec validation on immutable candidate; produce receipt with commands, artifacts, commit, manual signoff and outstanding limitations. Confirm every mandatory gate before requesting maintainer release approval. Do not tag/publish/archive automatically.
