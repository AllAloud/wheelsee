## ADDED Requirements

### Requirement: Explicit authenticated software updates

WheelSee SHALL use only the admitted pinned Sparkle implementation when explicitly configured, verify signed feeds and archives, reject non-HTTPS, non-increasing and incompatible architecture items, and avoid sending system profiling information.

#### Scenario: No updater configuration

- **WHEN** a source build or package omits valid update configuration
- **THEN** no updater is started and no update requests are sent.

#### Scenario: Wrong architecture or stale update

- **WHEN** a selected feed item has the wrong architecture suffix or a build version not greater than the installed version
- **THEN** WheelSee rejects the update without installing it.

### Requirement: User-controlled update lifecycle

Manual checks SHALL be available in configured builds. Automatic checks and installation SHALL be opt-in, and stop of interception SHALL precede app termination for an update.

#### Scenario: Install and restart

- **WHEN** an authenticated update causes process termination
- **THEN** the old process disarms input interception and the fresh process independently checks permissions and restores only verified user intent.

### Requirement: Honest publisher identity

Release signing SHALL use a deliberately managed persistent publisher identity, preserve bundle identity, and disclose any Gatekeeper and TCC limitations. No trust or privacy permission mutation is permitted.

#### Scenario: Identity validation unavailable

- **WHEN** code signing or mutual designated-requirement validation fails
- **THEN** publication remains on HOLD without a claim of stable grants.
