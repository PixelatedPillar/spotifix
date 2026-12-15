#import "EchoPlaylist.h"

static NSString *stringValue(id value) {
    return [value isKindOfClass:NSString.class] ? value : nil;
}

BOOL SGEchoSpotifyID(id value) {
    if (stringValue(value).length != 22) return NO;
    NSCharacterSet *invalid = [NSCharacterSet characterSetWithCharactersInString:
        @"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789"].invertedSet;
    return [value rangeOfCharacterFromSet:invalid].location == NSNotFound;
}

static NSString *trimmedString(id value) {
    return [stringValue(value) stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
}

// A draft is text only. A model never supplies playable URIs or authorizes a save.
NSDictionary *SGEchoDraft(NSDictionary *answer) {
    if (![answer isKindOfClass:NSDictionary.class]) return nil;
    NSString *name = trimmedString(answer[@"name"]);
    NSArray *raw = answer[@"songs"];
    if (!name.length || name.length > 80 || ![raw isKindOfClass:NSArray.class] || raw.count > 40) return nil;
    NSMutableArray *songs = [NSMutableArray array];
    NSMutableSet *seen = [NSMutableSet set];
    for (id item in raw) {
        NSString *text = trimmedString(item);
        if (!text.length || text.length > 180 || [text containsString:@"://"] ||
            [text rangeOfCharacterFromSet:NSCharacterSet.controlCharacterSet].location != NSNotFound) continue;
        NSArray *parts = [text componentsSeparatedByString:@"|"];
        if (parts.count != 2) continue;
        NSString *artist = trimmedString(parts.firstObject), *title = trimmedString(parts.lastObject);
        if (!artist.length || !title.length) continue;
        NSString *key = [NSString stringWithFormat:@"%@|%@", artist.lowercaseString, title.lowercaseString];
        if ([seen containsObject:key]) continue;
        [seen addObject:key];
        [songs addObject:@[artist, title]];
        if (songs.count == 20) break;
    }
    if (songs.count < 3) return nil;
    NSString *reply = trimmedString(answer[@"reply"]);
    return @{@"name": name, @"songs": songs, @"reply": reply.length && reply.length <= 240 ? reply : @""};
}

@implementation SGEchoRevision {
    NSSet<NSString *> *_omitted;
}

- (instancetype)initWithDraft:(NSDictionary *)draft requests:(NSArray<NSString *> *)messages previous:(SGEchoRevision *)previous {
    if (!(self = [super init])) return nil;
    _draft = [draft copy];
    _messages = [messages copy];
    NSArray *replies = [(previous.replies ?: @[]) arrayByAddingObject:draft[@"reply"] ?: @""];
    // Echo sends the most recent four requests. Trim the answers in step with them.
    NSUInteger first = replies.count > messages.count ? replies.count - messages.count : 0;
    _replies = [replies subarrayWithRange:NSMakeRange(first, replies.count - first)];
    _customName = [previous.customName copy];
    // A song may move to a different row. Carry manual exclusions by confirmed
    // Spotify URI, even across intermediate drafts the listener never matched.
    if (previous.uris) {
        NSMutableSet *omitted = [NSMutableSet set];
        for (NSUInteger i = 0; i < previous.uris.count; i++) {
            NSString *uri = previous.uris[i];
            if (uri.length && ![previous.selected containsIndex:i]) [omitted addObject:uri];
        }
        _omitted = [omitted copy];
    } else if (previous) _omitted = previous->_omitted;
    return self;
}

- (NSString *)name {
    return _customName ?: _draft[@"name"];
}

- (void)reviewMatches:(NSArray<NSString *> *)uris {
    _uris = uris.count == [_draft[@"songs"] count] ? [uris copy] : nil;
    _selected = [NSMutableIndexSet indexSet];
    BOOL found = NO;
    for (NSUInteger i = 0; i < _uris.count; i++) {
        if (!_uris[i].length) continue;
        found = YES;
        if (![_omitted containsObject:_uris[i]]) [_selected addIndex:i];
    }
    // Keep the checklist if the listener deliberately unchecked every match.
    // Only a lookup with no matches should offer another search.
    if (!found) _uris = nil;
}

@end

static NSString *canonical(NSString *text) {
    NSString *folded = [text.lowercaseString stringByFoldingWithOptions:NSDiacriticInsensitiveSearch | NSWidthInsensitiveSearch
                                                               locale:[NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"]];
    NSString *key = [[folded componentsSeparatedByCharactersInSet:NSCharacterSet.alphanumericCharacterSet.invertedSet]
                     componentsJoinedByString:@""];
    return key.length ? key : text.lowercaseString;
}

NSString *SGEchoMatchedURI(NSDictionary *response, NSArray<NSString *> *song) {
    if (![response isKindOfClass:NSDictionary.class] || song.count != 2 || !stringValue(song.firstObject).length || !stringValue(song.lastObject).length) return nil;
    NSDictionary *tracks = response[@"tracks"];
    NSArray *items = [tracks isKindOfClass:NSDictionary.class] ? tracks[@"items"] : nil;
    if (![items isKindOfClass:NSArray.class]) return nil;
    NSString *artist = canonical(song.firstObject), *title = canonical(song.lastObject);
    for (NSDictionary *item in items) {
        if (![item isKindOfClass:NSDictionary.class] || !SGEchoSpotifyID(item[@"id"]) || [item[@"is_playable"] isEqual:@NO] ||
            ![item[@"artists"] isKindOfClass:NSArray.class] || ![title isEqual:canonical(stringValue(item[@"name"]))]) continue;
        for (NSDictionary *credit in item[@"artists"]) {
            if ([credit isKindOfClass:NSDictionary.class] && [artist isEqual:canonical(stringValue(credit[@"name"]))])
                return [@"spotify:track:" stringByAppendingString:item[@"id"]];
        }
    }
    return nil;
}
