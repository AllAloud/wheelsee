#include "CWheelSeeSPI.h"

#include <CoreFoundation/CoreFoundation.h>
#include <dispatch/dispatch.h>
#include <dlfcn.h>

typedef CFTypeRef _Nullable (*WheelSeeCGEventCopyIOHIDEventFn)(CGEventRef _Nonnull);
typedef uint64_t (*WheelSeeIOHIDEventGetSenderIDFn)(CFTypeRef _Nonnull);

static WheelSeeCGEventCopyIOHIDEventFn g_copy_iohid_event = NULL;
static WheelSeeIOHIDEventGetSenderIDFn g_get_sender_id = NULL;

static void wheelsee_spi_resolve_symbols(void) {
    static dispatch_once_t once_token;
    dispatch_once(&once_token, ^{
        void *cg_handle = dlopen(
            "/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics",
            RTLD_LAZY | RTLD_NOLOAD
        );
        if (cg_handle == NULL) {
            cg_handle = dlopen(
                "/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics",
                RTLD_LAZY
            );
        }
        if (cg_handle != NULL) {
            g_copy_iohid_event = (WheelSeeCGEventCopyIOHIDEventFn)dlsym(
                cg_handle,
                "CGEventCopyIOHIDEvent"
            );
        }
        if (g_copy_iohid_event == NULL) {
            g_copy_iohid_event = (WheelSeeCGEventCopyIOHIDEventFn)dlsym(
                RTLD_DEFAULT,
                "CGEventCopyIOHIDEvent"
            );
        }

        void *iokit_handle = dlopen(
            "/System/Library/Frameworks/IOKit.framework/IOKit",
            RTLD_LAZY | RTLD_NOLOAD
        );
        if (iokit_handle == NULL) {
            iokit_handle = dlopen(
                "/System/Library/Frameworks/IOKit.framework/IOKit",
                RTLD_LAZY
            );
        }
        if (iokit_handle != NULL) {
            g_get_sender_id = (WheelSeeIOHIDEventGetSenderIDFn)dlsym(
                iokit_handle,
                "IOHIDEventGetSenderID"
            );
        }
        if (g_get_sender_id == NULL) {
            g_get_sender_id = (WheelSeeIOHIDEventGetSenderIDFn)dlsym(
                RTLD_DEFAULT,
                "IOHIDEventGetSenderID"
            );
        }
    });
}

int64_t wheelsee_spi_get_event_type_field(CGEventRef _Nonnull event) {
    return CGEventGetIntegerValueField(event, (CGEventField)WHEELSEESPI_EVENT_TYPE_FIELD);
}

bool wheelsee_spi_stamp_zoom_event(CGEventRef _Nonnull event) {
    CGEventSetIntegerValueField(
        event,
        (CGEventField)WHEELSEESPI_EVENT_TYPE_FIELD,
        WHEELSEESPI_EVENT_TYPE_ZOOM
    );
    int64_t verify = CGEventGetIntegerValueField(
        event,
        (CGEventField)WHEELSEESPI_EVENT_TYPE_FIELD
    );
    return verify == WHEELSEESPI_EVENT_TYPE_ZOOM;
}

bool wheelsee_spi_copy_sender_id(CGEventRef _Nonnull event, uint64_t * _Nonnull out_sender_id) {
    *out_sender_id = 0ULL;
    wheelsee_spi_resolve_symbols();
    if (g_copy_iohid_event == NULL || g_get_sender_id == NULL) {
        return false;
    }

    CFTypeRef hid_event = g_copy_iohid_event(event);
    if (hid_event == NULL) {
        return false;
    }

    uint64_t sender_id = g_get_sender_id(hid_event);
    CFRelease(hid_event);

    if (sender_id == 0ULL) {
        return false;
    }

    *out_sender_id = sender_id;
    return true;
}

WheelSeeSPICapabilities wheelsee_spi_probe_capabilities(void) {
    wheelsee_spi_resolve_symbols();

    bool roundtrip_ok = false;
    CGEventRef test_event = CGEventCreateScrollWheelEvent2(
        NULL,
        kCGScrollEventUnitPixel,
        1,
        1,
        0,
        0
    );
    if (test_event != NULL) {
        roundtrip_ok = wheelsee_spi_stamp_zoom_event(test_event);
        CFRelease(test_event);
    }

    WheelSeeSPICapabilities caps;
    caps.has_copy_iohid_event = (g_copy_iohid_event != NULL);
    caps.has_iohid_event_get_sender_id = (g_get_sender_id != NULL);
    caps.zoom_field_roundtrip_ok = roundtrip_ok;
    return caps;
}
