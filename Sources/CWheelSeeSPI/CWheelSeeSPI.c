/*
 * CWheelSeeSPI.c
 * Isolated, guarded native event bridge for WheelSee.
 * MIT License — see LICENSE and THIRD_PARTY_NOTICES.md.
 */

#include "CWheelSeeSPI.h"

#if defined(__APPLE__)
#include <CoreFoundation/CoreFoundation.h>
#include <dispatch/dispatch.h>
#include <dlfcn.h>
#include <math.h>

/* ABI and center semantics referenced from MIT RectZones PR #27, revision
 * 8f892dd3c60fbc2b6398c6f841ecf672570dd057. See THIRD_PARTY_NOTICES.md.
 * Read-only bridge; run exclusively off the event tap. */
typedef int (*ws_zoom_connection_fn)(void);
typedef int (*ws_zoom_read_fn)(int, CGPoint *, double *, bool *);

bool ws_spi_read_zoom_geometry(CGPoint *center, double *factor) {
    static ws_zoom_connection_fn connection = NULL;
    static ws_zoom_read_fn read_geometry = NULL;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        void *library = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY);
        if (library == NULL) return;
        connection = (ws_zoom_connection_fn)dlsym(library, "CGSMainConnectionID");
        read_geometry = (ws_zoom_read_fn)dlsym(library, "CGSGetZoomParameters");
    });
    if (connection == NULL || read_geometry == NULL || center == NULL || factor == NULL) return false;
    *center = CGPointMake(NAN, NAN);
    *factor = NAN;
    bool smoothed = false;
    return read_geometry(connection(), center, factor, &smoothed) == 0
        && isfinite(center->x) && isfinite(center->y) && isfinite(*factor);
}

/* Factual ABI from Apple WebKit CoreGraphicsTestSPI.h, pinned
 * 2b067ff578ade4f1c1278693ab92fa5e28ac9dd4, BSD-2-Clause-style.
 * No implementation copied; no window/PID routing-field writes. */
typedef CGPoint (*ws_window_location_get_fn)(CGEventRef);
typedef void (*ws_window_location_set_fn)(CGEventRef, CGPoint);
static ws_window_location_get_fn g_window_location_get = NULL;
static ws_window_location_set_fn g_window_location_set = NULL;
static void ws_resolve_window_location(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        g_window_location_get = (ws_window_location_get_fn)dlsym(RTLD_DEFAULT, "CGEventGetWindowLocation");
        g_window_location_set = (ws_window_location_set_fn)dlsym(RTLD_DEFAULT, "CGEventSetWindowLocation");
    });
}
bool ws_spi_read_window_location(CGEventRef event, CGPoint *point) {
    if (!event || !point) return false;
    ws_resolve_window_location();
    if (!g_window_location_get) return false;
    *point = g_window_location_get(event);
    return isfinite(point->x) && isfinite(point->y);
}
bool ws_spi_set_window_location(CGEventRef copy, CGPoint point) {
    if (!copy || !isfinite(point.x) || !isfinite(point.y)) return false;
    ws_resolve_window_location();
    if (!g_window_location_get || !g_window_location_set) return false;
    g_window_location_set(copy, point);
    CGPoint observed = g_window_location_get(copy);
    return observed.x == point.x && observed.y == point.y;
}

typedef CFTypeRef _Nullable (*ws_CGEventCopyIOHIDEvent_fn)(CGEventRef _Nonnull event);
typedef uint64_t (*ws_IOHIDEventGetSenderID_fn)(CFTypeRef _Nonnull hidEvent);

static ws_CGEventCopyIOHIDEvent_fn g_copy_iohid_event = NULL;
static ws_IOHIDEventGetSenderID_fn g_get_sender_id = NULL;
static bool g_sender_spi_available = false;

static void ws_resolve_sender_spi_once(void) {
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        void *copySym = dlsym(RTLD_DEFAULT, "CGEventCopyIOHIDEvent");
        void *senderSym = dlsym(RTLD_DEFAULT, "IOHIDEventGetSenderID");
        if (copySym != NULL && senderSym != NULL) {
            g_copy_iohid_event = (ws_CGEventCopyIOHIDEvent_fn)copySym;
            g_get_sender_id = (ws_IOHIDEventGetSenderID_fn)senderSym;
            g_sender_spi_available = true;
        } else {
            g_copy_iohid_event = NULL;
            g_get_sender_id = NULL;
            g_sender_spi_available = false;
        }
    });
}

