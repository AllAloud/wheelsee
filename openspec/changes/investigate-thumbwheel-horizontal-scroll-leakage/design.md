## Context and source findings

Current baseline `61e048beb9be0d07285ebb9b64048c3d1090992f`: `ScrollEventTap.handleTapEvent` returns original unchanged for safety exclusions, inactive/stale generation, emit failure, or unsuccessful phase-copy construction. On successful classified emission or fractional carry it consumes phaseless events, or returns a phase-preserving copy for sender-0 continuous phase 1/2/4 with line/point/fixed axis2 fields zeroed and read back. `ZoomClassifierEngine.classify` excludes modifiers, all momentum, mixed axes, unverified phase and ambiguous correlation; HID++ default active/drain windows are 120/65 ms and other-device silence 50 ms. Direct/synthetic overlap intentionally fails open to avoid duplicate zoom. `WheelSeeController` exposes last horizontal passthrough reason but classifier counters do not alone prove OS egress. Existing phase-copy test covers an ordinary case, not a full physical gesture.

## Decisions

1. **Measure before fix.** Use attended synthetic scroll viewport with known initial content offset and native magnification mode. Keep pointer stationary away from edges; record logical x offset separately from apparent macOS screen panning and zoom. Compare enabled/disabled/quit, same physical mouse and direction, driver configurations already available under owner approval. No driver modification or permission reset. Repeat slow detents, quick flicks, reversals, full gesture start/end, and post-vertical momentum. Only then add other-device concurrency, trackpad, modifiers, sleep/reconnect/permission loss.
2. **Correlate evidence, not identities by assumption.** Add bounded opt-in counters/reason buckets for ingress, classification, final return original/consumed/zero-copy, emit status, and neutralization failures, plus coarse relative monotonic timing/phase/axis-presence bins if necessary. Instrument a synthetic sink's own scroll events/offset, not another app's content. Do not persist raw input, location, key flags streams, serials, PID, full HID IDs, screenshots or document content. No diagnostic writes, allocation-heavy recording, extra tap or process scanning on callback hot path. Any temporary secondary listen-only diagnostic tap requires explicit attended approval and must be stopped/restored; aggregate records cannot disambiguate every external driver path. Derive redacted deterministic fixtures independently. No telemetry.
3. **Decision tree.** If positively attributed original leaks via application of known valid phase-copy fields, correct that specific construction and prove output fields and metadata. If passthrough is measured, identify exact branch: genuine ambiguity remains passthrough; only safely corroborated selected-device duplicate or phase tail may be examined for suppression, with event-specific identity, bounded gesture evidence, sign and budget limits and no extra zoom. Never swallow momentum by phase/PID alone, increase global windows blindly, or infer ownership from last active mouse. If distinct driver event arrives after the tap, compare supported public routes without invasive intercept or driver modification. If offset unchanged despite perceived panning, report native magnification behavior, not a leak. If no safe attribution, HOLD runtime change and document.
4. **Atomic routing.** Maintain current tap generation and stop/emit guarantees. A failed zoom post must not cause an event to be swallowed; preserve the original on ambiguity or rollback. Zero-copy success must preserve needed phase metadata without horizontal displacement. No duplicate emission or suppression of unrelated input. Same calibration identity revalidation and permission fail-open.
5. **Evidence gates.** Add synthetic sequences for phase 1/2/4, all horizontal delta fields, fractional carry, mixed axes, true momentum, modifiers, direct/synthetic overlap, out-of-order/expired HID evidence, sign/budget mismatch, zero-phase, emit failure and stop/restart. Verify both final returned event identity and delivered zoom count/amount. Run core and real macOS Swift tests, strict OpenSpec, latency/resource guard, then attended target hardware. At least 100 selected zoom gestures per supported configuration in each direction aggregated across slow/fast and reversal, plus at least 100 ordinary non-target interactions with actual offset and no lost scroll; count and disclose ambiguous fail-open cases separately. Measure p95 callback latency versus same-version baseline, no added unbounded work. Report original observed failure rate, final exact rate and limitations; don't claim all mice or macOS versions.

## Risks / trade-offs

