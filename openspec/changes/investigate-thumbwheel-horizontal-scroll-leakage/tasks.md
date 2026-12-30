## 1. Reproduction and attribution
- [ ] 1.1 Confirm reported app, wheel, driver, transport, calibration mode and exact symptom with the owner; obtain approval for attended tests.
- [ ] 1.2 Build synthetic scroll view with logical x/y offset and native zoom/pointer separation; perform baseline driver-on/off, enabled/disabled/quit and vertical momentum comparison.
- [ ] 1.3 Add narrowly opt-in bounded local aggregate ingress/classifier/final routing diagnostics, preserve hot path and privacy, obtain actual baseline failure/route counts.
- [ ] 1.4 Reproduce exact suspect event sequence in deterministic tests; distinguish intentional passthrough, accepted-event field leakage, later driver delivery or apparent zoom pan. HOLD if unsupported.

## 2. Minimal Correction (conditional on evidence)
- [ ] 2.1 Select smallest responsible source change with exact attribution and safety rationale, preserving existing native zoom, calibration and unrelated input.
- [ ] 2.2 Add classifier and CGEvent tap route tests with all phase/axis/delta variants, fractional carry, duplication/overlap, momentum, ambiguous/expired evidence, failure, disable/permission/reconnect and generation races. Verify outputs and original metadata.
- [ ] 2.3 Verify no unbounded diagnostic storage or callback work, no new permission, dependency or driver configuration.

## 3. Qualification
- [ ] 3.1 Swift core/macOS CI/build tests, strict OpenSpec and existing latency/resource guard; compare against exact baseline.
- [ ] 3.2 Attended supported hardware baseline/retest using the design counting plan, include normal vertical and horizontal scroll with trackpad/other device, post-momentum and disable/re-enable. Preserve and restore configuration.
- [ ] 3.3 Record immutable revision and actual hardware/OS/driver/transport, measured offsets/counters, sample counts and remaining limits. Update issue with disposition, no close or release claims without verified results and maintainer acceptance.

## 4. 0.2.0 reliability extension
- [ ] 4.1 Reproduce stale report/zero begin and earlier-vertical-veto regressions with deterministic old-policy witnesses; verify corrected bounded gesture generation and non-momentum begin admission.
- [ ] 4.2 Verify exact unchanged original object for vertical/mixed/momentum (including end envelopes), copy metadata, and successful/failing route counts in native Swift tests. No synthetic cancellation.
- [ ] 4.3 Run owned fixture hardware matrix (two panes, boundary momentum, pointer-over-target mismatch, selected horizontal leakage) and report actual native zoom/offsets independently of post counts.
- [ ] 4.4 Independent review of all three symptom dispositions and same-workload release results; HOLD if unknown, ambiguous or hardware evidence missing. No 0.2.0 release authorization implied.
