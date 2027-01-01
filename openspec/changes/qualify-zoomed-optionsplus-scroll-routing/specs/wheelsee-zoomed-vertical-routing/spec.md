## ADDED Requirements

### Requirement: Explicit geometry trial status
The app SHALL distinguish preference enabled, device/driver readiness, unavailable geometry, and candidate correction without claiming delivery.

#### Scenario: Undefined fullscreen mode
- **WHEN** the undocumented mode preference is absent
- **THEN** ordinary compatibility SHALL fail open
- **AND** explicit attended temporary Full Screen Zoom confirmation MAY admit a bounded trial only after validated active single-display geometry.

#### Scenario: Trial expiration or context changes
- **WHEN** the five-minute attestation expires or lifecycle invalidates the context
- **THEN** the attestation and cached geometry SHALL be discarded.

### Requirement: Same-window correction only
The separate experimental window-local route SHALL modify only an owned fresh selected-event copy with independently established same window identity and coordinate convention, keeping all original event semantics.

#### Scenario: Recipient or location unproven
- **WHEN** any private symbol, window identity, geometry, attribution, mode or copy readback is unproven
- **THEN** the event SHALL pass unchanged without repost or target override.

#### Scenario: Physical acceptance
- **WHEN** the owner runs actual physical fixture trials
- **THEN** success SHALL be assessed from actual pane target and unchanged momentum/non-target input, not merely setter readback.
