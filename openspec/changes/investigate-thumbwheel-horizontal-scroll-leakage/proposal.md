## Why

[Issue #1](https://github.com/AllAloud/wheelsee/issues/1) records occasional underlying horizontal document movement during selected thumbwheel zoom. No exact physical leaking event or root cause is established. The 0.2.0 scope also includes intermittent vertical scroll stalls/wrong target, delayed thumbwheel zoom during or immediately after natural vertical momentum, and mandatory permission recovery after an ad-hoc app update. The previous Options+ vertical target/focus problem occurred independently of WheelSee; do not conflate them. Preserve the product's narrow native zoom scope and ADR 0003 input isolation.

## What Changes

- Establish a reproducible attended test in a synthetic overflow view, measuring logical document offset independently of native zoom viewport panning.
- Add deterministic synthetic sequence tests and bounded, opt-in local aggregate attribution/routing evidence; identify whether original, copied, unrelated or downstream driver events explain the displacement.
- Fix deterministic gesture-generation and stale-report defects; qualify the explicit fresh thumbwheel begin after earlier same-device vertical activity, while preserving genuine momentum and all later or ambiguous vertical activity.
- Implement only the smallest evidenced correction to a positively attributable stream, with existing fail-open and unrelated-input contracts intact. If evidence cannot distinguish the source safely, document the limitation and retain behavior.
- Independently check current-process AX, CoreGraphics listening and IOHID listening access, separate raw monitor readiness from grants and missing devices, and provide accessible explicit repair/recheck without automatically resetting permission databases.
- Add aggregate-only opt-in pointer-deviation diagnostics for fresh vertical events to distinguish possible driver coordinate mismatch from intentional gesture latching; and separately add the owner-requested off-by-default experimental Logitech location-only compatibility trial, never retargeting unrelated/ambiguous events.
- Qualify changes on supported hardware and relevant driver configurations before any release. No new release, default calibration policy, permissions or driver configuration in this proposal.

## Capabilities

### New Capabilities
- `wheelsee-scroll-isolation`: evidence-driven isolation of selected thumbwheel zoom from application horizontal scrolling while preserving other input.
- `wheelsee-vertical-target-compatibility`: explicitly opt-in, independently controlled, narrowly attributed fresh vertical location correction trial.

### Modified Capabilities
The active native-thumbwheel-zoom change is amended only to recognize an independent experimental vertical route when explicitly enabled; all default and unrelated-input isolation contracts remain.

## Impact

Potentially `ScrollEventTap`, `ZoomClassifierEngine`, `HIDPPThumbWheel` correlation, core/macOS tests, synthetic probe and qualification docs. Adds a backward-compatible off-by-default local preference, not a change to calibration format or requested permission classes. Hardware verification pending; cannot be replaced with CI simulation.
