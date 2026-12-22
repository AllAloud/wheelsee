# ADR 0002: Native screen zoom rather than synthetic app zoom

Status: Proposed pending attended physical feasibility
Date: 2026-12-22

Decision: evaluate public APIs first; candidate isolated bridge stamps a freshly constructed scroll event with type 28 via field 55, using independently documented WebKit constants. Output must actually change native macOS magnification smoothly, not app zoom. No synthetic key modifiers or own magnifier. No hidden settings writes. Guard availability, calibration and recovery.

Alternatives: plain synthetic Ctrl+scroll has reported failures; shortcuts are stepped, pinch is app-level, separate viewport rendering introduces complexity. SkyLight factor calls are a fallback research lead only, not an accepted design.

Consequences: private platform behavior may change and App Store distribution is not a target. Fail open when unqualified; actual physical screen zoom is a release gate. Do not treat successful event posting as proof of magnification.
