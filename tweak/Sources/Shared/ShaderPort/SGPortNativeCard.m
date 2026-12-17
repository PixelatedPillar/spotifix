#import "SGPortNativeCard.h"
#import "SGPortCardArt.h"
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

static UIImage *cinemaBackground(NSDictionary *style, CGSize size) {
    NSURL *url = style[@"poster"];
    BOOL bright = [style[@"bright"] boolValue];
    UIImage *photo = [UIImage imageWithContentsOfFile:url.path];
    if (!photo.CGImage) return nil;
    return [cinemaRenderer(size) imageWithActions:^(UIGraphicsImageRendererContext *context) {
        // Frame the subjects above the original scene's new foreground.
        CGFloat lift = [style[@"lift"] doubleValue];
        [UIColor.blackColor setFill];
        UIRectFill((CGRect){CGPointZero, size});
        [photo drawInRect:CGRectMake(0, -lift, size.width, size.height)];
        // Only deepen the gradient on posters with highlights behind
        // wrapped lyrics. Leave the focal point above the text clear.
        const CGFloat stops[] = { .465, .620, .695, .845, 1 };
        const CGFloat colors[] = { 0,0,0,0, 0,0,0,bright ? .61 : .43,
            0,0,0,bright ? .69 : .49, 0,0,0,.73, 0,0,0,.81 };
        CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
        CGGradientRef shade = CGGradientCreateWithColorComponents(space, colors, stops, 5);
        CGContextDrawLinearGradient(context.CGContext, shade, CGPointZero, CGPointMake(0, size.height), 0);
        CGGradientRelease(shade);
        CGColorSpaceRelease(space);
    }];
}

// Album layouts share the same cached 480 x 640 canvas as Cinema. Build
// the sleeve, grooves and optical slices once when the cover arrives.
static void drawSleeve(CGContextRef ctx, UIImage *cover, CGRect box) {
    CGContextSaveGState(ctx);
    CGContextSetShadowWithColor(ctx, CGSizeMake(0, 9), 19, [UIColor colorWithWhite:0 alpha:.52].CGColor);
    [cover drawInRect:box];
    CGContextRestoreGState(ctx);
    CGContextSetRGBStrokeColor(ctx, 1, 1, 1, .19);
    CGContextStrokeRectWithWidth(ctx, CGRectInset(box, .5, .5), 1);
}

static void drawRecord(CGContextRef ctx, UIImage *cover) {
    CGPoint spindle = CGPointMake(294, 228);
    CGRect disc = CGRectMake(137, 71, 314, 314);
    CGContextSaveGState(ctx);
    CGContextSetRGBFillColor(ctx, .043, .043, .055, 1);
    CGContextFillEllipseInRect(ctx, disc);
    CGContextSetRGBStrokeColor(ctx, .82, .85, 1, .17);
    CGContextSetLineWidth(ctx, .8);
    for (CGFloat r = 62; r < 157; r += 2.45) {
        CGContextStrokeEllipseInRect(ctx, CGRectMake(spindle.x - r, spindle.y - r, 2*r, 2*r));
    }
    // Paired radial reflections, with narrow highlights over a broad sheen.
    for (int i = 0; i < 2; ++i) {
        CGFloat angle = i ? .85 : -.86;
        for (int j = 1; j <= 24; ++j) {
            CGFloat halfAngle = .00084 * j * j;
            CGContextMoveToPoint(ctx, spindle.x, spindle.y);
            CGContextAddArc(ctx, spindle.x, spindle.y, 156, angle-halfAngle, angle+halfAngle, 0);
            CGContextSetRGBFillColor(ctx, .84, .9, 1, .017);
            CGContextFillPath(ctx);
        }
    }
    CGContextAddEllipseInRect(ctx, CGRectInset(disc, 100, 100));
    CGContextClip(ctx);
    [cover drawInRect:CGRectInset(disc, 100, 100)];
    CGContextRestoreGState(ctx);
    drawSleeve(ctx, cover, CGRectMake(29, 92, 272, 272));
}

