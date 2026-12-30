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

### Requirement: Gesture generation and vertical momentum isolation

The default horizontal zoom route SHALL preserve genuine vertical/mixed/momentum events and never synthesize cancellation or pointer movement. Only the separate explicit `wheelsee-vertical-target-compatibility` trial MAY return a qualifying location-only vertical copy. A new pure horizontal gesture MAY follow earlier raw vertical activity only with positively attributed, fresh, newly begun thumb rotation and a matching driver begin envelope, under the existing bounded correlation policy.

#### Scenario: Deliberate thumbwheel begins while earlier vertical momentum persists
- **WHEN** the selected calibrated receiver reports a fresh nonzero thumbwheel gesture beginning after the last same-device vertical raw observation, and the verified driver supplies a matching pure horizontal non-momentum begin
- **THEN** that earlier vertical observation alone SHALL NOT veto the zoom
- **AND** subsequent change frames require the admitted beginning and still-valid correlation evidence
- **AND** all real vertical/mixed/momentum input SHALL pass through unchanged by the horizontal zoom route

#### Scenario: Ambiguity or later vertical activity
- **WHEN** the new gesture cannot be proven, a later vertical observation occurs, another device is concurrent, or genuine scroll momentum is marked
- **THEN** the original event SHALL pass through unchanged
- **AND** no stale or duplicate report, zero-delta new beginning, failed route or earlier generation SHALL authorize an unrelated event

#### Scenario: Logical scroll target investigation
- **WHEN** attended testing detects vertical suppression, target mismatch or delayed native zoom
- **THEN** the receipt SHALL distinguish driver/OS latching, missing driver event, classify/route passthrough and unacknowledged native zoom delivery using aggregate routing and owned-pane observations
- **AND** no physical fix SHALL be claimed from synthetic tests alone

### Requirement: User-mediated permission recovery after an update

WheelSee SHALL independently inspect current-process Accessibility and raw Input Monitoring authorization, distinguish raw monitoring availability from permission denial, and preserve saved calibration while failing open if required access is unavailable.

#### Scenario: Updated application loses only raw Input Monitoring access
- **WHEN** an already enabled correlated configuration launches or resumes with Accessibility granted but either CoreGraphics or IOHID listen access denied/unknown
- **THEN** normal input SHALL remain unchanged and active interception SHALL remain disarmed
- **AND** the app SHALL show specific accessible repair and recheck controls without silently resetting or repeatedly prompting for permissions
- **AND** fresh successful permissions, live monitoring and unambiguous rebind SHALL be required before activation

#### Scenario: Permission granted but device monitor cannot start
- **WHEN** the permission API checks report grant but the raw observer cannot open
- **THEN** the app SHALL report unavailable live monitoring separately from missing permission and disconnected mouse
- **AND** it SHALL bound automatic recovery attempts, allow an explicit retry, and keep normal input unchanged

#### Scenario: Direct device attribution
- **WHEN** the selected, calibrated direct sender does not require raw input observation
- **THEN** the app SHALL NOT require optional Input Monitoring or attempt raw-device access without grant

#### Scenario: Vertical wrong target diagnostic
- **WHEN** a user opts into local scroll routing investigation
- **THEN** bounded fresh-vertical event vs cursor deviation buckets MAY be recorded without absolute locations, source identifiers, event history or content
- **AND** no event SHALL be retargeted by the diagnostic; uncertain or genuine momentum behavior SHALL remain unchanged
