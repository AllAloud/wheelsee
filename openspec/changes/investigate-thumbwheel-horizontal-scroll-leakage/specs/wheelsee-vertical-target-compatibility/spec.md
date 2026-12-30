## ADDED Requirements

### Requirement: Explicit independent Logitech vertical compatibility trial

WheelSee SHALL offer an experimental, default-off and independent user toggle to investigate proved Logitech driver vertical scroll mis-targeting. It SHALL retain existing horizontal zoom behavior, ordinary scrolling on disable, and a shared emergency stop.

#### Scenario: Toggle only the compatibility route
- **WHEN** the user explicitly enables the trial while horizontal zoom is disabled
- **THEN** only qualifying vertical correction MAY operate, with previously calibrated unique selected receiver, live raw observation and current verified driver access
- **AND** ordinary horizontal scrolling SHALL remain unchanged
- **AND** disabled, permission-denied, stale or ambiguous compatibility input SHALL pass unchanged

### Requirement: Location-only correction for a fresh proven driver event

WheelSee MAY return a corrected location-only copy on the existing event stream only after positive fresh, selected-device vertical evidence and a validated active full-screen Zoom geometry snapshot; it SHALL never repost, synthesize input, cancel momentum, warp the cursor or guess a magnification transform.

#### Scenario: Pure fresh candidate with meaningful coordinate mismatch
- **WHEN** the live selected HID++ receiver has a recent nonzero raw vertical observation, the unique verified driver sends a fresh pure vertical phaseless or begin event with no momentum/modifiers or other-device ambiguity, and the exact raw sample has a fresh bounded asynchronous single-display full-screen zoom snapshot with consistent center, factor and physical pointer; the event agrees with the physical pointer but differs meaningfully from the mapped logical point
- **THEN** the validated read-only geometry MAY authorize returning a copy whose only change is location, verified by native readback
- **AND** all deltas, source, flags, timestamps, phase and momentum metadata SHALL be preserved

#### Scenario: Uncertain or genuine continuation
- **WHEN** the source, current pointer, selected device or copy integrity is unknown, stale, equal, ambiguous, mixed, modified, or belongs to momentum/gesture change/end
- **THEN** the original event SHALL pass through unchanged
- **AND** no broad vertical remapping, extra interception point or driver setting change SHALL occur

### Requirement: Optional read-only full-screen geometry

WheelSee SHALL use only validated geometry with no private setting writes.

#### Scenario: Eligible geometry or fail-open
- **WHEN** the selected raw vertical report triggers a geometry observation
- **THEN** the optional private getter SHALL be resolved dynamically outside the event tap; no setter or continuous polling SHALL exist
- **AND** public active Zoom, explicit full-screen style, one non-mirrored display, two consistent viewport observations, and a stable corroborated pointer SHALL be required
- **AND** unknown symbols, unsupported mode, invalid or stale geometry, a late result, another raw sample, or already logical event position SHALL forward the original unchanged

### Requirement: Honest physical qualification

WheelSee SHALL label the compatibility route experimental until the owner observes correct target routing while using their real hardware and verifies that horizontal zoom and vertical inertia remain unaffected.

#### Scenario: Downstream target already attached
- **WHEN** geometry cannot be independently validated or correction does not repair the actual scroll target
- **THEN** the route SHALL be reported unproven for that case, leaving the option off or available only as a trial
- **AND** software tests alone SHALL NOT be described as proof of actual zoomed target correction