Protecting unrelated scrolling is higher priority than suppressing an unidentifiable event. A driver-emitted duplicate may have insufficient source identity. Extending time windows or treating synthetic PID as authority could suppress unrelated trackpad or external input. Physical results cannot be inferred from synthetic Swift tests. No implementation, release or owner Mac access until the relevant later work is authorized.

## 0.2.0 engineering follow-up: three symptoms, distinct evidence

- **Horizontal application movement:** initial and end frames can be missed by the 50 ms raw vertical veto, stale rotation budgets can survive a zero-delta new begin, delayed/duplicate HID++ frames can refill or reopen earlier state. These are reproducible policy defects, not proof that they caused every observed physical leak. Keep other fail-open paths: overlap without exact duplicate identity, expired or sign-mismatched reports, unknown PID/sender, mixed axes, genuine momentum, copy/emit failure. No blanket suppression.
- **Vertical wrong target/stall:** existing private event source has suppression interval 0, and permits all three local event classes in both suppression states. Native zoom output is marked, phaseless, not addressed to a particular application, and uses the already attended-qualified post destination. Ordinary vertical/mixed events return the original object, never a replacement. Add the same unconditional boundary guarantee for momentum (including zero-delta end envelope). Apple's [momentumPhase](https://developer.apple.com/documentation/appkit/nsevent/momentumphase) and [Handling Trackpad Events](https://developer.apple.com/library/archive/documentation/Cocoa/Conceptual/EventOverview/HandlingTouchEvents/HandlingTouchEvents.html) describe view attachment during momentum. Driver/WindowServer target latching with magnification remains a plausible explanation; it previously occurred while WheelSee was quit and resolved with Options+ unloaded. Phase-preserving zero-copy could interact with downstream gesture routing; no evidence yet justifies dropping all phases, retargeting or synthesizing release/cancel events. Readback checks retain phase, sender, source, flags, timestamp and location, fail open if a copy cannot preserve them. Do not change driver settings or permissions.
- **Post-vertical thumbwheel delay:** a *different*, newly begun, nonzero 0x2150 gesture with fresh matching Options+ source and pure horizontal begin can follow the last earlier vertical raw sample even inside the old silence window. After the matching begin only its admitted change frames may use this exception, provided no later vertical observation appears and the existing report age, direction, frame budget, receiver uniqueness and other-device veto all pass. A mere change without a known beginning, zero new rotation, stale/out-of-order reports, momentum-marked input and later vertical activity cannot use this path. Reset evidence at calibration and lifecycle boundaries. This only removes a deterministic short classifier veto; if Options+ fails to emit a fresh pure horizontal CG event or native zoom delivery is deferred by macOS, it cannot solve the physical seconds-long delay. Never cancel authentic momentum, synthesize movement or bypass uncertain attribution.

