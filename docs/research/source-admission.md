# Research and source-admission ledger

Research date: 2026-12-22. No upstream implementation has been copied. The following are **candidates and evidence**, not an unconditional approval to import. Review the file license, copyright, transitive provenance and exact intended fragment at the pinned revision before importing; record changes and notices. Prefer independent Swift from public API contracts and behavior. Do not copy unlicensed, proprietary, GPL/AGPL, custom restrictive or mixed-provenance material. No restricted-source review is currently necessary.

## Native zoom and permitted technical facts

- Apple [Accessibility Zoom guide](https://support.apple.com/en-il/guide/mac-help/mh40579/mac), [CGEvent](https://developer.apple.com/documentation/coregraphics/cgevent), [event fields](https://developer.apple.com/documentation/coregraphics/cgeventfield), [event tap](https://developer.apple.com/documentation/coregraphics/cgevent/tapcreate%28tap%3Aplace%3Aoptions%3Aeventsofinterest%3Acallback%3Auserinfo%3A%29), [event posting](https://developer.apple.com/documentation/coregraphics/cgevent/post%28tap%3A%29), [IOHID input callback](https://developer.apple.com/documentation/iokit/1438367-iohidmanagerregisterinputvalueca), [SMAppService](https://developer.apple.com/documentation/servicemanagement/smappservice). Public documentation; use APIs independently.
- Apple WebKit [CoreGraphicsTestSPI.h](https://github.com/WebKit/WebKit/blob/2b067ff578ade4f1c1278693ab92fa5e28ac9dd4/Tools/TestRunnerShared/spi/CoreGraphicsTestSPI.h): Apple © 2016, BSD-2-Clause-style terms verified in file. Independent evidence for event type field 55 and native Zoom type 28 (gesture type 29 is different). If definitions are copied, preserve exact notice and disclaimer. No runtime guarantee.
- OpenLogi [scroll.rs](https://github.com/AprilNEA/OpenLogi/blob/51f444d88e214ed0652d7641750b74a998267b6a/crates/openlogi-inject/src/inject/macos/scroll.rs), MIT OR Apache-2.0 at workspace; [PR #2385](https://github.com/AprilNEA/OpenLogi/pull/2385) merged 2026-11-05: restores native Zoom for diverted **main** wheel with physical modifier, stamps phaseless scroll after setting deltas. PR explicitly did not verify native response on hardware. It references unlicensed proprietary reverse-engineering notes: **do not port that implementation or inspect referenced notes**; independently construct the event using public Apple/WebKit material and physical tests. Unrelated file-level reuse must be separately admitted.
- BetterTouchTool [scroll modifiers](https://docs.folivora.ai/docs/normal-mouse/scroll-modifiers/#smooth-zoom-scroll-to-magnify): public behavioral evidence for horizontal-axis screen (Accessibility Zoom) mapping; proprietary product, no source/binary inspection, no runtime dependency, no requirement to purchase.

## Permissive candidates for selective reuse after review

| Source (immutable file) | License observed | Relevant technique and limitations |
| --- | --- | --- |
| [LinearMouse DeviceManager](https://github.com/linearmouse/linearmouse/blob/5590d01fdf1422774e738052b945c7b94cb4c8b8/LinearMouse/Device/DeviceManager.swift), [EventDeviceSnapshot](https://github.com/linearmouse/linearmouse/blob/5590d01fdf1422774e738052b945c7b94cb4c8b8/LinearMouse/Device/EventDeviceSnapshot.swift), [GlobalEventTap](https://github.com/linearmouse/linearmouse/blob/5590d01fdf1422774e738052b945c7b94cb4c8b8/LinearMouse/EventTap/GlobalEventTap.swift) | MIT | Private event sender identity, cached registry mapping, event tap run loop / recovery. Never rely on last-active device alone. |
| [mouse-tweak DeviceMonitor](https://github.com/oleksandr-antonenko/mouse-tweak/blob/0ad47b9178b611bd8acc8e7c97bcbb47ad5c1333/Sources/MouseTweak/DeviceMonitor.swift), [ScrollTap](https://github.com/oleksandr-antonenko/mouse-tweak/blob/0ad47b9178b611bd8acc8e7c97bcbb47ad5c1333/Sources/MouseTweak/ScrollTap.swift) | MIT | Nonexclusive HID observation, horizontal wheel usage, read all scroll deltas before writes. Last-wheel cache can be stale; use bounded unambiguous correlation. |
| [herdr-thumbwheel](https://github.com/coffeemakesmecode/herdr-thumbwheel/blob/c28eed51018d06050b3cfa0c6549c5017c45ac07/Sources/main.swift) | MIT | Options+ horizontal scrolling as input to terminal tab switching. Not device-proof and cooldown is unsuitable for continuous zoom. |
| [LoLiMouse ScrollWheelEvent](https://github.com/fedorananin/lolimouse/blob/41134ccb546ca18ea62d5082692e6eee6c7056a5/Sources/LoLiCore/Events/ScrollWheelEvent.swift) | MIT | Line, point, fixed and raw HID representations; origin marker. No need for broader HID driver. |
| [Neru accessibility zoom](https://github.com/y3owk1n/neru/blob/0aa93678b69ac77fe584ce21b2a6a4534452166e/internal/adapter/platform/darwin/accessibility_zoom_darwin.m) | MIT | Native viewport panning using private SkyLight APIs; changing zoom factor is unproven. Fallback research only. |

For context: [LinearMouse discussion #200](https://github.com/linearmouse/linearmouse/discussions/200) describes device identity limitations. A public event tap alone cannot prove the source of every synthetic scroll. Do not implement fallback based solely on driver PID.

## Exclusions and alternatives

- CalmMouse is MIT at repository level, but [DeviceIdentifier.swift](https://github.com/Malik1942/CalmMouse/blob/9b4d9e9071f42fe2931f9d0b91a2e15fa5b3ff87/Sources/CalmMouse/DeviceIdentifier.swift) identifies borrowed Mac Mouse Fix techniques. Quarantine this file rather than rely on its MIT header. Mac Mouse Fix [custom license](https://github.com/noah-nuebling/mac-mouse-fix/blob/23f4b6aedea2359a6e1b8db383ac94f66614a37c/License) is not approved for porting.
- freespin, ThumbWheelSpaces, mx-master-thumbwheel and zoom-toggle: no explicit compatible license verified; no code copying or source inspection beyond already public permissive reference facts. No proprietary driver reverse engineering.
- Mouse Master Mac and Mousewright: GPL-family; public descriptions/behavior only; no restricted implementation input. Hammerspoon is mixed-license in gesture functionality and unnecessary.
- ScrollToZoom and macmouse focus on app-level zoom; EdgePad on panning; Scroll Reverser on general scroll remapping. These are not exact substitutes. Avoid importing code just because it is permissive.
- OpenLogi [PR #1354](https://github.com/AprilNEA/OpenLogi/pull/1354) concerns app gesture pinch, not the native screen zoom use case.

Discovery covered GitHub repository/code/issue/PR searches including "accessibility zoom" + "thumbwheel", "screen zoom" + "thumb wheel", "kCGSEventZoom" + "horizontal", "SLSSetZoomParametersForDisplay" and events with axis 2; included obscure zero-star repositories and general mouse remappers. No verified standalone free utility offering the exact selected thumbwheel-to-native screen zoom experience was identified. Search absence is not proof of absence.

## Admission procedure

Record source URL, SHA, file, author/copyright, exact license text, intended code/rationale, independent file-level/transitive provenance review, and acceptance decision. Mark adapted portions in implementation and update THIRD_PARTY_NOTICES.md. If lineage is ambiguous, write original code from independent public facts or exclude the technique. If restricted research ever becomes necessary, seek prior maintainer approval and isolate it from implementation agents; only reviewed behavior specifications and authorized black-box evidence may cross. No formal clean-room transfer is required for the currently proposed independent route.

## Implementation provenance decision (2026-12-22, `implement-native-thumbwheel-zoom`)

- **Decision**: Implement WheelSee 0.1.0 as **100% original MIT-licensed Swift and C code** with zero external runtime package dependencies.
- **No upstream source code copied**: Neither LinearMouse, mouse-tweak, herdr-thumbwheel, LoLiMouse, Neru, nor OpenLogi source files were imported.
- **Public factual constants cited**:
  - Apple public CoreGraphics (`CGEvent`, `CGEventTap`, `CGEventPost`), IOKit (`IOHIDManager`, `IOHIDDevice`, `IORegistryEntryGetRegistryEntryID`), AppKit/SwiftUI, and ServiceManagement (`SMAppService.mainApp`) APIs.
  - Apple WebKit `Tools/TestRunnerShared/spi/CoreGraphicsTestSPI.h` (`2b067ff578ade4f1c1278693ab92fa5e28ac9dd4`, Apple © 2016, BSD-2-Clause-style) cited solely for the integer constants: event type field `55`, `kCGSEventZoom = 28`, and `kCGSEventGesture = 29` (excluded).
  - Dynamic `dlsym` probe of `CGEventCopyIOHIDEvent` and `IOHIDEventGetSenderID` isolated inside `Sources/CWheelSeeSPI/` with fail-open fallback.
- **Excluded / quarantined techniques confirmed absent**: Zero use of `CGEventField(87)` / CalmMouse / Mac Mouse Fix techniques, zero use of OpenLogi zoom-fix implementation or referenced reverse-engineering notes, zero GPL/AGPL or unlicensed code.

## Admitted MIT adaptation for Logi Options+ HID++ 2.0 `0x2150` passive observation (2026-12-23)

- **Source**: [MXSwipe](https://github.com/mstallone/mxswipe) (`Sources/MXSwipe/HIDPP.swift`, `Sources/MXSwipe/ThumbWheel.swift`, `Sources/MXSwipe/HIDDevice.swift`, `Sources/MXSwipe/Session.swift`, `Tests/MXSwipeTests/HIDPPPacketTests.swift`)
- **Immutable revision**: `d244902979230e2eb5bd5c99169393fdf01ac0d7`
- **Author / Copyright**: `Copyright (c) 2026 Matt Stallone`
- **License verified at revision**: MIT License (verified in `LICENSE` at `d244902979230e2eb5bd5c99169393fdf01ac0d7`).
- **Companion official protocol documentation**: [Logitech cpg-docs `hidpp20/README.rst`](https://github.com/Logitech/cpg-docs/blob/f9107a4e3190d798f9be8c5d596f255f5e5741d2/hidpp20/README.rst) (`f9107a4e3190d798f9be8c5d596f255f5e5741d2`).
- **Transitive provenance review**: Clean, standalone Swift with zero external dependencies and no restricted/GPL/proprietary headers or mixed lineage; aligns directly with Logitech's public HID++ 2.0 packet framing specification.
- **Selective adaptation & modifications**:
  - Adapted ONLY the minimal HID++ 2.0 packet framing (`HIDPPPacket`), read-only `IRoot.getFeature(0x2150)` discovery with rotating `softwareID`, `0x2150` thumbwheel notification decoder (`HIDPPThumbWheelReport`: signed 16-bit rotation + gesture state `inactive/began/changed/ended`), and nonexclusive `usagePage >= 0xFF00 && maxOutputReportSize >= 20` IOHID interface filtering into `Sources/WheelSeeCore/HIDPPThumbWheel.swift` and `Sources/WheelSeeMacOS/HIDPPThumbWheelObserver.swift`.
  - **Explicitly excluded**: MXSwipe's mouse configuration/diversion writes (`0x2150` function 2 diversion, `0x1B04` Sense Panel diversion, `0x19B0` haptic disable, receiver register `0x00` writes), scroll injection engine, and gesture relay. WheelSee remains strictly read-only and coexists with Logi Options+.
- **Acceptance decision**: **ADMITTED** with MIT copyright and license text recorded in `THIRD_PARTY_NOTICES.md`.

## Admitted RectZones read-only geometry reference (2026-12-30)

MIT, Copyright (c) 2026 Buğra Karaman, pinned
[58ba1b21](https://github.com/RectZones/RectZones/tree/58ba1b21eb542ac31f7c9b86fbdbb8b6fd33282d),
[PR 27](https://github.com/RectZones/RectZones/pull/27) / merge
8f892dd3c60fbc2b6398c6f841ecf672570dd057. The standalone reviewed geometry
implementation uses dynamic SkyLight getter, not an upstream dependency.
Its maintainer demonstrated correct zone hit-testing under full-screen Zoom
at 1.99x and 2.38x on one macOS 15.1 display; pure geometry tests and native
build/static analysis passed. WheelSee uses only read-only ABI, center/factor
geometry and edge-test facts, with stricter input and snapshot validation.
No upstream window placement or logging code, no setters, no permission
bypass. This does not prove scroll retargeting on another OS. See full MIT
notice in THIRD_PARTY_NOTICES.md. Undocumented full-screen mode integer
`closeViewZoomMode=0` is independently reported in
[viewport research](https://pubroot.com/cs/hci/reading-the-macos-accessibility-zoom-viewport-from-com-apple-universalaccess/);
read-only explicit numeric zero is required, no default inference. Apple
[Zoom settings](https://support.apple.com/guide/mac-help/mh40579/mac)
distinguishes full-screen, split and picture-in-picture; native validation
of the mode preference and actual geometry on the supported hardware is pending.

### OpenLogi detection identity (no implementation admission)

Public [OpenLogi packaging metadata](https://github.com/AprilNEA/OpenLogi/blob/718a55ee2ae58e29390be9b948620922463bbc3d/crates/openlogi-desktop/bundle/agent-release/Info.plist)
defines org.openlogi.agent / openlogi-agent; public
[issue 336](https://github.com/AprilNEA/OpenLogi/issues/336) documents its
nested OpenLogiAgent.app path. This is only a process-presence hint, not an
admission to port implementation or claim supported hardware. Existing
driver-source exclusions remain. No OpenLogi/Logitech logos are used; a neutral mouse symbol is sufficient.

### Read-only Scroll Reverser backing event and upgrade reference

Apache-2.0 [Scroll Reverser](https://github.com/pilotmoon/Scroll-Reverser/tree/1ddb2f52e85ded8f994bca7cd95979c86586a55b),
immutable 1ddb2f52e85ded8f994bca7cd95979c86586a55b.
`MouseTap.m:69–153`, `IOKitSPI.h`, `CoreGraphicsSPI.h`: factual
getter, LP64 ABI and independent public/backing delta representations.
`ExecutableWatcher.m`, `AppDelegate.m:439–492`: documented replaced-binary
TCC failure and general file identity/disarm idea. No code copied, no
private HID setter admitted, no auto-relaunch or signing bypass.
Apple open-source
[IOHIDEventTypes.h](https://github.com/apple-oss-distributions/IOHIDFamily/blob/5fbce918205a2cbee3a7b181b5ead23f4475718a/IOHIDFamily/IOHIDEventTypes.h)
identifies factual root scroll field indices X/Y/Z; WebKit public
[getter declaration](https://github.com/WebKit/WebKit/blob/2f7f2a11688698603f8ef12421efd6e3ace72685/Source/WebCore/PAL/pal/spi/ios/IOKitSPIIOS.h).
No kernel/proprietary code imported, no runtime package dependency.

## Optional Sparkle updater (owner-approved research branch)

Sparkle 2.11.2, upstream 436ee087635f9632a2337e3f8ad0d91a6daeff65,
official [SwiftPM artifact](https://github.com/sparkle-project/Sparkle/releases/tag/2.11.2)
SHA-256 0510ce38ba0f7404ea1898c90eb6126990f995fca74e6d0e6145651e5896fa68.
MIT and upstream bundled acknowledgments in licenses/Sparkle-LICENSE.txt.
No source copied; use published API and official binary only. No updater network
activity without explicit valid packaging configuration; production HOLD pending ADR 0007.


## Experimental same-window location reference (2027-01-01)

Pinned BSD-2-Clause-style Apple WebKit header
https://github.com/WebKit/WebKit/blob/2b067ff578ade4f1c1278693ab92fa5e28ac9dd4/Tools/TestRunnerShared/spi/CoreGraphicsTestSPI.h
(Apple Inc., copyright 2016) documents the factual CGEventGetWindowLocation
and CGEventSetWindowLocation ABI and field 51 window ID. No upstream
implementation copied. Field 51 is read-only; private setter modifies only
a proven same-window copy. No recipient authentication or routing-field writes.
Actual macOS 27.2.1 in-memory experiment verifies setter readback, not delivery.
