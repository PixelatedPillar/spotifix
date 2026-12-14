#import "../harness-fail.h"
#import "Shared/MixDJ/MixDJPlaybackIdentity.h"

int main(void) {
    @autoreleasepool {
        NSString *song = @"spotify:track:0123456789abcdefghijkl";
        NSString *playlist = @"spotify:playlist:1234567890abcdefghijkl";
        SGMixDJPlaybackIdentity pick = {song, @"q1", playlist};
        SGMixDJPlaybackIdentity playing = {[song mutableCopy], @"q1", playlist};
        SGMixDJPlaybackIdentity none = {nil, nil, nil};

        HARNESS_CHECK(SGMixDJMatchesPlayingPick(YES, NO, pick, playing));
        HARNESS_CHECK(!SGMixDJMatchesPlayingPick(NO, NO, pick, playing));
        HARNESS_CHECK(!SGMixDJMatchesPlayingPick(YES, YES, pick, playing));
        HARNESS_CHECK(!SGMixDJMatchesPlayingPick(YES, NO, none, playing));
        HARNESS_CHECK(!SGMixDJMatchesPlayingPick(YES, NO, pick, none));

        // A listener queues another copy, then switches Echo back on while it plays.
        playing.entry = @"q2";
        HARNESS_CHECK(!SGMixDJMatchesPlayingPick(NO, NO, pick, playing));
        HARNESS_CHECK(!SGMixDJMatchesPlayingPick(YES, NO, pick, playing));
        playing.entry = @"q1";
        HARNESS_CHECK(SGMixDJMatchesPlayingPick(YES, NO, pick, playing));
        playing.context = @"spotify:playlist:abcdefghijkl1234567890";
        HARNESS_CHECK(!SGMixDJMatchesPlayingPick(YES, NO, pick, playing));

        // An absent UID or context alone is not evidence of a new copy.
        playing.entry = nil;
        playing.context = nil;
        HARNESS_CHECK(SGMixDJMatchesPlayingPick(YES, NO, pick, playing));
        playing.uri = @"spotify:track:abcdefghijkl0123456789";
        HARNESS_CHECK(!SGMixDJMatchesPlayingPick(YES, NO, pick, playing));
    }
    return 0;
}
