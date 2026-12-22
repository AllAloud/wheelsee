/*
 * WheelSeeSPI.h
 * Isolated, guarded CoreGraphics/IOHID private constant and symbol bridge.
 *
 * Original WheelSee code is licensed under the MIT License.
 *
 * Factual numeric constants kWheelSeeCGEventFieldEventType (55) and
 * kWheelSeeCGSEventZoom (28) are independently documented in Apple's WebKit
 * Tools/TestRunnerShared/spi/CoreGraphicsTestSPI.h (BSD-2-Clause,
 * Copyright (C) 2016 Apple Inc.). See THIRD_PARTY_NOTICES.md.
 */

#ifndef WHEELSEESPI_H
#define WHEELSEESPI_H

#include <stdbool.h>
#include <stdint.h>

#if defined(__APPLE__)
#include <CoreGraphics/CoreGraphics.h>

#ifdef __cplusplus
extern "C" {
#endif

/* Independently documented CoreGraphics event type field & native Zoom type */
static const uint32_t kWheelSeeCGEventFieldEventType = 55U;
static const int64_t kWheelSeeCGSEventZoom = 28LL;
static const int64_t kWheelSeeCGSEventGesture = 29LL;

/* Optional CoreGraphics integer field carrying IOHID sender registry ID */
static const uint32_t kWheelSeeCGEventFieldSenderID = 87U;

/* Origin marker written to kCGEventSourceUserData to prevent recursion */
static const int64_t kWheelSeeOriginMarker = 0x575345455A4F4F4DLL; /* "WSEEZOOM" */

typedef enum {
    WheelSeeZoomConstructOK = 0,
    WheelSeeZoomConstructNullEvent = 1,
    WheelSeeZoomConstructStampFailed = 2,
    WheelSeeZoomConstructZeroDelta = 3,
} WheelSeeZoomConstructStatus;

/*
 * Probes whether CGEventCopyIOHIDEvent and IOHIDEventGetSenderID can be
 * dynamically resolved in the current macOS process without linking private
 * frameworks. Safe to call repeatedly (memoized via dispatch_once).
 */
bool wheelSeeSPIHasIOHIDEventSenderBridge(void);

/*
 * Reads the IOKit sender registry ID via dynamically resolved
 * CGEventCopyIOHIDEvent + IOHIDEventGetSenderID.
 * Returns 0 if unavailable or if the event has no underlying IOHIDEvent.
 */
uint64_t wheelSeeSPIReadIOHIDEventSenderID(CGEventRef _Nonnull event);

/*
 * Reads the integer value of CoreGraphics field 87 (sender registry ID).
 * Returns 0 if absent or non-positive.
 */
uint64_t wheelSeeSPIReadFieldSenderID(CGEventRef _Nonnull event);

/*
 * Reads CoreGraphics field 55 (underlying CGS event type).
 */
int64_t wheelSeeSPIReadEventTypeField(CGEventRef _Nonnull event);

/*
 * Constructs a fresh, phaseless, modifier-free vertical scroll CGEvent carrying
 * the requested normalized displacement, tagged with originMarker in
 * kCGEventSourceUserData, and stamped with kWheelSeeCGSEventZoom (28) via
 * field 55. Verifies field-55 readback before returning; returns NULL on any
 * construction or verification failure so the caller fails open.
 *
 * Caller owns the returned CGEventRef (CFRelease / ARC bridge).
 */
CGEventRef _Nullable wheelSeeSPICreateNativeZoomEvent(
    CGEventSourceRef _Nullable source,
    bool isContinuous,
    int32_t primaryDelta,
    double fixedPtDelta,
    int64_t originMarker,
    WheelSeeZoomConstructStatus * _Nullable outStatus
);

#ifdef __cplusplus
}
#endif

#endif /* defined(__APPLE__) */
#endif /* WHEELSEESPI_H */
