Retain the existing durable active profile as the backward-compatible primary;
add a bounded bank with at most one admitted attended profile per mode, same
selected device key/vendor/product/location/transport, OS and output destination.
Do not store live registry IDs, PID or uptime. Explicit selection/reset or route
failure clears the bank. Duplicate ambiguous alternate evidence is ineligible.
A unique current verified Options+ agent can use the corresponding previously
attended HID++ mode; absence may select only an existing direct mode, never infer
one; ambiguous processes disarm paired modes. Generic direct devices do not
depend on Options+ presence. No implicit selection of another physical mouse.

Detect context in existing lifecycle/permission health checks and earlier
mismatched event recovery; a PID epoch change invalidates all transient evidence.
Only fresh live binding and each event's exact sender or HID++ correlation may
activate existing handling. Recompute permission requirements after model
selection. No automatic permissions changes, no timer for additional input
sampling, no new proprietary driver-specific logic.

A separate first-run observation-only vertical setup and additional generic
driver/mouse profiles remain future work. An unknown device continues to use
attended guided calibration. Current candidate does not auto-switch unverified
devices or infer invisible driver behavior from process names alone.

Display known process presence separately from observed event attribution.
OpenLogi is detected only as a candidate via its public packaged agent path
(metadata 718a55ee2ae58e29390be9b948620922463bbc3d); no source or configuration
is read and no OpenLogi support claim. When both known agents run or the process
scan is truncated, paired Logitech profiles fail open; generic exact hardware
sender attribution remains independent. The UI uses only actual installed app
icons provided by macOS, never bundles upstream brand assets; ambiguous or
missing apps use a neutral mouse symbol. No PID/path is shown or persisted.
