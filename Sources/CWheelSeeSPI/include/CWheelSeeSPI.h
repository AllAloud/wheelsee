#ifndef CWHEELSEE_SPI_H
#define CWHEELSEE_SPI_H

#include <stdbool.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

// Independently documented integer constants referenced from Apple WebKit
// Tools/TestRunnerShared/spi/CoreGraphicsTestSPI.h (commit 2b067ff578ade4f1c1278693ab92fa5e28ac9dd4,
// Apple Inc., BSD-2-Clause-style license). No upstream code is copied here.
// These are private platform values, not a public Apple API contract.
static const uint32_t WS_CGEVENT_FIELD_EVENT_TYPE = 55;
static const int64_t WS_CGS_EVENT_ZOOM = 28;
static const int64_t WS_CGS_EVENT_GESTURE = 29;

// Unique user-data origin tag stamped onto WheelSee-created events to prevent
// recursive capture ("WSZM" + version 1).
static const int64_t WS_ORIGIN_MARKER_MAGIC = 0x57535A4D00000001LL;

#if defined(__APPLE__)
#include <CoreGraphics/CoreGraphics.h>

/// Returns the raw CoreGraphics event type stored in private field 55,
/// or -1 if `event` is NULL.
int64_t ws_cgevent_get_raw_event_type(CGEventRef _Nullable event);

/// Stamps native macOS Zoom event type (28) into private field 55 of `event`,
/// then reads the field back to confirm the assignment took effect.
/// Note: A `true` return value only confirms field mutation succeeded; it does
/// NOT prove that macOS Accessibility Zoom visually magnified the screen.
bool ws_cgevent_stamp_native_zoom_type(CGEventRef _Nullable event);

/// Performs a side-effect-free in-memory self-check by creating a dummy scroll
/// event, stamping type 28 via field 55, reading it back, and releasing the
/// event without posting it.
bool ws_spi_zoom_field_self_check(void);

/// Dynamically probes availability of `CGEventCopyIOHIDEvent` and
/// `IOHIDEventGetSenderID` via `dlsym`. Safe if either symbol is absent.
bool ws_spi_sender_id_available(void);

/// Reads the IORegistry sender ID associated with `event` using the dynamically
/// resolved `CGEventCopyIOHIDEvent` and `IOHIDEventGetSenderID` symbols.
/// Returns 0 if unavailable, NULL, or if the event has no hardware sender ID.
uint64_t ws_cgevent_copy_sender_id(CGEventRef _Nullable event);

#else

bool ws_spi_zoom_field_self_check(void);
bool ws_spi_sender_id_available(void);

#endif

#ifdef __cplusplus
}
#endif

#endif /* CWHEELSEE_SPI_H */
