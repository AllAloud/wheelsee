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
