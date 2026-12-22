# Contributing

WheelSee welcomes reproducible problem reports, accessibility feedback and small focused improvements.

Before implementation, read [AGENTS.md](AGENTS.md), [architecture](docs/architecture.md), [source admission](docs/research/source-admission.md) and the active OpenSpec change. Use a branch, keep changes narrow, and describe the relevant test evidence. New capabilities need an OpenSpec proposal and maintainer agreement.

For an input or compatibility report, include mouse model (not serial number), Bluetooth/receiver connection, macOS version/build, mouse-driver name/version and whether its thumbwheel is configured for horizontal scroll. Describe expected and observed behavior, including what happens with WheelSee disabled. Never upload private device logs, input traces, personal screen captures or credentials.

Original contributions are licensed under the project's MIT license. Identify any adapted code by immutable upstream revision, exact file, license and modification. Do not submit code from proprietary or incompatible-license projects. Existing restrictive sources may be compared by public documentation or authorized black-box behavior only.

Run strict OpenSpec validation and whitespace checks on documentation changes. Runtime changes must follow the tests and safety gates in AGENTS.md. Do not treat an unchecked physical test as passed.
