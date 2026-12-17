#import <UIKit/UIKit.h>
#import <objc/message.h>
#import "Shared/WireGuard/SGWGABI.h"
#import "Shared/SpotifyMetadata/SGSpotifyAlbumIdentity.h"

static inline NSString *SGRPageURI(id owner, NSString *key) {
    SEL selector = NSSelectorFromString(key);
    if (!SGWGMethodMatches(class_getInstanceMethod(object_getClass(owner), selector), "@", @[])) return nil;
    id value = ((id (*)(id, SEL))objc_msgSend)(owner, selector);
    if ([value isKindOfClass:NSURL.class]) value = [value absoluteString];
    return [value isKindOfClass:NSString.class] && [value length] ? value : nil;
}

static inline NSString *SGRCreativeWorkURI(UIView *page) {
    for (UIResponder *r = page.nextResponder; r; r = r.nextResponder) {
        if (![r isKindOfClass:UIViewController.class]) continue;
        NSString *uri = SGRPageURI(r, @"spt_pageURI") ?: SGRPageURI(r, @"URI");
        if ([uri hasPrefix:@"spotify:show:"] || SGSpotifyValidURI(uri, @"album")) return uri;
    }
    return nil;
}
