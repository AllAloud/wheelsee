# Stable signing identity: disposable native probe

Apple [TN3127](https://developer.apple.com/documentation/technotes/tn3127-inside-code-signing-requirements)
explains why ad-hoc code identity follows the particular build and how
mutual designated-requirement checks establish identity continuity.
[ TN2206](https://developer.apple.com/library/archive/technotes/tn2206/_index.html)
explains subsystem-specific policy, self-signed identities and the explicit
code-signing keychain. The distinction matters: a compatible DR does not
prove Gatekeeper acceptance or every privacy subsystem's access policy.

The script creates two distinct small Mach-O bundles with the same
experimental bundle ID but different versions/code, verifies ad-hoc
cross-requirement failure, then generates disposable same-name distinct
self-signed code signing certificates. It uses only a temporary unlocked
keychain and explicit signer keychain; no trust anchor additions, global
security policy or TCC modification. If signing fails without trust, record
that outcome rather than change trust settings. Compare default DR and
different cdhashes both directions, using codesign and SecStaticCode; distinguish
a different certificate with the same name as an adversarial negative.
Gatekeeper and syspolicy assessment are separately reported. No app launch.

Certificate and private key are random per CI runner and destroyed.
No production release identity, package, secret or automatic install is made.
A new ephemeral CI certificate on another run cannot be a stable release
identity. Stable owner-local signing would need that owner to retain their
own identity securely and perform normal one-time grant after switching.

## Physical hold

Hosted CI cannot establish retained Accessibility or Input Monitoring grants.
A future attended owner test should use a distinct harmless test app ID and
same local certificate for A/B distinct bundles; independently grant the actual
services normally, quit A, replace in its own isolated directory with B,
reopen, query live permission APIs and note prompting, then remove only
test grants if desired through normal System Settings. Do not overwrite
WheelSee or touch existing TCC entries. Never treat generic DR match as proof
of a particular service's retention. Ad-hoc-to-cert will require new approval.

## Sparkle

[Official Sparkle setup](https://sparkle-project.org/documentation/) recommends
HTTPS, EdDSA archive signatures, and Developer ID notarization when possible.
Its archive signing key authenticates update bytes, not macOS code identity.
WheelSee's SwiftPM bundle script currently signs ad-hoc and has no embedded
framework/updater. A future Sparkle integration must add its framework,
embed/sign nested code correctly and preserve rpath/symlinks, validate actual
update/relaunch behavior with the chosen identity and Gatekeeper. Keep keys
separate; no private keys in the public repository. No updater work is part of
this experiment. Self-signed releases remain a distribution decision, not
equivalent to notarized Developer ID.
