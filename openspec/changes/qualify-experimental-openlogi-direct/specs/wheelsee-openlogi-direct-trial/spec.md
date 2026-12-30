## ADDED Requirements

### Requirement: Experimental direct input under OpenLogi
WheelSee MAY use an existing attended direct hardware sender profile
when OpenLogi is detected without conflicting Options+ activity, and
SHALL require ordinary positive selected-device input attribution.

#### Scenario: Native versus diverted input
- **WHEN** a previously verified directly attributed thumbwheel emits a
  positive selected hardware sender ID
- **THEN** WheelSee MAY apply its unchanged native zoom route
- **AND** unattributed software-generated events, mixed axes, other devices,
  momentum and conflicting paired drivers SHALL pass through unchanged.

#### Scenario: Unsupported synthetic route
- **WHEN** OpenLogi diverts the thumbwheel or no direct profile is verified
- **THEN** WheelSee SHALL NOT infer synthetic event ownership, change driver
  configuration, or enable the Options+ vertical geometry workaround.
