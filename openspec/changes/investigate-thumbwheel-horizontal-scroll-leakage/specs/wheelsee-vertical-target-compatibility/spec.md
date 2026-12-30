## ADDED Requirements

### Requirement: Explicit independent Logitech vertical compatibility trial

WheelSee SHALL offer an experimental, default-off and independent user toggle to investigate proved Logitech driver vertical scroll mis-targeting. It SHALL retain existing horizontal zoom behavior, ordinary scrolling on disable, and a shared emergency stop.

#### Scenario: Toggle only the compatibility route
- **WHEN** the user explicitly enables the trial while horizontal zoom is disabled
- **THEN** only qualifying vertical correction MAY operate, with previously calibrated unique selected receiver, live raw observation and current verified driver access
- **AND** ordinary horizontal scrolling SHALL remain unchanged
- **AND** disabled, permission-denied, stale or ambiguous compatibility input SHALL pass unchanged

### Requirement: Location-only correction for a fresh proven driver event

WheelSee MAY return a corrected location-only copy on the existing event stream only after positive fresh, selected-device vertical evidence and current pointer reference agreement; it SHALL never repost, synthesize input, cancel momentum, warp the cursor or guess a magnification transform.

#### Scenario: Pure fresh candidate with meaningful coordinate mismatch
- **WHEN** the live selected HID++ receiver has a recent nonzero raw vertical observation, the unique verified driver sends a fresh pure vertical phaseless or begin event with no momentum/modifiers or other-device ambiguity, and two current pointer references agree but differ meaningfully from its event point
- **THEN** a single bounded observation MAY authorize returning a copy whose only change is location, verified by native readback
- **AND** all deltas, source, flags, timestamps, phase and momentum metadata SHALL be preserved

#### Scenario: Uncertain or genuine continuation
- **WHEN** the source, current pointer, selected device or copy integrity is unknown, stale, equal, ambiguous, mixed, modified, or belongs to momentum/gesture change/end
- **THEN** the original event SHALL pass through unchanged
- **AND** no broad vertical remapping, extra interception point or driver setting change SHALL occur

### Requirement: Honest physical qualification

WheelSee SHALL label the compatibility route experimental until the owner observes correct target routing while using their real hardware and verifies that horizontal zoom and vertical inertia remain unaffected.

#### Scenario: Downstream target already attached
- **WHEN** location matches the current pointer or correction does not repair the actual scroll target
- **THEN** the route SHALL be reported unproven for that case, leaving the option off or available only as a trial
- **AND** software tests alone SHALL NOT be described as proof of actual zoomed target correction
