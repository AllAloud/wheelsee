## ADDED Requirements

### Requirement: Native continuous screen zoom
WheelSee SHALL translate a qualified selected physical horizontal thumbwheel into native macOS Accessibility full-screen zoom without synthesizing keyboard modifiers or substituting application zoom or a separate magnifier.

#### Scenario: Calibrated wheel movement
- **WHEN** the enabled and calibrated selected thumbwheel moves in either direction
- **THEN** native screen magnification changes continuously in the corresponding configured direction without the user holding a key

#### Scenario: Fine and reversing input
- **WHEN** the wheel moves slowly, rapidly or reverses direction
- **THEN** the adapter preserves calibrated displacement precision, direction reverses predictably and no artificial cooldown or accumulated stale movement is applied

#### Scenario: No qualified native route
- **WHEN** the native zoom adapter is unavailable, no longer qualified or fails to construct the output
- **THEN** WheelSee passes through affected input, reports unavailable status and does not substitute a different kind of zoom

### Requirement: Positive selected-device attribution and isolation
The native horizontal zoom route MUST intercept only unambiguously attributable horizontal wheel events from an explicitly selected, calibrated device. The separately defined optional experimental vertical compatibility trial is off by default and has its own strictly constrained location-only contract. Device name, last-active device, driver PID or horizontal axis alone SHALL NOT suffice.

#### Scenario: Non-target input
- **WHEN** the user scrolls the main wheel, trackpad or another mouse, uses ordinary modifier+scroll, or produces shifted vertical or mixed-axis input
- **THEN** the original event flows unchanged by the horizontal zoom route and WheelSee does not generate zoom; only the separate explicit vertical trial MAY return a qualifying fresh location-only copy under its independent contract

#### Scenario: Driver synthesis and concurrent input
- **WHEN** Logitech software or another input-producing process synthesizes horizontal scroll with missing sender identity, or sources overlap
- **THEN** WheelSee processes it only if an independently qualified unambiguous association exists; otherwise the original event is preserved

#### Scenario: Self-generated events
- **WHEN** WheelSee emits or encounters its own marked zoom output
- **THEN** it never recursively interprets that output as new thumbwheel input

### Requirement: Explicit opt-in and accessible controls
WheelSee SHALL expose accessible status, explicit activation and deactivation, selection/calibration, direction, sensitivity and optional login launch, with local-only configuration.

#### Scenario: First launch and denied permission
- **WHEN** the user opens WheelSee without the required macOS authorization or calibration
- **THEN** normal input remains unaffected and the UI explains the prerequisite using accessible labels and keyboard-operable controls

#### Scenario: Disable or quit
- **WHEN** the user disables the horizontal zoom route or quits WheelSee
- **THEN** horizontal interception stops, transient state is cleared and ordinary horizontal wheel behavior resumes without changing system Zoom or driver preferences; emergency disable and quit stop every opt-in route

#### Scenario: Sensitivity and direction settings
- **WHEN** the user changes the sensitivity or direction of the selected wheel
- **THEN** subsequent accepted events follow the configured setting without changing non-target input or native system preferences

### Requirement: Safe coexistence and recovery
WheelSee SHALL use nonexclusive input observation, not require elevated privileges or install a driver, and invalidate attribution on relevant topology, driver or permission changes. WheelSee MUST fail open.

#### Scenario: Reconnect or sleep
- **WHEN** the selected mouse disconnects, the Mac sleeps, or driver/device identity changes
- **THEN** stale identity is invalidated, input passes unchanged until the new route is safely validated, and status reflects the transition

#### Scenario: Permission or tap failure
- **WHEN** permissions are revoked or interception is disabled by the OS
- **THEN** WheelSee stops consuming input, recovers only when safe and surfaces a clear unavailable or recalibration state

### Requirement: Local privacy and narrow permissions
WheelSee SHALL operate offline without telemetry, accounts, network or persistent input recording. It SHALL request only permissions justified by its qualified scroll route and SHALL NOT capture keyboard input or change hidden system settings.

#### Scenario: Normal operation and diagnostics
- **WHEN** WheelSee operates or an attended diagnostic is enabled
- **THEN** no keystrokes, personal screenshots, device serials or private input traces are collected for upload; any temporary scroll-only diagnostic is explicitly scoped and disabled afterward
