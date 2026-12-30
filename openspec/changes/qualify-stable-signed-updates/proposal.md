# Qualify stable publisher identity and opt-in updates

## Why

Ad-hoc code identity changes between builds and may require repeated Accessibility and Input Monitoring repair. A persistent publisher signing certificate plus separately authenticated updates may improve the user experience without paying for Developer ID. The signing feasibility and real TCC retention are still unproven.

## What Changes

- Optional pinned Sparkle 2.11.2 with signed feed and archive, HTTPS and architecture-specific update eligibility.
- Separate manual check and opt-in automatic checks/download/installation. No automatic checks default.
- Explicit stable self-signed and Developer ID packaging modes; no production secrets/feed/release enabled by this change.
- Stop native interception before termination; recheck Accessibility and Input Monitoring at fresh launch.

## Impact

App, packaging, optional runtime dependency, release security and user onboarding. No change to mouse attribution or interception classifier.
