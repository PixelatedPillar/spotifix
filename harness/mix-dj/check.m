#import "../harness-fail.h"
#import "Shared/MixDJ/MixDJPlaybackIdentity.h"
#import "Shared/MixDJ/EchoPlaylist.h"
#import "Shared/MixDJ/MixDJOpenAI.h"

static NSDictionary *response(NSArray *content) {
    return @{@"status": @"completed", @"output": @[
        @{@"type": @"reasoning"},
        @{@"type": @"message", @"role": @"assistant", @"content": content}
    ]};
}

static void checkOpenAI(void) {
    // Local fixtures only. Never read an account key or send a request.
    NSString *key = [@"sk-proj-" stringByPaddingToLength:40 withString:@"x" startingAtIndex:0];
    NSString *other = [@"sk-ant-" stringByAppendingString:key];
    HARNESS_CHECK(SGMixDJValidOpenAIKey(key));
    HARNESS_CHECK(!SGMixDJValidOpenAIKey([key stringByAppendingString:@"\r\n"]));
    HARNESS_CHECK(!SGMixDJValidOpenAIKey([@"sk-admin-" stringByAppendingString:key]));
    HARNESS_CHECK(!SGMixDJValidOpenAIKey(other));
    HARNESS_CHECK(!SGMixDJValidOpenAIKey(@""));
    NSDictionary *schema = @{@"type": @"object", @"properties": @{@"pick": @{@"type": @"integer"}},
                             @"required": @[@"pick"], @"additionalProperties": @NO};
    HARNESS_CHECK(!SGMixDJOpenAIRequest(@"Choose", schema, @"Mix", other));
    NSURLRequest *request = SGMixDJOpenAIRequest(@"Choose", schema, @"Mix", key);
    HARNESS_CHECK([request.URL.absoluteString isEqual:@"https://api.openai.com/v1/responses"]);
    HARNESS_CHECK([request.HTTPMethod isEqual:@"POST"]);
    HARNESS_CHECK([[request valueForHTTPHeaderField:@"Authorization"] isEqual:[@"Bearer " stringByAppendingString:key]]);
    HARNESS_CHECK(![request valueForHTTPHeaderField:@"x-api-key"]);
    HARNESS_CHECK(![[[NSString alloc] initWithData:request.HTTPBody encoding:NSUTF8StringEncoding] containsString:key]);
    NSDictionary *body = [NSJSONSerialization JSONObjectWithData:request.HTTPBody options:0 error:nil];
    HARNESS_CHECK([body[@"store"] isEqual:@NO] && [body[@"model"] isEqual:SGMixDJOpenAIModelID]);
    HARNESS_CHECK([body[@"input"] isEqual:@"Mix"] && [body[@"instructions"] isEqual:@"Choose"]);
    NSDictionary *format = body[@"text"][@"format"];
    HARNESS_CHECK([format[@"type"] isEqual:@"json_schema"] && [format[@"strict"] boolValue]);
    HARNESS_CHECK([format[@"schema"] isEqual:schema]);

    NSString *error = nil;
    NSDictionary *valid = response(@[@{@"type": @"output_text", @"text": @"{\"pick\":"},
                                     @{@"type": @"output_text", @"text": @"2}"}]);
    HARNESS_CHECK([SGMixDJOpenAIAnswer(valid, &error)[@"pick"] isEqual:@2] && !error);
    NSMutableDictionary *partial = [valid mutableCopy];
    partial[@"status"] = @"incomplete";
    for (id invalid in @[partial, NSNull.null, @{}, response(@[]), response(@[NSNull.null]),
                         response(@[@{@"type": @"output_text", @"text": @"[]"}]),
                         response(@[@{@"type": @"output_text", @"text": @"{bad"}]),
                         response(@[@{@"type": @"refusal", @"refusal": key}])]) {
        HARNESS_CHECK(!SGMixDJOpenAIAnswer(invalid, &error) && error.length && ![error containsString:key]);
    }
}

int main(void) {
    @autoreleasepool {
        checkOpenAI();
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

        HARNESS_CHECK(SGMixDJNeedsNewSeed(100, NO, NO, NO));
        HARNESS_CHECK(!SGMixDJNeedsNewSeed(100, YES, NO, NO));
        HARNESS_CHECK(!SGMixDJNeedsNewSeed(100, NO, YES, NO));
        HARNESS_CHECK(!SGMixDJNeedsNewSeed(9, NO, NO, NO));
        HARNESS_CHECK(!SGMixDJNeedsNewSeed(45, NO, NO, YES));
        HARNESS_CHECK(SGMixDJNeedsNewSeed(100, NO, NO, YES));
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