/* Factual root scroll fields: Apple IOHIDFamily-701.60.2
 * (5fbce918205a2cbee3a7b181b5ead23f4475718a), IOHIDEventTypes.h.
 * LP64 getter ABI referenced from Apache-2.0 Scroll-Reverser
 * 1ddb2f52e85ded8f994bca7cd95979c86586a55b IOKitSPI.h.
 * No source copied; no setter resolved or called. */
typedef uint32_t (*ws_hid_type_fn)(CFTypeRef);
typedef double (*ws_hid_float_fn)(CFTypeRef, uint32_t);
static ws_hid_type_fn g_hid_type = NULL;
static ws_hid_float_fn g_hid_float = NULL;

static void ws_resolve_backing_getters_once(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        g_hid_type = (ws_hid_type_fn)dlsym(RTLD_DEFAULT, "IOHIDEventGetType");
        g_hid_float = (ws_hid_float_fn)dlsym(RTLD_DEFAULT, "IOHIDEventGetFloatValue");
    });
}

WSBackingScrollStatus ws_spi_read_backing_scroll(CGEventRef event,
    double *x, double *y, double *z) {
    if (event == NULL || x == NULL || y == NULL || z == NULL) return WSBackingInvalid;
    *x = NAN; *y = NAN; *z = NAN;
    ws_resolve_sender_spi_once();
    ws_resolve_backing_getters_once();
    if (g_copy_iohid_event == NULL || g_hid_type == NULL || g_hid_float == NULL)
        return WSBackingUnavailable;
    CFTypeRef backing = g_copy_iohid_event(event);
    if (backing == NULL) return WSBackingAbsent;
    const uint32_t scrollType = 6;
    if (g_hid_type(backing) != scrollType) {
        CFRelease(backing);
        return WSBackingOtherType;
    }
    const uint32_t base = scrollType << 16;
    *x = g_hid_float(backing, base);
    *y = g_hid_float(backing, base | 1u);
    *z = g_hid_float(backing, base | 2u);
    CFRelease(backing);
    return isfinite(*x) && isfinite(*y) && isfinite(*z) ? WSBackingReadable : WSBackingInvalid;
}

bool ws_spi_compare_backing_identity(CGEventRef original, CGEventRef copy, bool *sameObject) {
    if (original == NULL || copy == NULL || sameObject == NULL) return false;
    *sameObject = false;
    ws_resolve_sender_spi_once();
    if (g_copy_iohid_event == NULL) return false;
    CFTypeRef a = g_copy_iohid_event(original);
    CFTypeRef b = g_copy_iohid_event(copy);
    bool readable = a != NULL && b != NULL;
    if (readable) *sameObject = a == b;
    if (a != NULL) CFRelease(a);
    if (b != NULL) CFRelease(b);
    return readable;
}

int64_t ws_cgevent_get_raw_event_type(CGEventRef _Nullable event) {
    if (event == NULL) {
        return -1LL;
    }
    return CGEventGetIntegerValueField(event, (CGEventField)WS_CGEVENT_FIELD_EVENT_TYPE);
}

bool ws_cgevent_stamp_native_zoom_type(CGEventRef _Nullable event) {
    if (event == NULL) {
        return false;
    }
    CGEventSetIntegerValueField(event, (CGEventField)WS_CGEVENT_FIELD_EVENT_TYPE, WS_CGS_EVENT_ZOOM);
    int64_t verified = CGEventGetIntegerValueField(event, (CGEventField)WS_CGEVENT_FIELD_EVENT_TYPE);
    return verified == WS_CGS_EVENT_ZOOM;
}

