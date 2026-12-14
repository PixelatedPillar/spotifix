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
