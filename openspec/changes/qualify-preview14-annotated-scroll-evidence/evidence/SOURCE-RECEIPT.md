# Source-only research receipt

Base d941217 (preview 13 runtime). No Mac settings, active app, private
input, or driver mutated. User's physical report on build 13 remains open.

The offline synthetic two-pane HTML was tested in a development Chromium
browser, not on the user's OS. Both panes started centered with all counts
zero. Programmatic wheel input on the owned fixture only:

- Left negative horizontal: x -63.0, y 0.0, document x movement 1,
  horizontal wheel callback 1, right all zero.
- Reset, right vertical: x 0.0, y 71.0, document y movement 1,
  vertical wheel callback 1, left all zero.
- External HTTP(S) requests 0.

These results qualify fixture logic only, not real mouse interception.
The distinct Swift aggregate and macOS in-memory observer/expiry tests are
authored but have not run: this execution environment does not have Swift,
and the owner's physical machine was not used for compilation. OpenSpec
1.13.0 emitted "Change 'qualify-preview14-annotated-scroll-evidence' is
valid", but complete command settlement was denied due potential external
telemetry. No retry or workaround performed. Final strict gate pending.
No private SPI write, active route or duplicate suppression policy change;
the existing single-source/overlap guard remains in place. Exact physical
duplicate identity is not available in the current public API.
