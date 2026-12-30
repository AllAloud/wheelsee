Scroll-Reverser Apache-2.0 revision 1ddb2f52e85ded8f994bca7cd95979c86586a55b
MouseTap.m reads three public fields and separate backing ScrollX/Y, then
writes both representations. Its IOKitSPI.h defines LP64 IOHIDFloat as
double. Apple open-source IOHIDFamily-701.60.2
5fbce918205a2cbee3a7b181b5ead23f4475718a supplies factual X/Y/Z offsets;
WebKit 2f7f2a11688698603f8ef12421efd6e3ace72685 IOKitSPIIOS.h supplies
the event-type getter declaration. No implementation copied. Use dynamic
read-only getters on selected diagnostic events only, root scroll type;
do not guess child payloads. Copy object pointer equality can show shared
backing; different pointers do not prove deep ownership. Missing backing
in synthesized CGEvents cannot answer hardware/driver behavior.
No private setter in WheelSee; no automatic routing change from this witness.

Scroll-Reverser commit 1ddb2f52 Nov4, ExecutableWatcher/AppDelegate, describes
TCC rejecting all returned events from a replaced still-running executable
after permission re-evaluation; its watcher compares inode/device and
stops tapping, with signed replacement relaunch. WheelSee independently
latches file identity mismatch, checks from existing health callback and
file notifications, checks before exceptional tap recovery, clears volatile
routes and never relaunches (ad-hoc identity can change). User must quit/reopen.
No additional polling loop or filesystem work in regular input callback.
