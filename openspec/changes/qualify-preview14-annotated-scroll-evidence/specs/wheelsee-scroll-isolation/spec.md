## ADDED Requirements
### Requirement: Attended annotated-session aggregate observation
The investigation SHALL separate primary routing counts from an optional
late passive observer and logical application offsets, without claiming
per-event matching or recording raw user input.

#### Scenario: Start a bounded diagnostic
- **WHEN** the user explicitly starts the existing scroll isolation test
- **THEN** the active filter SHALL retain its existing interception behavior
- **AND** a listen-only annotated-session observer MAY count fixed axis and phase buckets under the current verified driver source and other sources for at most 45 seconds
- **AND** creation failure or interruption SHALL be visible without altering active input.

#### Scenario: End, expiration or invalidation
- **WHEN** the session expires, stops, or the active generation, permission or driver context is invalidated
- **THEN** aggregate recording SHALL cease and the observer SHALL stop, preserving only the summary for the current session.

#### Scenario: Ambiguous duplicate or target
- **WHEN** only proximity, source PID, direction, sender identity, or aggregate count implies overlap
- **THEN** the existing fail-open policy SHALL remain unchanged
- **AND** the investigation SHALL NOT suppress an alleged duplicate without independent trustworthy per-event identity.

#### Scenario: Distinguish native viewport and document movement
- **WHEN** the user rolls either wheel over the owned offline fixture
- **THEN** the fixture SHALL expose logical offsets and aggregate axis-presence/movement counts for each pane
- **AND** it SHALL NOT record or transmit event sequences, delta values, pointer position, keys, times or content.
