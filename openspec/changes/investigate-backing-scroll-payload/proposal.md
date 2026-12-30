## Why
Three public Quartz horizontal deltas may not describe a scroll event's
underlying IOHID payload. In addition, replacing an active app on disk can
invalidate trust while its tap is still running.

## What Changes
- Diagnostic-only read-only backing payload and copy identity witness, on
  already-selected phased horizontal copies during explicit diagnostics.
- Native synthetic tests distinguishing absent/unknown backing from actual
  readback; no hidden HID field mutation or claim of reproduced hardware leak.
- Fail-open executable replacement guard, no automatic TCC reset or relaunch.

## Impact
- Capability wheelsee-backing-scroll-witness. No new driver access,
  dependencies, event reposting or private setter.
