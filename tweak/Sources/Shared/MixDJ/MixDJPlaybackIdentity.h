#import <Foundation/Foundation.h>

// The same recording can appear more than once in one queue. Titles and artist credits
// can change as metadata arrives, so neither identifies the copy that Echo picked.
typedef struct {
    NSString *uri, *entry, *context;
} SGMixDJPlaybackIdentity;

static inline BOOL SGMixDJMatchesPlayingPick(BOOL enabled, BOOL spotifyDJ,
                                            SGMixDJPlaybackIdentity pick, SGMixDJPlaybackIdentity playing) {
    if (!enabled || spotifyDJ || !pick.uri.length || ![pick.uri isEqualToString:playing.uri]) return NO;
    if (pick.entry.length && playing.entry.length && ![pick.entry isEqualToString:playing.entry]) return NO;
    return !pick.context.length || !playing.context.length || [pick.context isEqualToString:playing.context];
}
