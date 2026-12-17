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

// The lower third of each 3:4 frame is composed for type. Flatten the
// photograph and its contrast ramp once on the worker, outside the cue loop.
static UIGraphicsImageRenderer *cinemaRenderer(CGSize size) {
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat preferredFormat];
    format.scale = 1;
    format.opaque = YES;
    format.preferredRange = UIGraphicsImageRendererFormatRangeStandard;
    return [[UIGraphicsImageRenderer alloc] initWithSize:size format:format];
}

static UIImage *cinemaBackground(NSURL *url, CGSize size, BOOL bright) {
    UIImage *photo = [UIImage imageWithContentsOfFile:url.path];
    if (!photo.CGImage) return nil;
    return [cinemaRenderer(size) imageWithActions:^(UIGraphicsImageRendererContext *context) {
        [photo drawInRect:(CGRect){CGPointZero, size}];
        // The dance floor and rooftop have bright highlights behind the
        // second line. Start their local contrast ramp above the text.
        const CGFloat stops[] = { .52, .675, .75, .90, 1 };
        const CGFloat colors[] = { 0,0,0,0, 0,0,0,bright ? .61 : .29,
            0,0,0,bright ? .69 : .46, 0,0,0,.73, 0,0,0,.81 };
        CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
        CGGradientRef shade = CGGradientCreateWithColorComponents(space, colors, stops, 5);
        CGContextDrawLinearGradient(context.CGContext, shade, CGPointZero, CGPointMake(0, size.height), 0);
        CGGradientRelease(shade);
        CGColorSpaceRelease(space);
    }];
}

static void drawCaption(NSString *text, CGRect box, NSString *face, CGFloat points,
                        UIColor *color, NSTextAlignment alignment, BOOL bottom) {
    if (!text.length) return;
    NSMutableParagraphStyle *paragraph = [NSMutableParagraphStyle new];
    paragraph.alignment = alignment;
    paragraph.lineBreakMode = NSLineBreakByWordWrapping;
    NSStringDrawingOptions options = NSStringDrawingUsesLineFragmentOrigin | NSStringDrawingUsesFontLeading;
    CGFloat minimum = face ? 26 : 21;
    for (;;) {
        UIFont *font = face ? [UIFont fontWithName:face size:points] : nil;
        if (!font) font = [UIFont systemFontOfSize:points weight:face ? UIFontWeightBold : UIFontWeightMedium];
        NSDictionary *attrs = @{NSFontAttributeName:font, NSParagraphStyleAttributeName:paragraph,
                                NSForegroundColorAttributeName:color};
        CGFloat height = ceil([text boundingRectWithSize:CGSizeMake(box.size.width, CGFLOAT_MAX)
                                                options:options attributes:attrs context:nil].size.height);
        if (height <= box.size.height || points <= minimum) {
            if (bottom && height < box.size.height) box.origin.y += box.size.height - height;
            [text drawWithRect:box options:options | NSStringDrawingTruncatesLastVisibleLine attributes:attrs context:nil];
            return;
        }
        points = MAX(minimum, points - 2);
    }
}

static UIImage *cinemaFrame(CGImageRef background, CGSize size, NSDictionary *style,
                            NSString *line, NSString *aside) {
    unsigned int rgb = 0xffffff;
    [[NSScanner scannerWithString:style[@"accent"]] scanHexInt:&rgb];
    UIColor *accent = [UIColor colorWithRed:((rgb >> 16) & 255)/255.0 green:((rgb >> 8) & 255)/255.0
                                      blue:(rgb & 255)/255.0 alpha:1];
    NSTextAlignment align = [style[@"align"] isEqual:@"center"] ? NSTextAlignmentCenter : NSTextAlignmentNatural;
    return [cinemaRenderer(size) imageWithActions:^(UIGraphicsImageRendererContext *context) {
        [[UIImage imageWithCGImage:background] drawAtPoint:CGPointZero];
        // Keep the active baseline stable across single and wrapped lyrics.
        NSString *main = line.length ? line : aside;
        BOOL secondary = line.length && aside.length;
        CGFloat bottom = secondary ? 565 : 599;
        drawCaption(main, CGRectMake(28, 439, size.width - 56, bottom - 439), style[@"font"], 39,
                    UIColor.whiteColor, align, YES);
        if (secondary) drawCaption(aside, CGRectMake(28, 575, size.width - 56, 30), nil, 22, accent, align, NO);
    }];
}

@implementation SGPortNativeCard {
    NSString *_css;
    NSDictionary *_cinema;
    CardLook _look;
    CGImageRef _background;
    id _lastKey;
    UIImage *_lastImage;
}

- (instancetype)initWithStyle:(NSDictionary *)style cover:(UIImage *)cover {
    if ((self = [super init])) {
        _cover = cover;
        if ([style[@"poster"] isKindOfClass:NSURL.class]) _cinema = [style copy];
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
        if (_cinema) _background = CGImageRetain(cinemaBackground(_cinema[@"poster"], size, [_cinema[@"bright"] boolValue]).CGImage);
        if (!_background) _background = cover ? SGLyricsClipDimmedArtwork(cover, size) : SGLyricsClipBackdrop(NULL, size);
        if (!_background || (current && !current())) return nil;
    }
    if (_cinema) return cinemaFrame(_background, size, _cinema, line, translation.length ? translation : next);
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
