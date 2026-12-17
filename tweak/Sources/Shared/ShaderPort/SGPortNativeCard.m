#import "SGPortNativeCard.h"
#import "SGPortCardArt.h"
#import "SGPortEditions.h"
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
    if (SGPortIsEdition(layout)) return SGPortEditionBackground(layout, cover, size);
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

// Keep fitting, positioning and drawing on the same text layout. In particular,
// a fallback font for a second script may change the height of just one line.
@interface SGPortCaption : NSObject
@property(nonatomic,readonly) CGRect bounds;
- (instancetype)initWithText:(NSString *)text font:(UIFont *)font ink:(UIColor *)ink
                   alignment:(NSTextAlignment)alignment width:(CGFloat)width;
- (BOOL)fitHeight:(CGFloat)height minimum:(NSInteger)minimum;
- (CGFloat)balanceCenteredLines;
- (void)limitLines:(NSUInteger)lines height:(CGFloat)height;
- (void)drawAt:(CGPoint)origin;
@end

@implementation SGPortCaption {
    NSTextStorage *_text;
    NSLayoutManager *_layout;
    NSTextContainer *_column;
    UIFont *_face;
}

- (instancetype)initWithText:(NSString *)text font:(UIFont *)font ink:(UIColor *)ink
                   alignment:(NSTextAlignment)alignment width:(CGFloat)width {
    if (!(self = [super init])) return nil;
    NSMutableParagraphStyle *paragraph = [NSMutableParagraphStyle new];
    paragraph.alignment = alignment;
    paragraph.lineBreakStrategy = NSLineBreakStrategyStandard;
    _face = font;
    _text = [[NSTextStorage alloc] initWithString:text attributes:@{
        NSFontAttributeName:font, NSParagraphStyleAttributeName:paragraph, NSForegroundColorAttributeName:ink
    }];
    _layout = [NSLayoutManager new];
    _column = [[NSTextContainer alloc] initWithSize:CGSizeMake(width, CGFLOAT_MAX)];
    _column.lineFragmentPadding = 0;
    _column.lineBreakMode = NSLineBreakByTruncatingTail;
    [_layout addTextContainer:_column];
    [_text addLayoutManager:_layout];
    return self;
}

- (CGRect)bounds {
    [_layout ensureLayoutForTextContainer:_column];
    return CGRectIntegral([_layout usedRectForTextContainer:_column]);
}

- (void)limitLines:(NSUInteger)lines height:(CGFloat)height {
    _column.maximumNumberOfLines = lines;
    _column.size = CGSizeMake(_column.size.width, height);
}

- (BOOL)fitHeight:(CGFloat)height minimum:(NSInteger)minimum {
    // Step down only as far as required, then search for the largest size
    // that keeps every word. Short phrases usually need just one measurement.
    NSInteger lo = minimum, hi = _face.pointSize, points = hi;
    NSRange range = NSMakeRange(0, _text.length);
    while (lo <= hi) {
        [_text addAttribute:NSFontAttributeName value:[_face fontWithSize:points] range:range];
        if (self.bounds.size.height <= height) lo = points + 1;
        else hi = points - 1;
        if (lo > hi) break;
        points = (lo + hi) / 2;
    }
    if (hi < minimum) return NO;
    if (hi != points) [_text addAttribute:NSFontAttributeName value:[_face fontWithSize:hi] range:range];
    return YES;
}

- (CGFloat)balanceCenteredLines {
    // Bring the ends of a centered phrase closer together without shrinking
    // the type or forcing a line break inside a cluster of joined glyphs.
    CGFloat height = self.bounds.size.height;
    UIFont *font = [_text attribute:NSFontAttributeName atIndex:0 effectiveRange:NULL];
    if (height <= ceil(font.lineHeight) || _column.size.height != CGFLOAT_MAX) return 0;
    CGSize full = _column.size;
    for (CGFloat inset = 32; inset >= 16; inset -= 16) {
        _column.size = CGSizeMake(full.width - inset * 2, full.height);
        if (self.bounds.size.height <= height) return inset;
    }
    _column.size = full;
    return 0;
}

- (void)drawAt:(CGPoint)origin {
    [_layout drawGlyphsForGlyphRange:[_layout glyphRangeForTextContainer:_column] atPoint:origin];
}
@end

static UIColor *cardInk(NSString *hex, unsigned int rgb) {
    if (hex) [[NSScanner scannerWithString:hex] scanHexInt:&rgb];
    return [UIColor colorWithRed:((rgb >> 16) & 255)/255.0 green:((rgb >> 8) & 255)/255.0
                            blue:(rgb & 255)/255.0 alpha:1];
}

static unsigned albumAccent(NSString *layout) {
    if ([layout isEqual:@"Listening Room"]) return 0xffd995;
    if ([layout isEqual:@"Atmospheres"]) return 0xffd7c1;
    if ([layout isEqual:@"Typography"]) return 0xffa085;
    if ([layout isEqual:@"Visualizers"]) return 0x9df5ff;
    return 0xffe4b9;
}

