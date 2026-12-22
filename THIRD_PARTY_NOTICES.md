# Third-party notices

WheelSee's implementation is 100% original MIT-licensed Swift and C code with zero third-party runtime package dependencies.

## Referenced public factual constants (no upstream source copied)

- **Apple WebKit `Tools/TestRunnerShared/spi/CoreGraphicsTestSPI.h`**
  - Immutable revision: `2b067ff578ade4f1c1278693ab92fa5e28ac9dd4`
  - Copyright: Copyright (C) 2016 Apple Inc. All rights reserved.
  - License observed in file: BSD-2-Clause-style terms.
  - Usage: Cited solely as independent public documentation for the private CoreGraphics event type field integer (`55`) and native Zoom event type integer (`28`, distinct from gesture type `29`). No WebKit source code, headers, or comments are copied into WheelSee.

## Admission policy

The [source admission ledger](docs/research/source-admission.md) records research candidates and their provenance status; it is not an unconditional reuse authorization. If any permissive upstream source is ever selectively adapted in the future, its immutable revision, file path, governing license and copyright, modifications, dependency closure, and full license/notice text MUST be recorded here prior to merge.

The MIT license applies to original WheelSee work. Referenced upstream projects retain their respective licenses.
