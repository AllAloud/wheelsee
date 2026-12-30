## 1. Signing and provenance

- [x] 1.1 Record exact admitted Sparkle package and upstream license.
- [x] 1.2 Run disposable native no-trust-change signing probe; record the actual result.
- [ ] 1.3 Qualify persistent self-signed code identity without changes on a recipient Mac; obtain exact same-cert/wrong-cert mutual requirement evidence or document HOLD.

## 2. Updater integration

- [x] 2.1 Implement explicit optional framework/config and narrow candidate policy.
- [x] 2.2 Integrate manual/opt-in update controls and termination disarm.
- [ ] 2.3 Native tests and both architecture bundle verification; actual updater check entry point fixtures.
- [ ] 2.4 Actual signed archive/feed valid, tampered, downgraded and wrong-architecture update fixture tests; authenticated install and relaunch in disposable macOS environment.
- [ ] 2.5 Qualify protected production release workflow, persistent keys and rollback/rotation procedure; no production secrets before owner approval.
- [ ] 2.6 Actual Mac permission-retention, Gatekeeper and accessibility first-launch/upgrade experience; no publication before owner sign-off.
