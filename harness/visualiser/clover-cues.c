// From the repository root, compile with cc harness/visualiser/clover-cues.c -o clover-cues
#include "../../tweak/Sources/Shared/ShaderPort/SGPortCue.h"
#include <assert.h>
#include <stdio.h>

static void check(SGPortCue cue, bool resting, long delayMs) {
    assert(cue.resting == resting);
    assert(cue.delayMs == delayMs);
}

int main(void) {
    // Intro, normal cue, overlapping voices, instrumental break and late handoff.
    assert(SGPortCueStart(false, true, 0, 0, 0, 4000) == 0);
    assert(SGPortCueStart(true, false, 1000, 900, 2000, 4000) == 1000);
    assert(SGPortCueStart(true, false, 3000, 5000, 6000, 4000) == 5000);
    assert(SGPortCueStart(true, true, 3000, 5000, 6000, 4000) == 10001);
    assert(SGPortCueStart(true, true, 3000, 11000, 6000, 4000) == 11000);

    // A normal position report leaves the timer alone. A seek can move the
    // song backwards relative to its clock even if the reported position grew.
    SGPortCueClock playing = {5500, 100., 1.5};
    assert(!SGPortCueMoved(playing, 104., 11500));
    assert(!SGPortCueMoved(playing, 104., 11460));
    assert(SGPortCueMoved(playing, 104., 11700));
    assert(SGPortCueMoved(playing, 104., 9000));
    assert(SGPortCueMoved(playing, 104., 1300));
    SGPortCueClock paused = {5500, 100., 0};
    assert(!SGPortCueMoved(paused, 180., 5500));
    assert(SGPortCueMoved(paused, 180., 5499));
    assert(SGPortCueMoved(paused, 180., 5900));
    SGPortCueClock loading = {-1, 100., 1};
    assert(!SGPortCueMoved(loading, 101., -1));
    assert(SGPortCueMoved(loading, 101., 0));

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
