# WheelSee engineering and agent guide

English artifacts; MIT; native macOS Swift. Read README, docs/product-strategy.md, docs/architecture.md, openspec/adr, docs/research/source-admission.md and the active OpenSpec change before implementation. WheelSee serves one narrow accessibility need: a selected horizontal mouse wheel controls the system's native screen zoom, without keyboard modifiers.

## Authority and workflow

- Inspect git status and concurrent work. Use isolated branches/worktrees. OpenSpec is normative for active work; proposal/design/spec/tasks are the single plan. Use OpenSpec 1.13.0 as the foundation, `openspec new change <id>`, `openspec validate --all --strict`. Apply approved scope only. Prefix implementation commits with the change ID. Check tasks only with evidence. Archive only after complete qualification and explicit maintainer acceptance.
- Prioritize a disposable macOS feasibility probe before UI development. Treat device attribution, output delivery, driver coexistence and OS compatibility as unknown until actual hardware test evidence. Do not implement an unrelated fallback merely to report success.
- Prefer public Apple APIs, minimal native Swift and no runtime third-party dependencies except the explicitly owner-admitted optional, pinned Sparkle updater. The private event bridge is optional until qualified; isolate it, probe availability and fail open. No kernel extensions, privileged helpers, SIP changes, hidden preferences changes or keyboard injection.
- Never intercept more than necessary. No keylogging, screenshots, telemetry, device serial publication, account, networking (except explicit opt-in publisher update checks), background server or polling loop. Do not log personal input streams. Require explicit activation and a reliable accessible stop path. Never silently swallow ambiguous events. Preserve normal input, built-in trackpad, other mice and native zoom shortcuts.
- Do not install or alter drivers, Accessibility/monitoring permissions, login items or native zoom settings on a user's Mac without their knowledge and approval. Real-device testing must be attended; use modest bounded changes with restoration and manual stop. Do not test untrusted PRs on a personal machine.
- Keep `THIRD_PARTY_NOTICES.md` and the source-admission ledger accurate. No GPL/AGPL, proprietary, no-license, ambiguous or mixed-provenance source, tests, assets or snippets in implementation. Behavioral public docs and authorized black-box testing only. MIT/Apache/BSD references require file-level review and notices before copying; prefer independently written code informed by public APIs and documented facts. Do not access proprietary reverse-engineering notes.
- No publication, tagging, App Store distribution, new paid services, outreach or downstream changes without explicit approval. No claiming supported devices/OS versions, zero overhead, or seamless behavior from automated tests alone.

## Validation

- Documentation-only: `openspec validate --all --strict --no-interactive`, `git diff --check` and verify documentation links.
- Runtime: SwiftPM deterministic core tests, real macOS build/test with the selected Xcode/Swift versions, warnings-as-errors where supported, app packaging checks, accessibility and privacy review, and manual hardware qualification per docs/qualification/hardware-test-plan.md. The initial change must establish exact reproducible commands and CI.
- Evidence must name immutable revision, Mac model/architecture, macOS build, mouse model, transport, driver/version/configuration, test counts, raw measurement method and failures. No checkbox closure for skipped or simulated hardware tests. Record pending gates as HOLD, not acceptance.
