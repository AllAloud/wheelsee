# Disposable Sparkle install and relaunch qualification (2026-12-30)

Candidate: research/sparkle-install-relaunch at 85be37f5de3991a951ec1963f205122a15c708b3, derived from updater implementation c589029c7f0adf5b328714e131ae8cf42cc08bea. [Run 52786959568](https://github.com/AllAloud/wheelsee/actions/runs/52786959568), Intel job 163390029584 completed SUCCESS. Source fixture is `scripts/research/probe-sparkle-install.sh` and `sparkle-install-probe.m` at that exact candidate. No production app or key is used.

## Independent log verification

- 16:03:12Z: `4005 The update is improperly signed and could not be validated. Please try again later or contact the app developer.REAL_INSTALL tampered_archive_rejected old_executable_unchanged`. The fixture downloaded the archive, required a selected update, and verified neither the ready-to-install nor relaunch marker existed, and the old executable SHA-256 remained equal to the original.
- 16:03:16Z: `REAL_INSTALL valid_archive_installed_and_relaunched exact_binary_match old_termination_callback_observed`. The fixture required the fresh process marker containing `6`, actual installed `CFBundleVersion == 6`, new executable SHA-256 identical to the staged build, observed old app's actual AppKit termination callback, and `codesign --verify --deep --strict` successful. Thus this is actual replacement and relaunch, not merely a metadata test.
- ARM job 163390030295 canceled before runner acquisition (runner ID 0, no execution steps); annotation records hosted arm64 capacity. Targeted attempt 2 requested; no failure of code inferred.

## Updater implementation qualification

Exact c589029c7f0adf5b328714e131ae8cf42cc08bea: [52777719984](https://github.com/AllAloud/wheelsee/actions/runs/52777719984) both architectures passed actual signed update metadata acceptance, modified archive negative, tampered feed negative and downgrade negative. Ordinary native build/test/package [52777720147](https://github.com/AllAloud/wheelsee/actions/runs/52777720147) passed both architectures following ARM allocation retry. OpenSpec [52777719885](https://github.com/AllAloud/wheelsee/actions/runs/52777719885) passed.

## Limits

Ad-hoc disposable dummy app with authenticated EdDSA feed and archive; local loopback HTTP uses temporary fixture-only ATS allowance; no production release feed or credential. Its successful reinstall does not establish persistent publisher code identity, end-user Gatekeeper or Accessibility/Input Monitoring permission retention. Signing experiment [52776443182](https://github.com/AllAloud/wheelsee/actions/runs/52776443182) established ad-hoc build mismatch and no stable self-signed identity available without signer trust; separate publisher-only code-signing trust experiment [52776867339](https://github.com/AllAloud/wheelsee/actions/runs/52776867339) timed out on Intel and had ARM runner cancellation. No owner Mac, TCC database, permission setting, trust root, or actual WheelSee app was altered. Production remains HOLD.
