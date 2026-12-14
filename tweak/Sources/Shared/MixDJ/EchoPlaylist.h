#import <Foundation/Foundation.h>

// Draft songs are [primary artist, title] pairs. Only a confirmed catalog
// response can supply the Spotify ID used to save one of them.
NSDictionary *SGEchoDraft(NSDictionary *answer);
BOOL SGEchoSpotifyID(id value);
NSString *SGEchoMatchedURI(NSDictionary *response, NSArray<NSString *> *song);
