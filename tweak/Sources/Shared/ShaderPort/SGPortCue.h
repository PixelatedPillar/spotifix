#pragma once

#include <stdbool.h>

typedef struct {
    bool resting;
    long delayMs;
} SGPortCue;

// Keep the clock that scheduled this card, even in the outro where there is
// no next wake. A later report can be a seek, including while paused.
typedef struct {
    long positionMs;
    double sampledAt;
    double rate;
} SGPortCueClock;

static inline bool SGPortCueMoved(SGPortCueClock clock, double now, long positionMs) {
    if (clock.positionMs < 0 || positionMs < 0) return (clock.positionMs < 0) != (positionMs < 0);
    if (clock.rate == 0) return positionMs != clock.positionMs;
    double expected = clock.positionMs + (now - clock.sampledAt) * clock.rate * 1000.;
    double drift = positionMs - expected;
    return drift <= -50. || drift >= 50.;
}

// Phase follows the visible handoff, even when a backing vocal started
// earlier. Instrumental cards take over one millisecond after the break.
static inline long SGPortCueStart(bool hasLine, bool resting, long start,
                                   long previousEnd, long sungEnd, long breakMs) {
    if (!hasLine) return 0;
    long handoff = start > previousEnd ? start : previousEnd;
    long restAt = sungEnd + breakMs + 1;
    return resting && restAt > handoff ? restAt : handoff;
}

// The caller supplies the lead chosen by SGKaraokeLeadLine. A lyric card
// changes only when the lead changes or a gap or outro begins.
static inline SGPortCue SGPortCueAt(long position, bool hasLine, long sungEnd,
                                    bool hasNext, long nextStart, long breakMs) {
    long change = hasNext ? nextStart : position;
    bool resting = !hasLine;
    if (hasLine && (!hasNext || nextStart - sungEnd > 2 * breakMs)) {
        // Use the whole gap so the previous line stays hidden until the next one.
        long restAt = sungEnd + breakMs + 1;
        resting = position >= restAt;
        if (!resting) change = restAt;
    } else if (hasLine && nextStart < sungEnd) {
        // The earlier voice keeps the lead throughout an overlap.
        change = sungEnd;
    }
    return (SGPortCue){resting, change > position ? change - position : -1};
}
