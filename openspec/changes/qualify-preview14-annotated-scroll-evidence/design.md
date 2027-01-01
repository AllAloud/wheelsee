# Preview 14 research design

## Actual evidence and limits
Preview 13, exact runtime d941217, physically reported still leaking with
macOS 27.2.1 / Options+ 3.10.1050079 and calibrated USB receiver HID++
correlation. Saved vertical compatibility is enabled; independent Bluetooth
profile absent as expected. No route aggregates were available from the
incident: they exist only in memory.

Apple describes [session taps](https://developer.apple.com/documentation/coregraphics/cgeventtaplocation/cgsessioneventtap)
and [annotated-session taps](https://developer.apple.com/documentation/coregraphics/cgeventtaplocation)
as different points in the event pipeline; [tail placement](https://developer.apple.com/documentation/coregraphics/cgeventtapplacement/tailappendeventtap)
follows the pre-existing taps at that location, not all possible future taps.
Keep active head/session interception unchanged. An additional listen-only
tail/annotated tap observes public axis-presence, phase class and verified
driver source-PID equality only in the explicit 45-second diagnostic session.
Neither source nor timing proves selected identity. No event pairs, IDs,
raw deltas, mouse locations, target recipient, flags, keys, private backing
data, event history or content retained by this second observer. Existing
bounded primary counters stay the same and cease at the same deadline.
Disable, quit, lifecycle, permission and verified driver changes terminate
the observation; a secondary interruption never changes active routing.

The two-pane owned offline fixture resets to center, counts horizontal or
vertical document movement independently of native viewport panning, and
separates wheel callback axis presence. No source-level event identity is
available from the browser; compare aggregate observations, never infer
one-to-one matching from counts. Positive control: WheelSee disabled, center
reset, ordinary horizontal wheel. Negative control: no input, stable
offsets. Actual physical diagnosis is still pending.

## Discriminating remedies — not implemented
1. If horizontal originals have direct/synthetic overlap, inspect the exact
   physical route. Current code fails open to avoid duplicate Zoom. Only
   a separately demonstrated reliable per-physical-event identity could
   authorize consuming that selected duplicate without emitting again.
   Existing public CGEvent has no established common raw/HID++ identity.
   Same direction, time, PID, report budget and sender ID alone are not
   proof of duplicate; tests retain fail-open on those. Any candidate
   must show accepted original + one proven duplicate produces one Zoom
   and no horizontal delivery, while independent successive rotations
   and unselected/unknown/mixed/momentum input remain identical.
2. Budget exhaustion/concurrent vertical/no match may account for leaked
   originals. Do not extend windows or budgets without actual evidence.
3. A neutralized copy can pass public readback yet retain private backing
   horizontal displacement. If the backing probe and late public axis
   counts disagree, inspect an independently created neutral phase
   envelope **in an owned fixture**, not global modification. Prove exact
   gesture and metadata equivalence before any new route; no backing writes
   or phase removal admitted now.
4. If primary horizontal return is clean but late source-horizontal counts
   or owned offset still change, investigate later transformation/bypass;
   the late count is driver-level, not proof of re-injection. No event
   suppression is added at the late tap.
5. For vertical wrong target, Apple documents [phase](https://developer.apple.com/documentation/appkit/nsevent/phase-swift.property)
   and [momentum](https://developer.apple.com/documentation/appkit/nsevent/momentumphase)
   view latching. Compare fresh phase-none/begin to continuation/momentum
   in owned distinct panes, ordinary zoom on/off, existing geometry and
   same-window candidate/reject counters. Existing private same-window
   trial expires at five minutes and cannot repair a wrong assigned window
   or a latched subview: do not retarget unknown windows/momentum, synthesize
   cancellation or change the existing trial. Geometry and source proof
   remain prerequisites. Secondary callback never reads coordinates.

Preview 13 already permits a short user-managed diagnostic: menu bar
WheelSee → Setup Guide & Session Diagnostics → Start scroll isolation test,
use the mouse normally until symptom, then Stop test and show counts.
Only aggregate summary is needed. No demand for a long repeat protocol.
