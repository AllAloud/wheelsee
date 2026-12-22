# WheelSee

**Zoom your Mac with a turn of your thumb.**

WheelSee is a planned free, open-source macOS accessibility utility that turns the horizontal thumbwheel on a compatible mouse into native macOS screen zoom. It is designed for people who use magnification frequently and want to zoom without holding a modifier key.

WheelSee is part of the [AllAloud](https://github.com/AllAloud) accessibility ecosystem. It is not a replacement mouse driver, a separate screen magnifier, or an application-specific zoom tool.

## Status

**Pre-implementation.** The repository contains the product design, architecture, source-provenance research and first OpenSpec change. There is no downloadable application yet. The initial physical validation target is the Logitech MX Master 4. Neither device compatibility nor native zoom performance has been qualified yet.

## Planned experience

1. Enable native macOS Accessibility Zoom in System Settings.
2. Configure the mouse thumbwheel for horizontal scrolling in your existing mouse software.
3. Select your mouse in WheelSee and complete a short calibration.
4. Turn its thumbwheel to zoom in and out, without holding a key.

Ordinary scrolling, trackpad gestures and keyboard shortcuts should continue to work unchanged. WheelSee will support enable/disable, direction, sensitivity and optional launch at login. The initial release is macOS-only. Coexistence with Logi Options+ and OpenLogi is a release qualification requirement, not a claim of present compatibility.

## Project documentation

- [Product strategy](docs/product-strategy.md)
- [Architecture](docs/architecture.md)
- [Research and source admission](docs/research/source-admission.md)
- [Physical device qualification](docs/qualification/hardware-test-plan.md)
- [Architecture decision records](openspec/adr/README.md)
- [First implementation proposal](openspec/changes/implement-native-thumbwheel-zoom/proposal.md)
- [Contributing](CONTRIBUTING.md)
- [Security and privacy](SECURITY.md)

## License

[MIT](LICENSE). Third-party source is admitted only after file-level provenance and license review. See [third-party notices](THIRD_PARTY_NOTICES.md).

WheelSee is independent of Apple and Logitech. Product names identify the relevant platforms and devices, not endorsements.