CGEventRef _Nullable ws_cgevent_create_native_zoom(
    CGEventSourceRef _Nullable source,
    bool isContinuous,
    int32_t primaryDelta,
    double fixedPtDelta,
    int64_t originMarker,
    WSZoomConstructStatus * _Nullable outStatus
) {
    if (primaryDelta == 0 && fixedPtDelta == 0.0) {
        if (outStatus != NULL) {
            *outStatus = WSZoomConstructZeroDelta;
        }
        return NULL;
    }

    CGScrollEventUnit unit = isContinuous ? kCGScrollEventUnitPixel : kCGScrollEventUnitLine;
    CGEventRef event = CGEventCreateScrollWheelEvent2(source, unit, 1, primaryDelta, 0, 0);
    if (event == NULL) {
        if (outStatus != NULL) {
            *outStatus = WSZoomConstructNullEvent;
        }
        return NULL;
    }

    /* Zero modifiers; phaseless single-axis vertical scroll payload. */
    CGEventSetFlags(event, (CGEventFlags)0);
    CGEventSetIntegerValueField(event, kCGScrollWheelEventIsContinuous, isContinuous ? 1LL : 0LL);
    CGEventSetIntegerValueField(event, kCGScrollWheelEventScrollPhase, 0LL);
    CGEventSetIntegerValueField(event, kCGScrollWheelEventMomentumPhase, 0LL);
    CGEventSetIntegerValueField(event, kCGScrollWheelEventDeltaAxis2, 0LL);
    CGEventSetIntegerValueField(event, kCGScrollWheelEventPointDeltaAxis2, 0LL);
    CGEventSetDoubleValueField(event, kCGScrollWheelEventFixedPtDeltaAxis2, 0.0);
    CGEventSetIntegerValueField(event, kCGScrollWheelEventDeltaAxis3, 0LL);
    CGEventSetIntegerValueField(event, kCGScrollWheelEventPointDeltaAxis3, 0LL);
    CGEventSetDoubleValueField(event, kCGScrollWheelEventFixedPtDeltaAxis3, 0.0);

    if (isContinuous) {
        CGEventSetIntegerValueField(event, kCGScrollWheelEventPointDeltaAxis1, (int64_t)primaryDelta);
        CGEventSetDoubleValueField(event, kCGScrollWheelEventFixedPtDeltaAxis1, fixedPtDelta);
    } else {
        CGEventSetIntegerValueField(event, kCGScrollWheelEventDeltaAxis1, (int64_t)primaryDelta);
        CGEventSetDoubleValueField(event, kCGScrollWheelEventFixedPtDeltaAxis1, fixedPtDelta);
    }

    /* Mark origin before stamping so WheelSee's tap never re-processes its own events. */
    CGEventSetIntegerValueField(event, kCGEventSourceUserData, originMarker);

    /* Stamp native Zoom event type (28) via field 55 and verify readback. */
    if (!ws_cgevent_stamp_native_zoom_type(event)) {
        CFRelease(event);
        if (outStatus != NULL) {
            *outStatus = WSZoomConstructStampFailed;
        }
        return NULL;
    }

    if (outStatus != NULL) {
        *outStatus = WSZoomConstructOK;
    }
    return event;
}

bool ws_spi_zoom_field_self_check(void) {
    WSZoomConstructStatus status = WSZoomConstructNullEvent;
    CGEventRef testEvent = ws_cgevent_create_native_zoom(
        NULL,
        true,
        1,
        1.0,
        WS_ORIGIN_MARKER_MAGIC,
        &status
    );
    if (testEvent == NULL || status != WSZoomConstructOK) {
        if (testEvent != NULL) {
            CFRelease(testEvent);
        }
        return false;
    }
    int64_t marker = CGEventGetIntegerValueField(testEvent, kCGEventSourceUserData);
    int64_t rawType = ws_cgevent_get_raw_event_type(testEvent);
    CFRelease(testEvent);
    return marker == WS_ORIGIN_MARKER_MAGIC && rawType == WS_CGS_EVENT_ZOOM;
}

bool ws_spi_sender_id_available(void) {
    ws_resolve_sender_spi_once();
    return g_sender_spi_available;
}

uint64_t ws_cgevent_copy_sender_id(CGEventRef _Nullable event) {
    if (event == NULL) {
        return 0ULL;
    }
    ws_resolve_sender_spi_once();
    if (!g_sender_spi_available || g_copy_iohid_event == NULL || g_get_sender_id == NULL) {
        return 0ULL;
    }
    CFTypeRef hidEvent = g_copy_iohid_event(event);
    if (hidEvent == NULL) {
        return 0ULL;
    }
    uint64_t senderID = g_get_sender_id(hidEvent);
    CFRelease(hidEvent);
    return senderID;
}

#else

bool ws_spi_zoom_field_self_check(void) {
    return false;
}

bool ws_spi_sender_id_available(void) {
    return false;
}

#endif
