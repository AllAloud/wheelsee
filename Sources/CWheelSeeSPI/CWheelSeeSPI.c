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
        return -1;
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

bool ws_spi_zoom_field_self_check(void) {
    CGEventRef testEvent = CGEventCreateScrollWheelEvent2(
        NULL,
        kCGScrollEventUnitPixel,
        1,
        0,
        0,
        0
    );
    if (testEvent == NULL) {
        return false;
    }
    bool ok = ws_cgevent_stamp_native_zoom_type(testEvent);
    CFRelease(testEvent);
    return ok;
}

bool ws_spi_sender_id_available(void) {
    ws_resolve_sender_spi_once();
    return g_sender_spi_available;
}

uint64_t ws_cgevent_copy_sender_id(CGEventRef _Nullable event) {
    if (event == NULL) {
        return 0;
    }
    ws_resolve_sender_spi_once();
    if (!g_sender_spi_available || g_copy_iohid_event == NULL || g_get_sender_id == NULL) {
        return 0;
    }
    CFTypeRef hidEvent = g_copy_iohid_event(event);
    if (hidEvent == NULL) {
        return 0;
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
