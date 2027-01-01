/*
 * CWheelSeeSPI.h
 * Isolated, guarded CoreGraphics / IOHID private constant and symbol bridge.
 *
 * Original WheelSee code is licensed under the MIT License.
 *
 * Factual integer constants WS_CGEVENT_FIELD_EVENT_TYPE (55),
 * WS_CGS_EVENT_ZOOM (28), and WS_CGS_EVENT_GESTURE (29) are independently
 * documented in Apple WebKit Tools/TestRunnerShared/spi/CoreGraphicsTestSPI.h
 * (commit 2b067ff578ade4f1c1278693ab92fa5e28ac9dd4, Apple Inc., BSD-2-Clause-style).
 * No upstream source code is copied. See THIRD_PARTY_NOTICES.md.
 */

#ifndef CWHEELSEE_SPI_H
#define CWHEELSEE_SPI_H

#include <stdbool.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

static const uint32_t WS_CGEVENT_FIELD_EVENT_TYPE = 55U;
static const int64_t WS_CGS_EVENT_ZOOM = 28LL;
static const int64_t WS_CGS_EVENT_GESTURE = 29LL;

/* Unique user-data origin tag ("WSEEZOOM") stamped on WheelSee-generated events. */
static const int64_t WS_ORIGIN_MARKER_MAGIC = 0x575345455A4F4F4DLL;

typedef enum {
    WSZoomConstructOK = 0,
    WSZoomConstructZeroDelta = 1,
    WSZoomConstructNullEvent = 2,
    WSZoomConstructStampFailed = 3,
    WSZoomConstructUnsupportedPlatform = 4
} WSZoomConstructStatus;

#if defined(__APPLE__)
#include <CoreFoundation/CoreFoundation.h>
#include <CoreGraphics/CoreGraphics.h>

/// Optional diagnostic only: distinguish missing symbols, absent backing,
/// non-scroll backing and finite root scroll values. Never writes HID data.
typedef enum {
    WSBackingUnavailable = 0,
    WSBackingAbsent = 1,
    WSBackingOtherType = 2,
    WSBackingInvalid = 3,
    WSBackingReadable = 4
} WSBackingScrollStatus;
WSBackingScrollStatus ws_spi_read_backing_scroll(CGEventRef _Nonnull event,
    double * _Nonnull x, double * _Nonnull y, double * _Nonnull z);

/// Compare retained backing objects while both references are alive.
/// Returns false if either is absent or SPI unavailable. A different pointer
/// does not prove deep-copy storage isolation.
bool ws_spi_compare_backing_identity(CGEventRef _Nonnull original, CGEventRef _Nonnull copy,
    bool * _Nonnull sameObject);

/// Read-only optional zoom geometry, no setter; false on unavailable/failure.
bool ws_spi_read_zoom_geometry(CGPoint * _Nonnull center, double * _Nonnull factor);

/// Optional private window-local coordinates; no recipient mutation or event posting.
bool ws_spi_read_window_location(CGEventRef _Nonnull event, CGPoint * _Nonnull point);
/// Caller must pass an owned copy and independently verify same recipient; readback only.
bool ws_spi_set_window_location(CGEventRef _Nonnull copy, CGPoint point);

/// Returns the raw CoreGraphics event type stored in private field 55,
/// or -1 if `event` is NULL.
int64_t ws_cgevent_get_raw_event_type(CGEventRef _Nullable event);

/// Stamps native macOS Zoom event type (28) into private field 55 of `event`,
/// then reads the field back to confirm the assignment took effect.
/// Note: `true` confirms field assignment only; it does NOT prove visual zoom.
bool ws_cgevent_stamp_native_zoom_type(CGEventRef _Nullable event);

/// Constructs a fresh, phaseless, modifier-free vertical scroll CGEvent carrying
/// the normalized displacement, marks `kCGEventSourceUserData` with `originMarker`,
/// stamps native Zoom type (28) via field 55, and verifies field-55 readback.
/// Returns NULL on any error so callers fail open without consuming source input.
/// Caller owns the returned CGEventRef (ARC-managed in Swift via CF_RETURNS_RETAINED).
CGEventRef _Nullable ws_cgevent_create_native_zoom(
    CGEventSourceRef _Nullable source,
    bool isContinuous,
    int32_t primaryDelta,
    double fixedPtDelta,
    int64_t originMarker,
    WSZoomConstructStatus * _Nullable outStatus
) CF_RETURNS_RETAINED;

/// Performs a side-effect-free in-memory self-check: constructs a dummy native
/// zoom event, verifies field 55 == 28 and origin marker, and releases it
/// without posting.
bool ws_spi_zoom_field_self_check(void);

/// Dynamically probes availability of `CGEventCopyIOHIDEvent` and
/// `IOHIDEventGetSenderID` via `dlsym`. Safe if either symbol is absent.
bool ws_spi_sender_id_available(void);

/// Reads the IOKit sender registry ID associated with `event` using the
/// dynamically resolved `CGEventCopyIOHIDEvent` + `IOHIDEventGetSenderID` bridge.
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
