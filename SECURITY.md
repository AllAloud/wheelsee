# Security and privacy

WheelSee is designed for local, offline operation. It may need macOS Accessibility and, if the platform requires it, Input Monitoring authorization. It must request only permissions actually required for the qualified route. It must not collect keystrokes, screenshots, browsing history, device serials or persistent input traces, and it must not transmit input or analytics.

WheelSee will intercept only confidently attributed selected thumbwheel events. If permission, device identity or the native zoom route cannot be established, it must preserve normal input and surface an understandable status. The user must have a reliable disable/quit control.

Report security or privacy problems privately through GitHub's repository security reporting feature if available. Otherwise request a private reporting channel from the maintainer without including exploit details or personal information in a public issue. No released version is currently supported.

Do not run experimental input interception on another person's computer without informed consent. Never disable macOS security protections to make WheelSee operate.
