#import "../harness-fail.h"
#import "Shared/MixDJ/MixDJPlaybackIdentity.h"
#import "Shared/MixDJ/EchoPlaylist.h"

int main(void) {
    @autoreleasepool {
        NSDictionary *draft = SGEchoDraft(@{@"name": @"Focus", @"reply": @"Here is a mix.", @"songs": @[
            @" PinkPantheress | Break It Off ", @"pinkpantheress|break it off", @"bad", NSNull.null,
            @"Sade | Kiss of Life", @"Björk | Jóga", @"https://example.org | URL"]});
        NSArray *songs = draft[@"songs"];
        HARNESS_CHECK(songs.count == 3);
        HARNESS_CHECK([draft[@"reply"] isEqual:@"Here is a mix."]);
        HARNESS_CHECK([songs[0][1] isEqual:@"Break It Off"]);
        HARNESS_CHECK(!SGEchoDraft(@{@"name": NSNull.null}));
        HARNESS_CHECK(!SGEchoDraft(@{@"name": @"Oops", @"songs": @[@"A | B"]}));

        NSString *identifier = @"0123456789abcdefghijkl";
        NSDictionary *track = @{@"id": identifier, @"name": @"Joga", @"artists": @[@{@"name": @"Björk"}]};
        NSMutableDictionary *match = [track mutableCopy];
        NSDictionary *response = @{@"tracks": @{@"items": @[NSNull.null, match]}};
        HARNESS_CHECK([SGEchoMatchedURI(response, songs[2]) isEqual:@"spotify:track:0123456789abcdefghijkl"]);
        match[@"artists"] = @[@{@"name": @"Another artist"}];
        HARNESS_CHECK(!SGEchoMatchedURI(response, songs[2]));
        match[@"artists"] = track[@"artists"];
        match[@"id"] = @"bad/id";
        HARNESS_CHECK(!SGEchoMatchedURI(response, songs[2]));
        match[@"id"] = identifier;
        match[@"is_playable"] = @NO;
        HARNESS_CHECK(!SGEchoMatchedURI(response, songs[2]));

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
