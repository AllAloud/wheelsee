# Durable calibration and guided setup

## ADDED Requirements

### Requirement: Attended calibration persists without stale runtime identity

WheelSee SHALL retain the user's verified calibration and enable intent across ordinary restart and reconnect while revalidating live identity.

#### Scenario: Previously calibrated mouse rejoins
- **WHEN** an enabled, verified profile is loaded and the same mouse is uniquely matched with required permissions and route
- **THEN** WheelSee SHALL recover the calibration using fresh live identifiers without another full walkthrough
- **AND** ambiguous, disconnected or changed routes SHALL pass input through safely

### Requirement: Accessible guided calibration

WheelSee SHALL provide a one-step-at-a-time walkthrough with explicit permission prompts, listen-only attribution and attended zoom confirmation.

#### Scenario: Setup completes
- **WHEN** the user verifies their wheel, confirms actual native magnification and accepts setup
- **THEN** WheelSee SHALL save calibration durably and enable only when safe

#### Scenario: Setup cancelled or interrupted
- **WHEN** the user cancels or previous evidence becomes stale
- **THEN** WheelSee SHALL discard temporary evidence without erasing prior saved calibration
- **AND** original scrolling SHALL be unaffected until fresh verification

### Requirement: Unrelated input and bounded recovery

WheelSee SHALL protect vertical, mixed-axis, trackpad and ambiguous input and avoid unnecessary delays in safe reacquisition.

#### Scenario: Phased selected-wheel event
- **WHEN** a positively attributed continuous Options+ event is successfully converted
- **THEN** WheelSee SHALL preserve phase metadata with horizontal displacement neutralized
- **AND** uncertain classification or failed construction SHALL return the original untouched

#### Scenario: Reconnect and driver change
- **WHEN** a selected mouse or driver returns
- **THEN** WheelSee SHALL use bounded recovery and prioritized fresh read-only discovery
- **AND** no stale driver PID or unidentified device SHALL be trusted
