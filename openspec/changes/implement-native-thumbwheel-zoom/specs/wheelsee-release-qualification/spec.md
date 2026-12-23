## ADDED Requirements

### Requirement: Physical feasibility before compatibility claims
A candidate SHALL demonstrate real native full-screen magnification on MX Master 4 with safe selected-wheel attribution before final UI implementation is treated as qualified. Full coexistence with Logitech Options+ (via passive read-only HID++ 2.0 `0x2150` thumbwheel observation) and driver-free Logi Bolt SHALL be verified on the owner's MX Master 4; Bluetooth SHALL be tested if practical, while OpenLogi and additional mouse models are not first-release blockers and remain explicitly `NOT RUN` unless tested.

#### Scenario: Qualified physical configuration
- **WHEN** a specific combination is claimed to be supported
- **THEN** the qualification receipt records immutable revision, Mac and macOS build, mouse, transport, driver/version/settings, actual visible zoom, precision, isolation and recovery outcomes

#### Scenario: Missing or unsuccessful cell
- **WHEN** an intended transport/driver combination is unverified or cannot prove safe attribution or native magnification
- **THEN** the cell is recorded NOT RUN or FAIL and is not advertised as supported

### Requirement: Automated independent safety evidence
The code SHALL include deterministic classification and native-adapter/lifecycle tests and reproducible macOS build/CI checks, separate from attended device tests.

#### Scenario: Mixed-event fixtures
- **WHEN** at least 10,000 mixed deterministic fixture classifications run
- **THEN** zero unexpected captures, recursive events or changed non-target events occur, including stale/ambiguous identities and permission failures

#### Scenario: Physical repeat and recovery
- **WHEN** a qualified release candidate is tested in the supported matrix
- **THEN** at least 1,000 deliberate alternating events across cells produce zero unintended captures and stuck input, with per-cell counts and recovery evidence recorded

### Requirement: Measured resource and responsiveness evidence
WheelSee SHALL keep the event callback bounded and avoid synchronous registry, file and network operations in the hot path. Release qualification SHALL report measured p50/p95/p99 callback duration, idle CPU and memory/queue behavior, with the initial budgets and methodology in the hardware plan.

#### Scenario: Release-mode measurements
- **WHEN** the candidate is tested on the reference Mac
- **THEN** p95 callback time targets below 1 ms, idle process CPU targets at most 0.5% over 10 minutes, and a one-hour mixed soak demonstrates bounded queue and stable memory after warm-up; deviations are documented and explicitly reviewed rather than concealed

### Requirement: Permissive provenance and truthful packaging
The original implementation SHALL be MIT, and any adapted implementation SHALL have reviewed file-level provenance and compatible notices. Release artifacts SHALL contain no restricted/private code, data, credentials or undocumented runtime dependencies. By explicit maintainer decision for WheelSee 0.1.0, ad-hoc signing (`CODESIGN_IDENTITY="-"`) is an approved free-distribution policy without requiring paid Apple Developer membership, provided the artifact is clearly labeled as ad-hoc signed and not Apple-notarized, Gatekeeper behavior and reproducible source-build instructions are documented honestly, and optional Developer ID signing/notarization support is preserved without recommending weakening system security.

#### Scenario: Before distribution
- **WHEN** a release is considered
- **THEN** the immutable candidate, test results, hardware support matrix, notices, app bundle, build instructions and signing/notarization disposition are audited, and any missing gate is stated explicitly

#### Scenario: Release authority
- **WHEN** implementation and qualification are complete
- **THEN** publication, tags and OpenSpec archival await explicit maintainer approval; readme claims match demonstrated evidence
