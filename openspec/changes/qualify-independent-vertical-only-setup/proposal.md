## Why
A user should be able to set up independent Logitech vertical targeting
compatibility without using or calibrating a horizontal thumbwheel.

## What Changes
- Explicit listen-only main-wheel observation for one individual Logitech
  Bluetooth mouse and verified Options+ agent; require fresh unique raw/event
  proof in both directions. Separate durable vertical profile.
- No zoom pulse or horizontal setup; retain independent horizontal intent and
  existing permissions recovery. Experimental opt-in still explicit.
- Shared Bolt receiver first-run vertical slot proof remains deferred.

## Impact
- New capability wheelsee-vertical-only-observation. No new driver writes,
  input injection, device claims or publication before physical verification.
