# OpenLogi direct trial (not hardware-qualified)

Reference: [OpenLogi v0.9.1](https://github.com/AprilNEA/OpenLogi/releases/tag/v0.9.1),
[PR1689](https://github.com/AprilNEA/OpenLogi/pull/1689),
[configuration](https://github.com/AprilNEA/OpenLogi/blob/f040f8c885ba7aa6698fe3e876963d0aaaa56d14/docs/CONFIGURATION.md),
[issue860](https://github.com/AprilNEA/OpenLogi/issues/860),
[unmerged zoom proposal](https://github.com/AprilNEA/OpenLogi/pull/1354).
No implementation or code imported.

If the owner chooses to try OpenLogi separately, they must quit Options+ first
using its own controls; never run both against one receiver. WheelSee will
not install, quit or configure another driver. Keep the thumbwheel on its
native default horizontal action, not remapped shortcuts or diverted tap.
Open WheelSee's existing attended thumbwheel setup if there is no direct
profile. Only positive hardware sender evidence and actual visual zoom can
qualify that profile. If input is software-generated or absent, stop and
record detected-but-unverified; do not turn off normal scroll or force
driver configuration. If direct profile qualifies, compare native visual
zoom against page offset on the owned fixture, slow/fast both signs, real
vertical momentum, other mouse and trackpad, plus disconnect/reconnect and
driver start/quit. Keep Options+ vertical compatibility off while using
OpenLogi. No support claim beyond actual exact tested device/transport/OS.

## Reversible owner-operated driver handoff

Keep both applications installed if desired, but only one should control the
receiver. Before testing OpenLogi, quit Options+ and confirm its background
agent is not running; if the agent automatically restarts, the owner can
temporarily disable Logitech's background item in System Settings → General →
Login Items & Extensions, noting the original setting. Logitech custom
mappings may stop while its agent is inactive. Use Activity Monitor or a
read-only process check to confirm the handoff; do not kill unrelated
processes or disable extensions blindly. When finished, quit OpenLogi
including its agent, restore Logitech's original background setting and
start Options+ if desired. Restore the original thumbwheel assignment if
the owner changed it. WheelSee never performs these actions, changes
permissions or modifies either driver. Apple's system prompts remain
user-controlled. If both agents appear, the paired route is unavailable.
