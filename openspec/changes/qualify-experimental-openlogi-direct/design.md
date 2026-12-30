OpenLogi v0.9.1 (f040f8c885ba7aa6698fe3e876963d0aaaa56d14, Dec 30) documents
diverted scroll gesture phases even with smoothing disabled (PR1689, 120 ms
idle end). PR1354 native zoom proposal remains open. Issue860 documents
non-default thumbwheel bindings can arm diversion; official README says only
one app may own the receiver. No restricted/zoom-fix implementation inspected.
Direct firmware output safely uses the existing positive hardware sender test.
A software-generated CGEvent with sender0 requires new physical observations
plus passive source/slot correlation and is intentionally not admitted. A
candidate context allows selecting a previously attended direct profile only.
The app makes no driver changes, has no OpenLogi code/brand assets, and does
not run HID writes, extra scroll injection or competing exclusive grab.
