# ADR 0004: MIT and file-level source admission

Status: Accepted direction
Date: 2026-12-22

Decision: MIT for original WheelSee implementation. Prefer independent Swift built from documented APIs and publicly documented facts. Permissive upstream source may be selectively adapted only with exact revision/file/license/copyright and provenance verification, notices and no additional incompatible dependencies. No imported restricted code, disassembly, assets or fixtures. Behavioral public documentation and authorized black-box reference only for restricted tools.

Consequences: file-level mixed lineage is excluded even if repository license looks permissive. Maintain source-admission ledger and notices. No separate full clean-room operation is needed for the initial route; if future restricted research is justified, obtain explicit approval and isolate it with reviewed neutral behavior specification before implementation.
