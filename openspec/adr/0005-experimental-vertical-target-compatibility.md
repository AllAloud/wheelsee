# ADR 0005 — Independent experimental Logitech vertical target compatibility

Status: Owner-approved trial, physical acceptance pending (2026-12-30).

The owner established Logitech Options+ as the cause of wrong-target scrolling while macOS Zoom is active. The original narrow horizontal-zoom isolation contract remains the default. A separate disabled-by-default setting may trial a location-only return copy for a fresh pure vertical event with positive selected receiver and driver attribution, current pointer reference agreement, and a meaningful coordinate mismatch. Do not rewrite deltas, phases, momentum, timestamps, flags or provenance; never repost, synthesize pointer movement, cancel genuine momentum or change driver/system settings. Existing emergency disable and quit end all interception. Independent horizontal disable leaves ordinary horizontal scrolling intact even if the vertical trial is explicitly on.

No public magnification-state/target-latch API has been established. The trial does not guess screen transforms or promise correction if the event point is already accurate or the target is latched before the session tap. Runtime defaults remain pass-through and the compatibility feature must be disclosed as experimental until actual dogfood evidence. Permission repair is user-mediated, not a reason to weaken privacy isolation or signing requirements. This ADR is a narrowly specified exception to ADR 0003's default non-target route; all uncertain and unrelated inputs remain unchanged.

## Owner-approved geometry-first refinement

The earlier public-reference mismatch model misses the case where both public
pointer coordinates describe the glass rather than the magnified desktop. The
MIT RectZones PR 27 validates a read-only private SkyLight center/factor query
for its own hit-testing; WheelSee may use a strictly bounded experimental
bridge, with proper notice and no setter. The public UAZoomEnabled gate must
indicate active magnification, explicit full-screen mode must be recognized,
and one non-mirrored active main display must be confirmed. Raw input triggers
one asynchronous geometry observation, never a polling loop or WindowServer
query on the scroll tap. Require consistent before/after geometry and stable
pointer, exact raw sample identity, time limits, valid viewport and fresh event;
otherwise forward the original. Apply mapped coordinates once, only if event
and sampled physical point agree and logical displacement is meaningful.
Do not retain a public-only guess or transform already mapped pointer events.
No claim of physical scroll routing until actual hardware validation.