static UIImage *albumBackground(NSString *layout, UIImage *cover, CGSize size) {
    CGImageRef base = SGLyricsClipDimmedArtwork(cover.CGImage, size);
    if (!base) return nil;
    UIImage *image = [cinemaRenderer(size) imageWithActions:^(UIGraphicsImageRendererContext *context) {
        CGContextRef ctx = context.CGContext;
        [[UIImage imageWithCGImage:base] drawAtPoint:CGPointZero];
        CGContextSetRGBFillColor(ctx, .02, .02, .04, .35);
        CGContextFillRect(ctx, (CGRect){CGPointZero, size});
        if ([layout isEqual:@"Listening Room"]) {
            drawRecord(ctx, cover);
        } else if ([layout isEqual:@"Atmospheres"]) {
            // A full-bleed photograph dissolves into the album's own colours.
            CGContextSaveGState(ctx);
            CGContextClipToRect(ctx, CGRectMake(0, 0, size.width, size.width));
            CGContextBeginTransparencyLayer(ctx, NULL);
            [cover drawInRect:CGRectMake(0, 0, size.width, size.width)];
            CGContextSetBlendMode(ctx, kCGBlendModeDestinationIn);
            const CGFloat stops[] = {0, .46, .66, .84, 1};
            const CGFloat fade[] = {0,0,0,1, 0,0,0,1, 0,0,0,.71, 0,0,0,.11, 0,0,0,0};
            CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
            CGGradientRef gradient = CGGradientCreateWithColorComponents(space, fade, stops, 5);
            CGContextDrawLinearGradient(ctx, gradient, CGPointZero, CGPointMake(0, size.width), 0);
            CGGradientRelease(gradient);
            CGColorSpaceRelease(space);
            CGContextEndTransparencyLayer(ctx);
            CGContextRestoreGState(ctx);
        } else if ([layout isEqual:@"Typography"]) {
            drawSleeve(ctx, cover, CGRectMake(28, 73, 126, 126));
            CGContextSetRGBFillColor(ctx, 1, 1, 1, .42);
            CGContextFillRect(ctx, CGRectMake(28, 215, 424, 1));
        } else if ([layout isEqual:@"Visualizers"]) {
            // Refract the edges through vertical glass flutes. Keep the
            // original cover legible in the middle, without inventing levels.
            for (int i = 0; i < 24; ++i) {
                CGFloat h = 96 + 218 * sin((i + .5) * M_PI / 24);
                CGContextSaveGState(ctx);
                CGRect flute = CGRectMake(i * 20, 228 - h/2, 19, h);
                CGContextClipToRect(ctx, flute);
                [cover drawInRect:CGRectMake(i * 20 - (23 - i) * 30, 228 - h/2, 720, h)
                        blendMode:kCGBlendModeNormal alpha:.76];
                CGContextSetRGBFillColor(ctx, 1, 1, 1, .18);
                CGContextFillRect(ctx, CGRectMake(flute.origin.x, flute.origin.y, 1, h));
                CGContextRestoreGState(ctx);
            }
            drawSleeve(ctx, cover, CGRectMake(115, 103, 250, 250));
        } else {
            drawSleeve(ctx, cover, CGRectMake(85, 73, 310, 310));
        }
    }];
    CGImageRelease(base);
    return image;
}

// Measure both blocks before drawing. Give translations a second line when
// possible, but never truncate the current lyric to make room for a preview.
static NSAttributedString *caption(NSString *text, NSString *face, UIColor *ink, NSTextAlignment align,
                                   CGFloat start, CGFloat minimum, CGSize room, CGFloat *height) {
    NSMutableParagraphStyle *paragraph = [NSMutableParagraphStyle new];
    paragraph.alignment = align;
    paragraph.lineBreakMode = NSLineBreakByWordWrapping;
    paragraph.lineBreakStrategy = NSLineBreakStrategyPushOut;
    for (CGFloat points = start; ; points = MAX(minimum, points - 2)) {
        UIFont *font = face.length ? [UIFont fontWithName:face size:points] : nil;
        if (!font) font = [UIFont systemFontOfSize:points weight:face ? UIFontWeightBold : UIFontWeightMedium];
        NSDictionary *attrs = @{NSFontAttributeName:font, NSParagraphStyleAttributeName:paragraph,
                                NSForegroundColorAttributeName:ink};
        NSAttributedString *words = [[NSAttributedString alloc] initWithString:text attributes:attrs];
        *height = ceil([words boundingRectWithSize:CGSizeMake(room.width, CGFLOAT_MAX)
            options:NSStringDrawingUsesLineFragmentOrigin | NSStringDrawingUsesFontLeading context:nil].size.height);
        if (*height <= room.height || points <= minimum) return words;
    }
}

