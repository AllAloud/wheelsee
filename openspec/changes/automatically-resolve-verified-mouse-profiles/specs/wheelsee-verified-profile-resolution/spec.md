## ADDED Requirements

### Requirement: Durable verified profile bank
WheelSee SHALL retain only previously attended, native-verified modes for the
same selected device and compatible OS/route without persisting live identity.

#### Scenario: Existing and alternate mode
- **WHEN** a second mode of the same selected device passes attended setup
- **THEN** both admitted modes SHALL be eligible for safe rebind
- **AND** device/route change or reset SHALL remove stale authorization.

### Requirement: Driver epoch selection and fail-open
WheelSee SHALL distinguish missing, single verified, and ambiguous Options+
driver contexts and use only a known matching profile.

#### Scenario: Launch, restart or quit
- **WHEN** the verified driver context changes
- **THEN** runtime input correlation and active calibration SHALL be invalidated
- **AND** a compatible previously verified mode MAY rebind with fresh live identity
- **AND** each event SHALL satisfy ordinary attribution independently.

#### Scenario: No verified alternate
- **WHEN** no compatible profile exists or the driver is ambiguous
- **THEN** the event SHALL pass through unchanged and user intent SHALL be preserved
- **AND** WheelSee SHALL NOT infer a new profile, enable an experimental patch, or change the selected mouse.

### Requirement: Accessible driver and verified profile status
WheelSee SHALL distinguish known process detection from live attributed input,
show selected mouse, profile and independent feature states, and never imply
compatibility solely from process presence. Icons MAY come from installed
apps at runtime; no third-party branding is bundled.

#### Scenario: Known or unknown driver
- **WHEN** Options+, OpenLogi, multiple or no known processes are detected
- **THEN** the menu SHALL report detection truthfully and expose accessible details
- **AND** only actual current attributed events SHALL be reported as verified input
- **AND** opted unavailable features and permission repair SHALL remain accessible.
