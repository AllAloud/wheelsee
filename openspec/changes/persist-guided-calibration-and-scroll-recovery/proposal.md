# Change: Persist calibration and simplify guided setup

## Why

A reported reboot lost usable calibration despite previously successful setup. The preference store decoded the saved calibration but discarded it when reconstructing preferences. Separate reports describe intermittent vertical scroll freeze and delayed horizontal zoom after other interactions. A one-time guided setup and transparent recovery are essential to the focused accessibility product.

## What changes

- Retain stable attended calibration, user enable/disable intent and tuning across normal restart, quit/reopen, reconnect and sleep/wake. Never trust saved runtime IDs, uptime, sender identity or driver PID.
- Present a simple step-by-step native setup wizard, with large controls, keyboard/VoiceOver labels, explicit authorization, listen-only wheel progress and visual zoom verification. Cancel returns to prior safe settings; success requires durable save.
- Harden runtime recovery: fresh live identity, bounded retries and priority/coalesced read-only HID++ discovery, refreshed current feature index, fail-open ambiguity handling and current driver provenance.
- Protect unrelated input via explicit non-suppressing private event source, early vertical/mixed pass-through, and preserved zero-displacement phase envelopes for positively attributed synthetic scrolling. Expose aggregate last horizontal pass-through reason for attended diagnostics.
- Extend deterministic tests and attended MX Master 4 regression plan.

## Non-goals

No release, tag, signing subscription, driver writes/diversion, unapproved permission/system setting change, speculative support for untested devices or claim that automated tests prove the intermittent freeze is fixed.