static UIColor *cardInk(NSString *hex, unsigned int rgb) {
    if (hex) [[NSScanner scannerWithString:hex] scanHexInt:&rgb];
    return [UIColor colorWithRed:((rgb >> 16) & 255)/255.0 green:((rgb >> 8) & 255)/255.0
                            blue:(rgb & 255)/255.0 alpha:1];
}

static UIImage *cardFrame(CGImageRef background, CGSize size, NSDictionary *style,
                          NSString *line, NSString *aside, BOOL hasArtwork) {
    UIColor *accent = cardInk(style[@"accent"], 0xe5e5ec);
    UIColor *ink = cardInk(style[@"ink"], 0xffffff);
    NSTextAlignment align = [style[@"align"] isEqual:@"center"] ? NSTextAlignmentCenter : NSTextAlignmentNatural;
    return [cinemaRenderer(size) imageWithActions:^(UIGraphicsImageRendererContext *context) {
        [[UIImage imageWithCGImage:background] drawAtPoint:CGPointZero];
        NSString *main = line.length ? line : aside;
        if (!main.length) return;
        NSString *theme = style[@"theme"] ?: (hasArtwork ? style[@"album"] : nil);
        SGPortDrawCardArt(context.CGContext, theme.UTF8String, (unsigned)theme.hash);
        BOOL poster = style[@"poster"] != nil;
        BOOL type = [style[@"album"] isEqual:@"Typography"];
        // Same 17%–65% safe screen area as SGLyricsClipDrawing. Keep both
        // lines above the system transport and below the subject.
        CGFloat top = !poster && !hasArtwork ? 92 : type ? 242 : 404;
        CGFloat width = size.width - 56, bottom = 572;
        CGFloat heading = poster ? 45 : (type || !hasArtwork ? 58 : 43);
        // An intro or instrumental gap can have a next line but no lead.
        // Keep it visually distinct until its own cue starts.
        BOOL preview = !line.length;
        CGFloat subHeight = 0, height = 0;
        NSAttributedString *sub = nil;
        if (line.length && aside.length) {
            sub = caption(aside, nil, accent, align, 22, 21, CGSizeMake(width, 54), &subHeight);
        }
        CGFloat reserve = sub ? (subHeight > 30 ? 54 : 30) : 0;
        for (;;) {
            CGFloat room = bottom - top - (reserve ? reserve + 8 : 0);
            NSAttributedString *active = caption(main, preview ? nil : style[@"font"],
                preview ? accent : ink, align, preview ? 29 : heading,
                reserve > 30 ? 29 : 26, CGSizeMake(width, room), &height);
            if (height > room && reserve) {
                reserve = reserve > 30 ? 30 : 0;
                continue;
            }
            NSStringDrawingOptions options = NSStringDrawingUsesLineFragmentOrigin | NSStringDrawingUsesFontLeading |
                                             NSStringDrawingTruncatesLastVisibleLine;
            CGFloat y = top + MAX(0, room - height) * .5;
            [active drawWithRect:CGRectMake(28, y, width, top + room - y) options:options context:nil];
            if (reserve) [sub drawWithRect:CGRectMake(28, y + height + 8, width, reserve) options:options context:nil];
            break;
        }
    }];
}

@implementation SGPortNativeCard {
    NSString *_css;
    NSDictionary *_style;
    CardLook _look;
    CGImageRef _background;
    id _lastKey;
    UIImage *_lastImage;
}

- (instancetype)initWithStyle:(NSDictionary *)style cover:(UIImage *)cover {
    if ((self = [super init])) {
        _cover = cover;
        if ([style[@"poster"] isKindOfClass:NSURL.class] || (!style[@"css"] && style[@"album"]))
            _style = [style copy];
        NSString *css = style[@"css"];
        _css = [css isKindOfClass:NSString.class] && css.length <= 131072 ? [css copy] : @"";
    }
    return self;
}

- (NSString *)motionTheme {
    return _style[@"theme"] ?: (_cover.CGImage ? _style[@"album"] : nil);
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
        if (_style[@"poster"])
            _background = CGImageRetain(cinemaBackground(_style, size).CGImage);
        else if (_style && cover)
            _background = CGImageRetain(albumBackground(_style[@"album"], _cover, size).CGImage);
        if (!_background) _background = cover ? SGLyricsClipDimmedArtwork(cover, size) : SGLyricsClipBackdrop(NULL, size);
        if (!_background || (current && !current())) return nil;
    }
    if (_style) return cardFrame(_background, size, _style, line, translation.length ? translation : next, _cover.CGImage != NULL);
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
