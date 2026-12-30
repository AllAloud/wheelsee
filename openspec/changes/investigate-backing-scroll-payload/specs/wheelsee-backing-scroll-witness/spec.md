## ADDED Requirements

### Requirement: Read-only diagnostic payload witness
WheelSee SHALL distinguish a readable backing root scroll payload from
missing symbols, absent backing, unsupported type and invalid values,
without modifying any backing HID data.

#### Scenario: Selected phased horizontal copy
- **WHEN** explicit routing diagnostics observes an already selected copy
- **THEN** compare backing X/Y/Z before and after public neutralization,
  original versus returned copy and retained object identity
- **AND** retain aggregate counts only, never addresses, input history or values
- **AND** unavailable results SHALL NOT be treated as zero payload or deep-copy proof.

### Requirement: Stop interception after executable replacement
WheelSee SHALL disarm its existing tap and prevent recovery in the same
process if the running app executable has been replaced or removed.

#### Scenario: On-disk replacement
- **WHEN** file notification, existing health check or exceptional tap recovery
  detects executable identity change
- **THEN** remove interception and retain saved feature intent
- **AND** show a quit-and-reopen instruction; never silently relaunch or modify TCC.
