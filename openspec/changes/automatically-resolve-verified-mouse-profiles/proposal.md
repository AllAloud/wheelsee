## Why
A previously calibrated user should not need to manually switch profiles when
Logitech Options+ starts, quits or restarts. Automatic recovery must not
authorize a newly observed device, driver or ambiguous event stream.

## What Changes
- Persist independent attended direct and Options+ correlated modes for the
  same selected hardware, OS and native output route, without live IDs/PIDs.
- Resolve observed driver absent/unique/ambiguous epochs, clear runtime
  attribution on changes, and select a previously qualified compatible mode.
- Preserve user toggles and fail open when the matching mode has never been
  qualified. Generic mouse direct classification remains independent.
- Future observation-only onboarding can establish separate vertical-only or
  additional driver-specific capabilities without forcing horizontal zoom.

## Impact
- New capability: wheelsee-verified-profile-resolution.
- No new runtime dependencies; no new device support or automatic geometry
  opt-in. Source/settings qualification is independent of the 0.2.0 physical
  geometry preview.
