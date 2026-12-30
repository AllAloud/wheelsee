## ADDED Requirements

### Requirement: Independent attended vertical-only evidence
WheelSee SHALL allow explicit observation-only setup of a uniquely
connected individual Logitech Bluetooth mouse with current verified Options+
agent and required live permissions, without native zoom or thumbwheel setup.

#### Scenario: Selected main-wheel observation
- **WHEN** the owner explicitly starts setup and rolls the selected main wheel
- **THEN** only non-invasive raw and actual fresh attributed vertical events
  SHALL be observed, at least two matching reports per direction
- **AND** no event SHALL be modified, consumed or posted during setup
- **AND** explicit confirmation SHALL save a separate vertical profile without
  enabling or requiring horizontal zoom.

#### Scenario: Ambiguous or changed device/driver/access
- **WHEN** another device is concurrent, the receiver is shared/unknown, raw
  timestamps or identity are ambiguous, or device/driver/permission changes
- **THEN** no new authorization SHALL be inferred
- **AND** the previous feature intent SHALL remain recoverable.

### Requirement: Separate capability lifecycle
WheelSee SHALL apply the vertical profile only with a fresh live matching
individual device, current driver, OS and explicit opt-in, and the ordinary
strict geometry-only policy.

#### Scenario: Horizontal zoom off
- **WHEN** an independent profile is confirmed and horizontal zoom is off
- **THEN** qualified vertical location correction MAY operate while horizontal
  scrolling remains unchanged.
