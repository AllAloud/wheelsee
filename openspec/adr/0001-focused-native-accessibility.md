# ADR 0001: Focused native accessibility utility

Status: Accepted direction
Date: 2026-12-22

Context: frequent Mac magnification should not require a keyboard modifier when a mouse has a thumbwheel.

Decision: a native Swift macOS menu-bar app with deterministic testable core, minimal platform adapters, zero runtime third-party dependencies. Do not replace mouse drivers, screen magnification or keyboard remapping. No Windows/Linux scope in first release.

Alternatives: Rust plus native FFI and a general remapper create needless complexity for a platform-specific utility. Expanding the parent screen reader couples unrelated runtimes; keep WheelSee independently usable.

Consequences: native system integration and small distribution, explicit macOS compatibility validation and stable UI/config lifecycle. Other platforms and input devices require their own verified proposals.
