#ifndef WHEELSEESPI_H
#define WHEELSEESPI_H

#include <stdbool.h>
#include <stdint.h>
#include <CoreGraphics/CoreGraphics.h>

#ifdef __cplusplus
extern "C" {
#endif

/*
 * Independently documented constants from Apple's permissive WebKit source:
 *   Repository: WebKit/WebKit @ 2b067ff578ade4f1c1278693ab92fa5e28ac9dd4
 *   File: Tools/TestRunnerShared/spi/CoreGraphicsTestSPI.h
 *   Copyright (C) 2016 Apple Inc. (BSD-2-Clause)
 *
 * Field 55 stores the CGEvent type; 28 corresponds to kCGSEventZoom.
 * These are private platform values with no public API contract. WheelSee
 * isolates all accesses here, verifies round-trip behavior before use, and
 * fails open whenever unavailable.
 */
static const uint32_t WHEELSEESPI_EVENT_TYPE_FIELD = 55U;
static const int64_t WHEELSEESPI_EVENT_TYPE_ZOOM = 28LL;

typedef struct {
    bool has_copy_iohid_event;
    bool has_iohid_event_get_sender_id;
    bool zoom_field_roundtrip_ok;
} WheelSeeSPICapabilities;

/// Probes dynamic SPI symbol availability and tests a local, unposted
/// scroll event round-trip for event type field 55 = 28.
WheelSeeSPICapabilities wheelsee_spi_probe_capabilities(void);

/// Reads the raw integer value of event type field 55 from a CGEvent.
int64_t wheelsee_spi_get_event_type_field(CGEventRef _Nonnull event);

/// Stamps native Accessibility Zoom type (28) into event type field (55)
/// and verifies read-back equals 28. Returns false if stamping fails.
bool wheelsee_spi_stamp_zoom_event(CGEventRef _Nonnull event);

/// Resolves the 64-bit IORegistryEntryID sender identity attached to a CGEvent
/// via dynamically looked-up CGEventCopyIOHIDEvent + IOHIDEventGetSenderID.
/// Returns true and writes a non-zero sender ID on success; otherwise writes 0
/// and returns false.
bool wheelsee_spi_copy_sender_id(CGEventRef _Nonnull event, uint64_t * _Nonnull out_sender_id);

#ifdef __cplusplus
}
#endif

#endif /* WHEELSEESPI_H */
