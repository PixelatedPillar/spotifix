#import "SGPortNativeCard.h"
#import "Shared/LockScreenLyrics/SGLyricsClip.h"

// One worker across track changes. All drawing and cached state stay on this queue.
static dispatch_queue_t cardQueue(void) {
    static dispatch_queue_t queue;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        queue = dispatch_queue_create("spotifyglass.clover.card",
            dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL, QOS_CLASS_UTILITY, 0));
    });
    return queue;
}

typedef struct {
    SGLyricsClipLayout layout;
    SGLyricsClipTextSize size;
    SGLyricsClipFontKind font;
    BOOL uppercase, uppercaseAside;
} CardLook;

static NSString *trim(NSString *text) {
    return [text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
}

// Only literal values on the standard containers. The line inherits the card's
// typography even if the rules appear in the opposite order.
static CardLook cardLook(NSString *css) {
    CardLook look = {SGLyricsClipCentered, SGLyricsClipTextMedium, SGLyricsClipFontSystem, NO, NO};
    if (!css.length) return look;
    NSArray *properties = @[@"text-align", @"align-items", @"text-transform", @"font-size", @"font-family"];
    NSMutableDictionary *card = [NSMutableDictionary dictionary], *line = [NSMutableDictionary dictionary];
    for (NSString *rule in [css.lowercaseString componentsSeparatedByString:@"}"]) {
        NSRange brace = [rule rangeOfString:@"{"];
        if (brace.location == NSNotFound) continue;
        BOOL isCard = NO, isLine = NO;
        for (NSString *selector in [[rule substringToIndex:brace.location] componentsSeparatedByString:@","]) {
            NSString *name = trim(selector);
            if ([name isEqual:@".card"]) isCard = YES;
            if ([name isEqual:@".line"] || [name isEqual:@".card .line"]) isLine = YES;
        }
        if (!isCard && !isLine) continue;
        for (NSString *pair in [[rule substringFromIndex:NSMaxRange(brace)] componentsSeparatedByString:@";"]) {
            NSRange colon = [pair rangeOfString:@":"];
            if (colon.location == NSNotFound || pair.length > 256) continue;
            NSString *name = trim([pair substringToIndex:colon.location]);
            NSString *value = trim([pair substringFromIndex:NSMaxRange(colon)]);
            if ([name isEqual:@"font"]) {
                if (isCard) card[@"font-size"] = card[@"font-family"] = value;
                if (isLine) line[@"font-size"] = line[@"font-family"] = value;
            } else if ([properties containsObject:name]) {
                if (isCard) card[name] = value;
                if (isLine) line[name] = value;
            }
        }
    }
    look.uppercaseAside = [card[@"text-transform"] isEqual:@"uppercase"];
    [card addEntriesFromDictionary:line];
    look.uppercase = [card[@"text-transform"] isEqual:@"uppercase"];
    NSString *align = card[@"text-align"] ?: card[@"align-items"];
    if ([align isEqual:@"left"] || [align isEqual:@"start"] || [align isEqual:@"flex-start"])
        look.layout = SGLyricsClipLeft;

    NSString *family = card[@"font-family"];
    if ([family containsString:@"mono"] || [family containsString:@"courier"]) look.font = SGLyricsClipFontMono;
    else if ([family containsString:@"rounded"]) look.font = SGLyricsClipFontRounded;
    else if (([family containsString:@"serif"] && ![family containsString:@"sans-serif"]) ||
             [family containsString:@"georgia"] || [family containsString:@"times new roman"]) look.font = SGLyricsClipFontSerif;

    // The shared renderer's medium line is 7% of the 480 px card. Use only its
    // three fitted sizes, including for a size in the font shorthand.
    NSString *size = card[@"font-size"];
    for (NSString *part in [size componentsSeparatedByCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet]) {
        NSString *token = [part componentsSeparatedByString:@"/"].firstObject;
        double width = token.doubleValue;
        if ([token hasSuffix:@"px"]) width /= 4.8;
        else if ([token hasSuffix:@"rem"]) width *= 16 / 4.8;
        else if ([token hasSuffix:@"em"]) width *= 4;  // Card document body is 4cqw.
        else if (![token hasSuffix:@"cqw"] && ![token hasSuffix:@"vw"]) continue;
        if (!isfinite(width) || width <= 0) continue;
        if (width < 6) look.size = SGLyricsClipTextSmall;
        if (width >= 8) look.size = SGLyricsClipTextLarge;
        break;
    }
    return look;
}

@implementation SGPortNativeCard {
    NSString *_css;
    CardLook _look;
    CGImageRef _background;
    id _lastKey;
    UIImage *_lastImage;
}

- (instancetype)initWithStyle:(NSDictionary *)style cover:(UIImage *)cover {
    if ((self = [super init])) {
        _cover = cover;
        NSString *css = style[@"css"];
        _css = [css isKindOfClass:NSString.class] && css.length <= 131072 ? [css copy] : @"";
    }
    return self;
}

- (void)dealloc {
    CGImageRelease(_background);
}

- (UIImage *)drawLine:(NSString *)line translation:(NSString *)translation next:(NSString *)next
              current:(BOOL (^)(void))current {
    CGSize size = CGSizeMake(480, 640);
    if (_css) {
        _look = cardLook(_css);
        _css = nil;
    }
    if (!_background) {
        CGImageRef cover = _cover.CGImage;
        _background = cover ? SGLyricsClipDimmedArtwork(cover, size) : SGLyricsClipBackdrop(NULL, size);
        if (!_background || (current && !current())) return nil;
    }
    if (_look.uppercase) line = line.uppercaseString;
    if (_look.uppercaseAside) {
        translation = translation.uppercaseString;
        next = next.uppercaseString;
    }
    CGImageRef frame = SGLyricsClipFrameWithFont(_background, NULL, nil, line, translation, next, size,
        _look.layout, _look.size, (SGLyricsClipFont){.kind = _look.font});
    if (!frame) return nil;
    UIImage *image = [UIImage imageWithCGImage:frame];
    CGImageRelease(frame);
    return image;
}

- (SGPortCardImageRequest)requestForIdentifier:(NSString *)identifier line:(NSString *)line
                                  translation:(NSString *)translation next:(NSString *)next {
    line = [line copy];
    translation = [translation copy];
    next = [next copy];
    id key = identifier.length ? [identifier copy] : @[line ?: @"", translation ?: @"", next ?: @""];
    return ^(BOOL (^current)(void), void (^reply)(UIImage *)) {
        if (!reply) return;
        dispatch_async(cardQueue(), ^{
            @autoreleasepool {
                if (current && !current()) { reply(nil); return; }
                // Concurrent preview and video requests for this cue share one draw.
                // Check the ID here, after any earlier draw has completed.
                UIImage *image = [self->_lastKey isEqual:key] ? self->_lastImage :
                    [self drawLine:line translation:translation next:next current:current];
                if (current && !current()) { reply(nil); return; }
                if (image) {
                    self->_lastKey = key;
                    self->_lastImage = image;
                }
                reply(image);
            }
        });
    };
}
@end
