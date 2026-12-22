# ADR 0003: Selected wheel attribution and fail-open

Status: Accepted requirements
Date: 2026-12-22

Decision: consume only an unambiguously attributed horizontal scroll from an explicitly selected and calibrated mouse. Prefer event-level sender identity, then independently verified bounded nonexclusive HID association if needed. No driver PID/last-active/device-name-only heuristic. Trackpad phase/momentum, mixed-axis/mixed-source, shifted vertical and unknown events remain unchanged. Never seize a device or inject keyboard input.

Consequences: certain driver/transport combinations can be unsupported. Track identity changes and invalidate calibration. On failure, disabled/untrusted/unknown route, allow input through and tell the user why. Test interruption, sleep, reconnect and permission revocation. Correctness takes precedence over claiming broader compatibility.
