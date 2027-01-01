# Third-party notices

Ordinary WheelSee builds have zero third-party runtime package dependencies. Explicit updater-enabled builds include the pinned Sparkle framework. Original WheelSee code is licensed under the MIT License (see `LICENSE`). Selectively adapted MIT-licensed code and referenced public factual constants are documented below.

## Selectively adapted MIT-licensed source

- **MXSwipe** (`https://github.com/mstallone/mxswipe`)
  - Immutable revision: `d244902979230e2eb5bd5c99169393fdf01ac0d7`
  - Reviewed files: `Sources/MXSwipe/HIDPP.swift`, `Sources/MXSwipe/ThumbWheel.swift`, `Sources/MXSwipe/HIDDevice.swift`, `Sources/MXSwipe/Session.swift`, `Tests/MXSwipeTests/HIDPPPacketTests.swift`
  - Adapted into: `Sources/WheelSeeCore/HIDPPThumbWheel.swift`, `Sources/WheelSeeMacOS/HIDPPThumbWheelObserver.swift`, and corresponding unit tests in `Tests/WheelSeeCoreTests/`
  - Scope of adaptation: HID++ 2.0 packet framing, rotating software-ID reply matching, `0x2150` thumbwheel notification decoding (signed 16-bit rotation and gesture state), and nonexclusive HID++ vendor-interface filtering. All mouse configuration/diversion writes, haptic control, and scroll-injection code from MXSwipe are intentionally omitted so WheelSee remains strictly read-only alongside Logi Options+.
  - License and copyright notice:

```text
MIT License

Copyright (c) 2026 Matt Stallone

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

## Referenced public factual documentation (no upstream source copied)

- **Logitech HID++ 2.0 Documentation (`Logitech/cpg-docs` `hidpp20/README.rst`)**
  - Immutable revision: `f9107a4e3190d798f9be8c5d596f255f5e5741d2`
  - Usage: Official public documentation of HID++ 2.0 short (`0x10`, 7-byte) and long (`0x11`, 20-byte) packet structure, `IRoot` (`0x0000`) `GetFeature`, and `softwareID` reply scoping.
- **Apple WebKit `Tools/TestRunnerShared/spi/CoreGraphicsTestSPI.h`**
  - Immutable revision: `2b067ff578ade4f1c1278693ab92fa5e28ac9dd4`
  - Copyright: Copyright (C) 2016 Apple Inc. All rights reserved.
  - License observed in file: BSD-2-Clause-style terms.
  - Usage: Cited solely as independent public documentation for the private CoreGraphics event type field integer (`55`) and native Zoom event type integer (`28`, distinct from gesture type `29`). No WebKit source code, headers, or comments are copied into WheelSee.

## Admission policy

The [source admission ledger](docs/research/source-admission.md) records research candidates and their provenance status; it is not an unconditional reuse authorization. If any permissive upstream source is ever selectively adapted in the future, its immutable revision, file path, governing license and copyright, modifications, dependency closure, and full license/notice text MUST be recorded here prior to merge.

The MIT license applies to original WheelSee work. Referenced upstream projects retain their respective licenses.

## Optional experimental zoom geometry reference

- **RectZones** (https://github.com/RectZones/RectZones), immutable current reference
  `58ba1b21eb542ac31f7c9b86fbdbb8b6fd33282d`; introducing
  [PR #27](https://github.com/RectZones/RectZones/pull/27), merge
  `8f892dd3c60fbc2b6398c6f841ecf672570dd057`.
- Reviewed `src/main.m`, `src/rzcore.m`, `tests/rzcore_tests.m`, `LICENSE`.
  Independently written WheelSee read-only native bridge and stricter full-screen
  mapping in `Sources/CWheelSeeSPI/`, `Sources/WheelSeeCore/VerticalLocationPolicy.swift`,
  `Sources/WheelSeeMacOS/VerticalZoomGeometrySampler.swift` and geometry tests
  use the documented upstream ABI, viewport math and two measured edge cases.
  No window placement, input capture, logging or other RectZones implementation
  is imported. No runtime package dependency.
- MIT license text from the pinned upstream follows:

```text
MIT License

Copyright (c) 2026 Buğra Karaman

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.

```

## Read-only diagnostic and update lifecycle references (no copying)

Apache-2.0 Scroll Reverser, immutable
`1ddb2f52e85ded8f994bca7cd95979c86586a55b`:
`MouseTap.m`, `IOKitSPI.h`, `CoreGraphicsSPI.h`, `ExecutableWatcher.m`,
`AppDelegate.m`. Referenced only for ABI facts, separate backing scroll
axes, and documented replaced-binary TCC behavior. Independent implementation,
no upstream code, no HID mutation or relaunch.
Apple IOHIDFamily public source `5fbce918205a2cbee3a7b181b5ead23f4475718a`
(`IOHIDEventTypes.h`) and WebKit public SPI header
`2f7f2a11688698603f8ef12421efd6e3ace72685` (`IOKitSPIIOS.h`):
factual field offsets/type getter declaration only, no code copied.

## Optional software updater

Sparkle 2.11.2 (MIT and bundled third-party notices), upstream commit `436ee087635f9632a2337e3f8ad0d91a6daeff65`, official SwiftPM binary SHA-256 `0510ce38ba0f7404ea1898c90eb6126990f995fca74e6d0e6145651e5896fa68`. See [upstream release](https://github.com/sparkle-project/Sparkle/releases/tag/2.11.2) and `licenses/Sparkle-LICENSE.txt`. No updater source is copied; the binary is bundled only when explicitly configured.


## Experimental window-local coordinate reference (no copying)

Apple WebKit CoreGraphicsTestSPI.h, pinned
2b067ff578ade4f1c1278693ab92fa5e28ac9dd4, Apple Inc. copyright 2016,
BSD-2-Clause-style (notice below): factual CGEventGetWindowLocation /
CGEventSetWindowLocation declarations and read-only window field 51 only.
Independent implementation, no upstream implementation or recipient spoofing.

Copyright (C) 2016 Apple Inc. All rights reserved.

Redistribution and use in source and binary forms, with or without
modification, are permitted provided that the following conditions
are met:
1. Redistributions of source code must retain the above copyright
   notice, this list of conditions and the following disclaimer.
2. Redistributions in binary form must reproduce the above copyright
   notice, this list of conditions and the following disclaimer in the
   documentation and/or other materials provided with the distribution.

THIS SOFTWARE IS PROVIDED BY APPLE INC. AND ITS CONTRIBUTORS "AS IS"
AND ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO,
THE IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR
PURPOSE ARE DISCLAIMED. IN NO EVENT SHALL APPLE INC. OR ITS CONTRIBUTORS
BE LIABLE FOR ANY DIRECT, INDIRECT, INCIDENTAL, SPECIAL, EXEMPLARY, OR
CONSEQUENTIAL DAMAGES (INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF
SUBSTITUTE GOODS OR SERVICES; LOSS OF USE, DATA, OR PROFITS; OR BUSINESS
INTERRUPTION) HOWEVER CAUSED AND ON ANY THEORY OF LIABILITY, WHETHER IN
CONTRACT, STRICT LIABILITY, OR TORT (INCLUDING NEGLIGENCE OR OTHERWISE)
ARISING IN ANY WAY OUT OF THE USE OF THIS SOFTWARE, EVEN IF ADVISED OF
THE POSSIBILITY OF SUCH DAMAGE.
