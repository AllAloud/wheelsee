/*
 * WheelSeeSPI.c
 * Isolated, guarded native event bridge for WheelSee.
 * MIT License — see LICENSE and THIRD_PARTY_NOTICES.md.
 */

#include "WheelSeeSPI.h"

#if defined(__APPLE__)

#include <CoreFoundation/CoreFoundation.h>
#include <dispatch/dispatch.h>
#include <dlfcn.h>

typedef CFTypeRef _Nullable (*WheelSeeCGEventCopyIOHIDEventFn)(CGEventRef _Nonnull event);
typedef uint64_t (*WheelSeeIOHIDEventGetSenderIDFn)(CFTypeRef _Nonnull hidEvent);

static WheelSeeCGEventCopyIOHIDEventFn gCopyIOHIDEvent = NULL;
static WheelSeeIOHIDEventGetSenderIDFn gGetSenderID = NULL;
static bool gHasIOHIDSenderBridge = false;

static void wheelSeeSPIResolveSymbolsOnce(void) {
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        void *copySym = dlsym(RTLD_DEFAULT, "CGEventCopyIOHIDEvent");
        void *senderSym = dlsym(RTLD_DEFAULT, "IOHIDEventGetSenderID");
        if (copySym != NULL && senderSym != NULL) {
            gCopyIOHIDEvent = (WheelSeeCGEventCopyIOHIDEventFn)copySym;
            gGetSenderID = (WheelSeeIOHIDEventGetSenderIDFn)senderSym;
            gHasIOHIDSenderBridge = true;
        }
    });
}

bool wheelSeeSPIHasIOHIDEventSenderBridge(void) {
    wheelSeeSPIResolveSymbolsOnce();
    return gHasIOHIDSenderBridge;
}

uint64_t wheelSeeSPIReadIOHIDEventSenderID(CGEventRef _Nonnull event) {
    wheelSeeSPIResolveSymbolsOnce();
    if (!gHasIOHIDSenderBridge || event == NULL) {
        return 0ULL;
    }
    CFTypeRef hidEvent = gCopyIOHIDEvent(event);
    if (hidEvent == NULL) {
        return 0ULL;
    }
    uint64_t senderID = gGetSenderID(hidEvent);
    CFRelease(hidEvent);
    return senderID;
}

uint64_t wheelSeeSPIReadFieldSenderID(CGEventRef _Nonnull event) {
    if (event == NULL) {
        return 0ULL;
    }
    int64_t raw = CGEventGetIntegerValueField(event, (CGEventField)kWheelSeeCGEventFieldSenderID);
    return raw > 0 ? (uint64_t)raw : 0ULL;
}

int64_t wheelSeeSPIReadEventTypeField(CGEventRef _Nonnull event) {
    if (event == NULL) {
        return 0LL;
    }
    return CGEventGetIntegerValueField(event, (CGEventField)kWheelSeeCGEventFieldEventType);
}

CGEventRef _Nullable wheelSeeSPICreateNativeZoomEvent(
    CGEventSourceRef _Nullable source,
    bool isContinuous,
    int32_t primaryDelta,
    double fixedPtDelta,
    int64_t originMarker,
    WheelSeeZoomConstructStatus * _Nullable outStatus
) {
    if (primaryDelta == 0 && fixedPtDelta == 0.0) {
        if (outStatus != NULL) {
            *outStatus = WheelSeeZoomConstructZeroDelta;
        }
        return NULL;
    }

    CGScrollEventUnit unit = isContinuous ? kCGScrollEventUnitPixel : kCGScrollEventUnitLine;
    CGEventRef event = CGEventCreateScrollWheelEvent2(source, unit, 1, primaryDelta, 0, 0);
    if (event == NULL) {
        if (outStatus != NULL) {
            *outStatus = WheelSeeZoomConstructNullEvent;
        }
        return NULL;
    }

    /* Ensure zero modifiers and phaseless, single-axis vertical scroll payload. */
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
    CGEventSetIntegerValueField(event, (CGEventField)kWheelSeeCGEventFieldEventType, kWheelSeeCGSEventZoom);
    int64_t verifiedType = CGEventGetIntegerValueField(event, (CGEventField)kWheelSeeCGEventFieldEventType);
    if (verifiedType != kWheelSeeCGSEventZoom) {
        CFRelease(event);
        if (outStatus != NULL) {
            *outStatus = WheelSeeZoomConstructStampFailed;
        }
        return NULL;
    }

    if (outStatus != NULL) {
        *outStatus = WheelSeeZoomConstructOK;
    }
    return event;
}

#endif /* defined(__APPLE__) */
