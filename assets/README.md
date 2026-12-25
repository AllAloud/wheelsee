# WheelSee identity

The original WheelSee mark combines an eye and a scroll-wheel pupil, representing native screen magnification controlled by a thumbwheel. Mint accents contrast against deep navy, and the silhouette is designed to remain legible at small icon sizes. The SVG is editable. The documentation PNG and dedicated macOS app mark use the same original design. The icon files are licensed under the repository MIT license.

- `wheelsee-mark.svg`: source vector art
- `wheelsee-mark.png`: 1024 × 1024 transparent PNG for GitHub and documentation
- `WheelSeeAppIcon.svg` / `WheelSeeAppIcon.png`: dedicated transparent-corner, shadow-free app icon; the stronger eye remains legible at Finder sizes.
- `WheelSee.icns`: generated at packaging time from the transparent PNG by Apple's native `iconutil`; each standard 1x/2x representation is decoded and checked for transparent corners. This avoids hand-encoded ICNS compatibility problems in Finder. The PNG is rasterized from the SVG.

## Menu-bar artwork

The 18-point monochrome template icons adapt automatically to the macOS menu bar appearance. An outlined eye (disabled), filled eye (active) and exclamation pupil (attention) remain distinct without relying on color. Each template has an editable SVG and 72 × 72 transparent PNG.

[Menu-bar icon design preview](menu-bar-states.png) (illustration, not an app screenshot).

## Real screenshots

Add an actual screenshot from the final candidate (menu-bar status and calibration/settings panel). Use a clean desktop without personal files, names, notifications or device identifiers. A short demonstration of a thumbwheel adjusting native screen Zoom would also be useful. Avoid mock screenshots or unsupported claims. Add meaningful alt text to README images.
