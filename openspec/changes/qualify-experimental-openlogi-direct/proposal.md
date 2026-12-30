## Why
Owners of OpenLogi should be able to use WheelSee's existing direct mouse
route when their thumbwheel actually remains native. Process detection is
not evidence of synthetic input attribution.

## What Changes
- Recognize an OpenLogi-only candidate context and prefer an already
  attended direct profile, never the Logitech Options+ correlation profile.
- Keep further software-generated event support deferred until empirical
  attribution and passive HID++ observation are proved.
- Provide an attended device test without changing either driver automatically.

## Impact
- Capability wheelsee-openlogi-direct-trial. No new runtime dependency or
  driver configuration, no presumption of OpenLogi support.