static UIImage *cardFrame(CGImageRef background, CGSize size, NSDictionary *style,
                          NSString *line, NSString *translation, NSString *next, BOOL hasArtwork) {
    NSString *layout = style[@"album"];
    BOOL poster = style[@"poster"] != nil;
    BOOL edition = hasArtwork && SGPortIsEdition(layout);
    BOOL bare = !poster && !hasArtwork;
    BOOL type = [layout isEqual:@"Typography"];
    UIColor *accent = cardInk(bare ? nil : style[@"accent"], albumAccent(layout));
    UIColor *ink = cardInk(bare ? nil : style[@"ink"], 0xffffff);
    NSTextAlignment align = [style[@"align"] isEqual:@"center"] ? NSTextAlignmentCenter : NSTextAlignmentNatural;
    NSString *lead = trim(line), *translationText = trim(translation), *following = trim(next);
    BOOL rest = !lead.length, translated = translationText.length && ![translationText isEqual:lead];
    NSString *main = rest ? following : lead;
    NSString *aside = rest ? nil : translated ? translationText : following;
    if ([aside isEqual:main]) aside = nil;
    return [cinemaRenderer(size) imageWithActions:^(UIGraphicsImageRendererContext *context) {
        CGContextRef ctx = context.CGContext;
        [[UIImage imageWithCGImage:background] drawAtPoint:CGPointZero];
        NSString *theme = style[@"theme"] ?: (hasArtwork ? layout : nil);
        SGPortDrawCardArt(ctx, theme.UTF8String, (unsigned)theme.hash);
        if (!main.length) return;

        // Keep the words below the animated scene and above the transport.
        CGFloat top = bare ? 92 : type ? 242 : 404;
        if (edition && [layout isEqual:@"Messages"]) top += 10;
        CGFloat width = size.width - 56, available = 572 - top;
        CGFloat heading = rest ? 36 : (type || bare) ? 66 : 51;
        NSString *fontName = style[@"font"];
        UIFont *face = fontName.length ? [UIFont fontWithName:fontName size:heading] : nil;
        if (!face) face = [UIFont systemFontOfSize:heading weight:UIFontWeightBold];
        SGPortCaption *active = [[SGPortCaption alloc] initWithText:main font:face
            ink:rest ? accent : ink alignment:align width:width];
        SGPortCaption *sub = nil;
        if (aside.length) {
            UIFont *small = [UIFont systemFontOfSize:translated ? 25 : 23 weight:UIFontWeightMedium];
            sub = [[SGPortCaption alloc] initWithText:aside font:small ink:accent alignment:align width:width];
            [sub limitLines:2 height:CGFLOAT_MAX];
        }

        // A translation or artist credit gets first claim on the second line.
        // Shorten a preview before sacrificing the size of the singing voice.
        CGFloat gap = edition ? 16 : 8;
        CGFloat countIn = rest ? 24 : 0;
        CGFloat room = available - countIn;
        NSUInteger lines = 2;
        while (sub) {
            CGFloat space = available - gap - sub.bounds.size.height;
            if ([active fitHeight:space minimum:translated ? 29 : 34]) break;
            if (--lines) [sub limitLines:lines height:CGFLOAT_MAX];
            else sub = nil;
        }
        if (!sub && ![active fitHeight:room minimum:26]) [active limitLines:0 height:room];

        CGFloat inset = align == NSTextAlignmentCenter ? [active balanceCenteredLines] : 0;
        CGRect bounds = active.bounds;
        CGFloat total = countIn + bounds.size.height + (sub ? gap + sub.bounds.size.height : 0);
        CGFloat y = top + floor(MAX(0, available - total) / 2);
        if (rest) {
            // An instrumental gap quotes the incoming line without presenting
            // it as the active lyric. Keep this cue static in the video.
            CGFloat x = align == NSTextAlignmentCenter ? size.width / 2 - 14 :
                        bounds.origin.x > 1 ? size.width - 56 : 28;
            CGContextSetFillColorWithColor(ctx, accent.CGColor);
            for (int i = 0; i < 3; ++i) CGContextFillEllipseInRect(ctx, CGRectMake(x + 11 * i, y, 6, 6));
            y += countIn;
        }
        CGPoint origin = CGPointMake(28 + inset, y - bounds.origin.y);
        if (edition) {
            CGRect area = CGRectIntersection(CGRectMake(28, top, width, available),
                                             CGRectOffset(bounds, origin.x, origin.y));
            if (!CGRectIsEmpty(area)) SGPortDrawEditionCaption(ctx, layout, area, rest);
        }
        [active drawAt:origin];
        if (sub) [sub drawAt:CGPointMake(28, y + bounds.size.height + gap - sub.bounds.origin.y)];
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
    if (_style) return cardFrame(_background, size, _style, line, translation, next, _cover.CGImage != NULL);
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
