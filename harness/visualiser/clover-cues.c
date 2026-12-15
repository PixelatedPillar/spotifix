// From the repository root, compile with cc harness/visualiser/clover-cues.c -o clover-cues
#include "../../tweak/Sources/Shared/ShaderPort/SGPortCue.h"
#include <assert.h>
#include <stdio.h>

static void check(SGPortCue cue, bool resting, long delayMs) {
    assert(cue.resting == resting);
    assert(cue.delayMs == delayMs);
}

int main(void) {
    // Intro, including a negative position from the lyric offset.
    check(SGPortCueAt(-250, false, 0, true, 1000, 4000), true, 1250);
    check(SGPortCueAt(-250, false, 0, false, 0, 4000), true, -1);

    // A short pause or exactly two break intervals needs just one wake.
    check(SGPortCueAt(1000, true, 2000, true, 3000, 4000), false, 2000);
    check(SGPortCueAt(1000, true, 2000, true, 10000, 4000), false, 9000);
    check(SGPortCueAt(6001, true, 2000, true, 10000, 4000), false, 3999);

    // Overlapping vocals keep the same handoff time even after a seek.
    check(SGPortCueAt(1000, true, 5000, true, 3000, 4000), false, 4000);
    check(SGPortCueAt(3000, true, 5000, true, 3000, 4000), false, 2000);
    check(SGPortCueAt(4999, true, 5000, true, 3000, 4000), false, 1);

    // A long pause goes directly from the gap card to the next lead.
    check(SGPortCueAt(1000, true, 2000, true, 10001, 4000), false, 5001);
    check(SGPortCueAt(6000, true, 2000, true, 10001, 4000), false, 1);
    check(SGPortCueAt(6001, true, 2000, true, 10001, 4000), true, 4000);
    check(SGPortCueAt(10000, true, 2000, true, 10001, 4000), true, 1);

    // One transition to the outro, then no timer.
    check(SGPortCueAt(10001, true, 12000, false, 0, 4000), false, 6000);
    check(SGPortCueAt(16001, true, 12000, false, 0, 4000), true, -1);
    puts("Clover card cues passed");
    return 0;
}
