# Release workflow

Only after an independently reviewed candidate is approved by the maintainer,
push an explicit stable version tag (`vMAJOR.MINOR.PATCH`, for example
`v0.1.0`) from the approved commit. The tag workflow validates OpenSpec,
builds and tests native arm64 and x86_64 executables on matching macOS
runners, verifies both app bundles and DMGs, and prepares a **draft** GitHub
release with two read-only DMG images and `SHA256SUMS.txt`. A failed build blocks the
draft. A rerun may refresh draft assets but will not overwrite a published
release. A maintainer reviews the final evidence and publishes the draft
explicitly; the workflow does not publish or create a tag.

A maintainer can manually run the workflow with a preview version from the Actions tab to exercise the same two builds and verify the DMG artifacts without creating a tag or release. The draft-release job is skipped for these previews.

The generated bundle's short version is taken from the tag, with the CI
run number as the bundle build number. For local development, the defaults
come from Resources/Info.plist. Release packaging requires the app icon and all three menu-bar templates.
Both platform assets include the MIT license and third-party notices. The packaging script builds a compressed read-only DMG with only WheelSee.app and an Applications shortcut as install payload, mounts it read-only, verifies the app signature and compares the complete app contents against the built bundle. Local ZIPs remain available for source builds and optional app notarization, but are not uploaded by the release workflow. The owner-approved initial DMGs are not notarized.

The initial owner-approved distribution is **ad-hoc signed and not
Apple-notarized**; no paid Developer ID membership or signing secrets are
required. Downloaded builds may be blocked by Gatekeeper. Users may build
from source with `./scripts/build-and-test.sh` and
`./scripts/package-app.sh`; don't weaken system-wide security settings.
Developer ID signing and notarization remain optional for future releases.

To verify a downloaded DMG against the released checksum list, place it
beside `SHA256SUMS.txt` and run
`shasum -a 256 WheelSee-<version>-<architecture>.dmg`, comparing the result
with its matching entry. GitHub workflow success proves software build
and packaging, not hardware compatibility or attended qualification.
