#pragma once
#import "Redesigned/Kit/SGRFocus.h"

// Keep the live controls, landscape player and settings preview in sync.
static inline NSString *SGRTransportPlaySymbol(BOOL paused) {
    if (SGRFocus()) return paused ? @"play.circle.fill" : @"pause.circle.fill";
    return paused ? @"play.fill" : @"pause.fill";
}

static inline NSString *SGRTransportSkipSymbol(BOOL forward) {
    if (SGRFocus()) return forward ? @"forward.end.fill" : @"backward.end.fill";
    return forward ? @"forward.fill" : @"backward.fill";
}