Opt-in diagnostics are fixed aggregate counters, scoped to the current running tap, no raw input, no personal data, no durable recording or extra listeners. Begin/stop via existing session diagnostics. Record actual pass-through/consumed/zero-copy/emit failure/copy failure and reason counts alongside the independent owned overflow fixture. Report mismatched physical observations as open, not as successful hardware tests. The Apple [event source suppression controls](https://developer.apple.com/documentation/coregraphics/cgeventsource/localeventssuppressioninterval) apply only to WheelSee's private source and do not prove system zoom delivery.

### Permission recovery after update (mandatory 0.2.0)

Owner installed the reviewed preview in Applications; Accessibility renewal appeared, but Input Monitoring did not, and the app worked only after manually correcting the latter. The previous app queried only `CGPreflightListenEventAccess`, started IOHIDManager unconditionally (the Apple SDK hidsystem/IOHIDLib.h documents implicit authorization requests when opening ungranted devices), and put the Input Monitoring action below the main controls. The application's current ad-hoc designated requirement is a specific CDHash, not a stable Developer ID identity. Bundle identity alone does not guarantee TCC continuity on updates. See [Apple signing guidance](https://developer.apple.com/documentation/xcode/creating-distribution-signed-code-for-the-mac/) and [Apple WWDC privacy API guidance](https://developer.apple.com/videos/play/wwdc2019/701/).

Check `AXIsProcessTrusted`, `CGPreflightListenEventAccess`, and public `IOHIDCheckAccess(kIOHIDRequestTypeListenEvent)` independently. Require both listening checks for correlation, not for qualified direct-sender use. Separately require an opened live raw observation route before correlated activation. When granted but unavailable, distinguish that condition from denied permission or a disconnected device. Stop input observation on revoked access; do not open raw HID on denied/unknown access (including on startup). Allow one noninteractive monitor start per grant/health/topology episode and a user-initiated recheck; no repeated request or open loop after failure. Invalidate stale raw evidence and correlated calibration state, preserve stored calibration/intent, require fresh rebind. Do not persist permission booleans.

Launch a small accessible recovery window once if previously enabled and requiring repair; existing calibration-restart flow takes precedence. Main menu presents missing permissions prominently. Explicit buttons request only the selected permission via supported API and open correct System Settings; if already granted but unconfirmed for this process, user may toggle/remove/re-add the current app manually and relaunch when requested. Recheck on grant/return, without recalibration when previously admitted profile remains valid. Do not use tccutil reset, TCC database access, hidden preferences, automated Settings UI or weaker identity requirements. Developer ID is optional and not purchased; even stable signing is not proof a future OS will preserve permissions.

### Actual vertical wrong target report and coordinate hypothesis

Owner observed a fresh vertical wheel scroll in Codex: while full-screen magnified, pointer visibly over the main panel well away from left sidebar, yet sidebar scrolled; zooming out restored proper routing. Previous Options+ mis-target also occurred with WheelSee quit. This suggests driver/OS coordinate mapping or application gesture target latching, but source is not demonstrated. Apple [CGEvent location](https://developer.apple.com/documentation/coregraphics/cgevent/location), [unflipped location](https://developer.apple.com/documentation/coregraphics/cgevent/unflippedlocation), and [NSEvent.mouseLocation](https://developer.apple.com/documentation/appkit/nsevent/mouselocation) distinguish event coordinates from current pointer and document compatible unflipped AppKit coordinates with one-point origin discrepancy. The location setter is public, but does not promise that modifying a wheel event corrects downstream OS/browser hit testing or momentum attachment. No guessed scale, display transform, warp, retarget or re-post is allowed.

During opt-in routing diagnostics only, sample pure, unmodified vertical events with no momentum and phase none/begin; compare `CGEvent.unflippedLocation` to `NSEvent.mouseLocation` on the main actor, one outstanding sample, at most ten per second, stale >20 ms discarded. Immediately bucket max axis deviation (≤16, 17–64, >64 points, stale/invalid) into verified Options+ PID vs other; retain no coordinates, PID, sequence or content. This is not exact simultaneous or causal target information. A large repeated deviation on *stationary pointer* with zoom on vs off and driver/trackpad controls is evidence for further investigation. If location is correct but the wrong pane receives the event, downstream latching/hit testing is plausible. Owner separately authorized an experimental, disabled-by-default location correction trial to obtain actual evidence. On each eligible event itself require two current pointer references agree and a measured discrepancy; no guessed transform. Genuine momentum, other sources, mixed input and uncertain coordinates remain untouched. The diagnostic itself never modifies events; the separately toggled trial only changes a copy’s location with all captured metadata verified. No physical success claim until owner confirms.

### Experimental independent Logitech vertical targeting route (owner-authorized)

The owner has already isolated Logitech as the cause; no need to repeat the quit experiment as an acceptance burden. The opt-in is default false in old/new profiles. It can operate when thumbwheel zoom is off; emergency disable/quit stops both. It reuses an explicitly selected, previously calibrated HID++ receiver identity, a unique currently connected matching Logitech device, both current access grants and live HID observation, and a freshly checked unique Options+ agent PID. No raw vertical evidence (maximum 25 ms, consumed at most once), concurrent other-device report, ambiguous receiver, modifier, horizontal/tertiary axis, positive nonselected sender or actual momentum/gesture change/end => original event unchanged. A pure driver phaseless/begin event qualifies only once. A same receiver may multiplex devices not separately exposed by the OS; this remains a limitation and unknown attribution must fail open.

For a qualifying vertical event, require its actual [CGEvent timestamp](https://developer.apple.com/documentation/coregraphics/cgeventtimestamp) to be positive, comparable to monotonic uptime and no more than 25 ms old, then create an in-memory generic CGEvent and take its Quartz point as a *candidate*, not assumed live: require its `unflippedLocation` to agree within 2 points with Apple-documented out-of-stream `NSEvent.mouseLocation`. Discard if query duration exceeds 2 ms, references invalid/disagree or actual event point differs by ≤16 points. Set location only on an event copy using public CoreGraphics, verify line/point/fixed axes, flags, timestamp, origin, source, sender, type, scope and phase by full readback; fail open on any mismatch. No event posting, pointer movement, phase cancellation, application coordinate mapping or extra input capture. Keep gesture continuation unchanged. The system may attach scroll to a view at beginning or before this tap; modifying a session-tap event location cannot promise to dislodge such a target. No stable public magnification-factor/focus target API has been established, so the feature gates on a measured coordinate discrepancy rather than claiming it detects when Zoom is active. The experimental label and opt-in make this limitation explicit. User can instantly revert it independently without losing horizontal wheel zoom. No automatic enabling or publication.

### Geometry-first refinement (owner-approved)

Public pointer references may agree in the physical display coordinate space
while the visible content is elsewhere. RectZones PR27 is evidence for the
viewport equation, not scroll routing. For the default-off independent trial,
use UAZoomEnabled plus explicit full-screen style (read-only numeric
closeViewZoomMode=0, pending local validation), one active non-mirrored main
display, two stable geometry and pointer samples from an optional read-only
dynamic getter on a serial background queue. No timer and no WindowServer
query on the tap. Match the exact consumed raw sample, only accept a result
completed within 8 ms and an event/sample ≤25 ms old. Require pointer
corroboration, physical event coordinate within 2 points, valid finite
viewport and >16 point displacement to one logical target. The previous
public-discrepancy-only correction is replaced, not combined. If the raw
report and event arrive before a completed reading, pass through without
waiting; measure admission rates in physical testing. No setter, display
preference write, synthetic input, phase rewrite or double mapping. Unknown
style, split, PiP, multiple displays, unstable or unavailable geometry pass
unchanged. Actual event delivery remains a physical HOLD.

Settings relevance: show the optional trial only for a previously attended
Options+ HID++ profile with a unique connected relevant mouse, live monitoring
and verified agent, or if the owner previously opted in (retain disable and
permission recovery even while unavailable). Actual correction always
requires live per-event driver and raw-device evidence. No general user must
install Logitech software; general horizontal devices remain unchanged.
First-run independent vertical-only observation/calibration without an existing
Options+ profile is an open onboarding improvement, not claimed in this preview.

### Additional preview diagnostic isolation (2027-01-01)

Owner observed horizontal leakage on an earlier preview; build 12 has not
been installed/tested. Its existing positive phased Options+ path zeros the
three public axis-2 representations but passes the copied phase envelope.
The optional backing readback witness can report nonzero underlying X, unknown
or shared backing; it cannot prove downstream delivery or authorize writes.
Mixed/vertical, genuine momentum, unknown source, concurrent activity,
exhausted/expired HID++ evidence and unproven direct/synthetic overlap remain
original events. Zeroing a horizontal component of a mixed event is not
admissible merely from a verified driver PID, selected device, or nearby raw
thumbwheel report: two axes may be independently user-intended; mixed phase
and inaccessible backing cannot be safely reconciled. Do not split/repost,
drop phase envelopes or write private backing prior to attended evidence.

The existing broad reason histogram mixes ordinary vertical traffic with
horizontal-bearing originals. Add a bounded secondary histogram for originals
carrying horizontal displacement, and timeout/user-input tap disabling,
re-enable request and policy stop counters. Recover the opt-in aggregate
report before dropping the stopped tap on policy denial/emit failure/executable
replacement so diagnostics are not silently lost. Re-enable is a request,
not proof of uninterrupted input; events arriving outside a running tap are
not measured. No raw event, PID, timestamp, coordinates, history or new
listener retained. The controller's policy denial notification follows the
recorded result, not an early task racing diagnostic capture.

Separately fix a proven defensive overflow in normalized displacement:
even finite Double values can exceed Int64; clamp into ±500 before conversion
to Int32, preserve fractional carry and ordinary output. This prevents a
synthetic extreme input from crashing interception, but is not evidence this
caused the owner's actual leakage.
