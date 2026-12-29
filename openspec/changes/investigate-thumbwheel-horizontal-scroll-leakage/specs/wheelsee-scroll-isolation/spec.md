## ADDED Requirements

### Requirement: Selected-wheel horizontal displacement isolation

WheelSee SHALL consume or neutralize horizontal application displacement only when the selected calibrated wheel event is positively attributed and the native zoom transaction succeeds or fractional carry is intentionally held.

#### Scenario: Accepted selected wheel event
- **WHEN** an unambiguously attributed horizontal event is accepted for native zoom or fractional carry
- **THEN** the application SHALL receive no horizontal displacement from that accepted event
- **AND** required gesture phase metadata SHALL be preserved where applicable
- **AND** each accepted event SHALL produce no duplicate zoom

#### Scenario: Uncertain or failed event
- **WHEN** attribution is uncertain, the zoom route fails, the tap stops, or the device or permission becomes invalid
- **THEN** the original event SHALL pass through unchanged
- **AND** unknown source, genuine momentum, mixed axes, modifiers, other mice and trackpad input SHALL retain existing safety behavior

### Requirement: Bounded diagnostic evidence

An attended opt-in investigation SHALL distinguish classifier intent, final routing, and actual logical application scroll offset without recording personal input or persistent identifiers.

#### Scenario: Investigating selected wheel leakage
- **WHEN** the maintainer reproduces the observation in a synthetic horizontal scroll view
- **THEN** the evidence SHALL distinguish actual document movement from native zoom viewport panning
- **AND** aggregate ingress, attribution reason, return path, and zoom outcome SHALL identify any candidate cause without raw personal input or durable device identifiers
- **AND** a correction SHALL NOT broaden capture without positive event-specific evidence

### Requirement: Regression qualification before release

WheelSee SHALL require deterministic routing regressions and attended supported-device qualification before claiming the reported leakage fixed.

#### Scenario: Proposed correction
- **WHEN** an evidenced narrow change is tested
- **THEN** accepted events SHALL preserve zoom direction/amount, neutralized fields, phase metadata and generation ownership
- **AND** unrelated input, intentional fail-open paths, and ordinary scroll while disabled SHALL be verified unaffected
- **AND** hardware receipts SHALL report actual observation counts, configuration, failures and limits, leaving unverified or unresolved cases explicitly open
