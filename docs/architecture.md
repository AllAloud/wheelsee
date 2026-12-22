# Architecture (proposed)

## Boundaries

```
physical thumbwheel / existing driver
                 |
      session scroll event tap
                 |
      device attribution & classifier ----> leave event unchanged
                 |                           if uncertain/ineligible
      normalize displacement
                 |
      native zoom event adapter
                 |
      macOS Accessibility Zoom
```

A native Swift app with a small menu-bar UI (SwiftUI with AppKit integration as needed). Swift Package Manager hosts deterministic core types and tests; a minimal app bundle hosts macOS adapters, permissions, UI and lifecycle. No runtime third-party dependencies. Select the minimum OS/toolchain after feasibility; macOS 13+ is a candidate, not a support promise. Apple Silicon first; Intel only when independently qualified. Keep a stable bundle ID and sign consistently.

## Components

1. **Input adapter.** An active session-level scroll-event tap on a dedicated run loop with bounded callback work. Request only required permissions and never capture keyboard events. Observe mouse HID/registry information nonexclusively if needed, not proprietary driver control. Re-enable safely on recoverable tap disable; disarm on revoked permission or repeated failure. Avoid root privileges.
2. **Device attribution.** Prefer per-event sender identity via available APIs; evaluate the minimal private sender bridge documented by permissive sources if public identity is unavailable. Map registry identity to selected mouse with cached, refreshed metadata. For a driver-generated event lacking sender ID, require fresh, bounded and unambiguous association with verified raw horizontal wheel input; exact mechanism must be demonstrated. A vendor name, PID or last active mouse alone is insufficient. Invalidate identities on connection, sleep and driver changes. No serial logging. Do not intercept ambiguous simultaneous sources, trackpad gestures, momentum or modifier-transformed vertical scroll. No blanket horizontal-scroll interception.
3. **Core classifier and normalization.** Snapshot all needed line/point/fixed deltas before changes. Select one verified authoritative displacement representation, do not sum overlapping units; preserve precision and handle sign, direction, sensitivity, zero and reversal. Keep fractional carry if required and clear on state transitions. Mixed axes or uncertain identity pass through untouched. Never create a synthetic Control key press. Keep core policy deterministic and testable without I/O.
4. **Native zoom output.** Candidate: create a new vertical scroll event with qualified deltas, mark origin to avoid recursion, stamp the native Zoom event type (28) via event type field (55), then post through macOS. These are private constants, independently documented in Apple's permissive WebKit source; they are not a public contract. Evaluate public APIs first. Do not assume a post succeeded in changing magnification. Qualify actual native behavior on hardware with a modest attended calibration. Do not consume source input until the route is qualified and per-event construction succeeds; if support becomes uncertain disarm, pass subsequent events and show status. No fallback to app zoom/overlay/keyboard shortcuts. A SkyLight factor-based route may be investigated separately only if warranted and independently approved.
5. **UI/lifecycle.** Clear VoiceOver-readable controls, accessible status and onboarding. Disabled until opt-in and successful calibration; selected device, direction, sensitivity and optional login launch. Preserve OS zoom configuration. Use system permission guidance, show explicit unavailable/needs calibration states, provide immediate disable and quit. Persist only minimal local preferences. Tap handles only scroll and system tap state notifications; no global keyboard monitor. Clear cached state on detach, sleep, stop and restart.

## Key risk and fallback

Private event type and sender metadata may change or be stripped by driver synthesis. If actual system zoom or safe attribution cannot be established for a configuration, that configuration is unsupported and WheelSee must pass through unchanged. Do not broaden interception, inject modifier keys, seize HID, change drivers or modify hidden settings to force success. Read-only public capability checks and an attended test decide support. The correct outcome can be HOLD rather than a false compatibility claim.

## Quality budgets (targets, not measurements)

Measure hot callback duration p95 <1 ms in release build on reference Mac; report p50/p95/p99 and input sample size. No per-event disk I/O/network, synchronous registry lookup or unbounded allocation. Idle CPU target <=0.5% process CPU average over 10 idle minutes; document platform tools and denominator. 1h active/idle mixed soak: no monotonic unbounded memory growth or increasing event queue; report baseline/peak/end RSS and recovery. A longer 8h soak is desirable before broad distribution. Never trade input correctness for a budget.
