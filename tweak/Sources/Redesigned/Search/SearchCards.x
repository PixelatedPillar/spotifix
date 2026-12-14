// Search redesign: each category card as Liquid Glass tinted by its own color. Under the glass, the card's color runs
// diagonally from itself at the top leading corner to a darker shade of it at the bottom trailing one; the glass is the
// clear style with that color at 35% for its tint, so its rim catches the color and its body stays as vivid as
// Spotify's card. The cover stays Spotify's, over the glass, and the title is the redesign's own over Spotify's
// (placeTitle), one size and one inset on every card. The card takes the card radius, continuous; and the card gives a
// little under a press, which Spotify showed by darkening the color
// the glass now covers. Picked on the iOS 27 simulator against plain tinted glass (flat on black), regular glass over
// the color (muddy) and the cover under clear glass (smeared), 2026-09-17.
//
// Under Reduce Transparency, or before iOS 26, the card is the color alone.
//
// In the Focus layout (Kit/SGRFocus.h) the card is flat instead, whatever the glass switch says: Spotify's own color,
// which stays its fill layer's and so darkens under a press as Spotify has it, no glass and no gradient over it, cut at
// the cover radius. Short cards pair a title with an upright thumbnail. Taller cards use
// a larger illustration below the title. Both use the original artwork as it loads.
//
// Tree (trees/clean/search/01.txt:332-339): Control<Box> id=Components.UI.CategoryCardBrowse 177x108 >
// Encore.Box 177x108 clips > UIView r=4 clips (the Box's content view) > Encore.ImageView (the cover, turned 25 degrees
// at the trailing edge) and SPTEncoreLabel {8, 8} 120x18 (the title). The color is in no view: Box's layoutSubviews sets
// the path and the fill color of its animationLayer, a CAShapeLayer among its layer's sublayers, from the card's color
// set on every pass (Encore_LayoutKit.Box's fields, and -[Box layoutSubviews] calling setPath: and setFillColor:,
// 2026-09-17). So the color is read off that layer, and the layer is hidden rather than cleared, since Spotify fills it again.
#import "Core/SGCore.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Redesigned/Kit/SGRFocus.h"
#import "Search.h"

// The tint the glass takes of the card's color, and how dark the far corner of the color under it gets.
static const CGFloat kTintAlpha = 0.35;
static const CGFloat kFarBrightness = 0.55;
// Where the title's top leading corner is, clear of the larger corner, and how many lines it may take.
static const CGFloat kTitleInset = 12;
static const NSInteger kTitleLines = 2;
static const CGFloat kPressScale = 0.96;
// The Focus layout's card: where its title's top leading corner is, the turned cover's own corner, and the sizes the
// title steps down through, as shares of its font's, when it does not fit at the card's full width.
static const CGFloat kFocusTitleInset = 12;
static const CGFloat kFocusCoverRadius = 4;
static const CGFloat kFocusTitleSteps[] = {1, 0.9, 0.8, 0.75};

static char kPartsKey, kRoundedKey, kTitleKey, kTitleWatchedKey, kFitKey, kFitFontKey, kFitWidthKey;

@interface UIView (SGREncoreBox)
- (BOOL)isHighlighted;
@end

@interface SGRSearchCardPlate : UIView
@end

@implementation SGRSearchCardPlate
+ (Class)layerClass {
    return CAGradientLayer.class;
}
@end

@interface SGRSearchCardParts : NSObject
@property (nonatomic) SGRSearchCardPlate *plate;
@property (nonatomic) UIVisualEffectView *glass;
@property (nonatomic) UIColor *color;
@end

@implementation SGRSearchCardParts
@end

static NSMutableSet<NSString *> *sg_loggedMessages;
#define kLogFormat @"redesign search: %@"

static BOOL isCategoryCard(UIView *box) {
    return [box.superview.accessibilityIdentifier isEqualToString:@"Components.UI.CategoryCardBrowse"];
}

// The Box's animationLayer: a shape layer no view owns.
static CAShapeLayer *fillLayerOf(UIView *box) {
    for (CALayer *layer in box.layer.sublayers) {
        if ([layer isKindOfClass:CAShapeLayer.class] && ![layer.delegate isKindOfClass:UIView.class]) return (CAShapeLayer *)layer;
    }
    return nil;
}

// Any other shape layer of the Box's that paints goes too: the glass is the card's only surface.
static void hideFills(UIView *box) {
    for (CALayer *layer in box.layer.sublayers) {
        if (![layer isKindOfClass:CAShapeLayer.class] || [layer.delegate isKindOfClass:UIView.class] || layer.hidden) continue;
        if (((CAShapeLayer *)layer).fillColor) layer.hidden = YES;
    }
}

// The Box's content view: its one subview of its own size that clips.
static UIView *contentOf(UIView *box) {
    for (UIView *sub in box.subviews) {
        if (sub.clipsToBounds && CGSizeEqualToSize(sub.bounds.size, box.bounds.size)) return sub;
    }
    return nil;
}

static void roundCorners(UIView *view, CGFloat radius) {
    CALayer *layer = view.layer;
    if (layer.cornerRadius != radius) layer.cornerRadius = radius;
    if (layer.cornerCurve != kCACornerCurveContinuous) layer.cornerCurve = kCACornerCurveContinuous;
}

static UIColor *darker(UIColor *color) {
    CGFloat hue = 0, saturation = 0, brightness = 0, alpha = 1;
    if (![color getHue:&hue saturation:&saturation brightness:&brightness alpha:&alpha]) return color;
    return [UIColor colorWithHue:hue saturation:saturation brightness:brightness * kFarBrightness alpha:alpha];
}

static BOOL glassAllowed(void) {
    if (SGRReduceTransparency()) return NO;
    if (@available(iOS 26.0, *)) return YES;
    return NO;
}

static SGRSearchCardParts *partsIn(UIView *box, UIView *content) {
    SGRSearchCardParts *parts = objc_getAssociatedObject(box, &kPartsKey);
    if (!parts) {
        parts = [SGRSearchCardParts new];
        SGRSearchCardPlate *plate = [SGRSearchCardPlate new];
        plate.userInteractionEnabled = NO;
        plate.accessibilityElementsHidden = YES;
        plate.layer.zPosition = -2;
        CAGradientLayer *gradient = (CAGradientLayer *)plate.layer;
        gradient.startPoint = CGPointMake(0, 0);
        gradient.endPoint = CGPointMake(1, 1);
        parts.plate = plate;
        objc_setAssociatedObject(box, &kPartsKey, parts, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    // Behind the cover and the title whatever order Spotify keeps its own views in, by depth.
    if (parts.plate.superview != content) [content insertSubview:parts.plate atIndex:0];
    if (glassAllowed() && !parts.glass) {
        UIVisualEffectView *glass = [UIVisualEffectView new];
        // Dark like every glass of the redesign's, rather than by grace of the navigation stack Spotify
        // hosts the page in (Navbar/TabBar.x).
        glass.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
        glass.userInteractionEnabled = NO;
        glass.accessibilityElementsHidden = YES;
        glass.layer.zPosition = -1;
        parts.glass = glass;
        parts.color = nil;
    }
    if (parts.glass && parts.glass.superview != content) [content insertSubview:parts.glass aboveSubview:parts.plate];
    if (parts.glass) parts.glass.hidden = !glassAllowed();
    return parts;
}

static void paint(SGRSearchCardParts *parts, UIColor *color) {
    if (parts.color && CGColorEqualToColor(parts.color.CGColor, color.CGColor)) return;
    parts.color = color;
    ((CAGradientLayer *)parts.plate.layer).colors = @[(id)color.CGColor, (id)darker(color).CGColor];
    if (@available(iOS 26.0, *)) {
        if (parts.glass) {
            UIGlassEffect *effect = [UIGlassEffect effectWithStyle:UIGlassEffectStyleClear];
            effect.tintColor = [color colorWithAlphaComponent:kTintAlpha];
            parts.glass.effect = effect;
        }
    }
}

// The title the Music app's tiles have: one size and weight on every card (Spotify draws 16 or 14 by the length of the
// name), kTitleInset in from the top leading corner on every card, on up to kTitleLines lines as wide as Spotify's
// label, which keeps clear of the turned cover. Spotify's label goes transparent and still measures the card; this one
// takes its text and color on every pass of the content view and on every text Spotify sets on its label (a reused
// card is given its new name without a pass), so it never shows the last card's.
static UILabel *spotifyTitleIn(UIView *content, UIView **holder) {
    for (UIView *sub in content.subviews) {
        if (!SGClassNamed(sub.class, @"EncoreLabel")) continue;
        for (UIView *inner in sub.subviews) {
            if (![inner isKindOfClass:UILabel.class]) continue;
            if (holder) *holder = sub;
            return (UILabel *)inner;
        }
    }
    // A newer Browse card can supply the label directly or inside another stack.
    if (SGRFocus()) {
        UILabel *ours = objc_getAssociatedObject(content, &kTitleKey);
        UILabel *title = (UILabel *)SGFirstView(content, ^BOOL(UIView *v) {
            return v != ours && [v isKindOfClass:UILabel.class] && ((UILabel *)v).text.length;
        });
        if (title && holder) *holder = title.superview;
        return title;
    }
    return nil;
}

// The widest word of the text in the font, by the text's own word boundaries: a language written without spaces breaks
// between any two of its words, so none of them is wide.
static CGFloat widestWord(NSString *text, UIFont *font) {
    __block CGFloat widest = 0;
    [text enumerateSubstringsInRange:NSMakeRange(0, text.length) options:NSStringEnumerationByWords
                          usingBlock:^(NSString *word, NSRange range, NSRange enclosing, BOOL *stop) {
        widest = MAX(widest, [word sizeWithAttributes:@{NSFontAttributeName: font}].width);
    }];
    return ceil(widest);
}

// Whether the text stands in the width on kTitleLines lines with no word broken.
static BOOL titleFits(NSString *text, UIFont *font, CGFloat width) {
    if (width <= 0 || widestWord(text, font) > width) return NO;
    CGRect box = [text boundingRectWithSize:CGSizeMake(width, CGFLOAT_MAX) options:NSStringDrawingUsesLineFragmentOrigin
                                 attributes:@{NSFontAttributeName: font} context:nil];
    return ceil(box.size.height) <= ceil(font.lineHeight * kTitleLines) + 1;
}

// Fit the title beside the artwork, using the full width above the art on taller
// cards if necessary. Cache the result by text, geometry and text size.
static UIFont *focusTitleFont(UILabel *mine, NSString *text, CGFloat narrow, CGFloat full, CGFloat *width) {
    UIFont *base = SGCategoryCappedFont(UIFontTextStyleHeadline, UIFontWeightBold, UIContentSizeCategoryExtraLarge);
    NSString *key = [NSString stringWithFormat:@"%@\n%.1f %.1f %.2f", text ?: @"", narrow, full, base.pointSize];
    UIFont *kept = objc_getAssociatedObject(mine, &kFitFontKey);
    if (kept && [objc_getAssociatedObject(mine, &kFitKey) isEqualToString:key]) {
        *width = [objc_getAssociatedObject(mine, &kFitWidthKey) doubleValue];
        return kept;
    }
    UIFont *font = base;
    *width = narrow;
    if (text.length && !titleFits(text, base, narrow)) {
        *width = full;
        size_t steps = sizeof(kFocusTitleSteps) / sizeof(kFocusTitleSteps[0]);
        for (size_t i = 0; i < steps; i++) {
            font = kFocusTitleSteps[i] == 1 ? base : [base fontWithSize:round(base.pointSize * kFocusTitleSteps[i])];
            if (titleFits(text, font, full)) break;
        }
    }
    objc_setAssociatedObject(mine, &kFitKey, key, OBJC_ASSOCIATION_COPY_NONATOMIC);
    objc_setAssociatedObject(mine, &kFitFontKey, font, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(mine, &kFitWidthKey, @(*width), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return font;
}

static UIView *focusArtwork(UIView *content) {
    if (content.bounds.size.width < 100 || content.bounds.size.height < 44) return nil;
    for (UIView *art in content.subviews) {
        if ([art.accessibilityIdentifier isEqualToString:@"Encore.ImageView"] && !art.hidden && art.bounds.size.width > 0) return art;
    }
    return nil;
}

// Keep the cover in its own view so Spotify handles asynchronous images and reuse.
// Compute from center and bounds to avoid accumulating transforms on repeated passes.
static void placeFocusCover(UIView *art, BOOL rtl, BOOL compact, CGFloat side, CGRect title) {
    CGFloat width = art.superview.bounds.size.width, height = art.superview.bounds.size.height;
    CGFloat original = MAX(art.bounds.size.width, art.bounds.size.height);
    if (!compact && title.size.width > width - 2 * kFocusTitleInset - side - 8) {
        side = MIN(side, height - CGRectGetMaxY(title) - 12);
    }
    CGFloat x = kFocusTitleInset + side / 2;
    CGFloat y = compact ? height / 2 : height - side / 2 - 8;
    CGAffineTransform position = CGAffineTransformMakeTranslation((rtl ? x : width - x) - art.center.x, y - art.center.y);
    CGAffineTransform placed = CGAffineTransformScale(position, side / original, side / original);
    if (!CGAffineTransformEqualToTransform(art.transform, placed)) art.transform = placed;
}

static void placeTitle(UIView *content) {
    UIView *holder = nil;
    UILabel *theirs = spotifyTitleIn(content, &holder);
    UILabel *mine = objc_getAssociatedObject(content, &kTitleKey);
    if (!theirs) {
        mine.hidden = YES;
        return;
    }
    if (!mine) {
        mine = [UILabel new];
        mine.numberOfLines = kTitleLines;
        mine.lineBreakMode = NSLineBreakByTruncatingTail;
        mine.userInteractionEnabled = NO;
        objc_setAssociatedObject(content, &kTitleKey, mine, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (mine.superview != content) [content addSubview:mine];
    else if (content.subviews.lastObject != mine) [content bringSubviewToFront:mine];
    mine.hidden = NO;
    if (!objc_getAssociatedObject(theirs, &kTitleWatchedKey)) {
        objc_setAssociatedObject(theirs, &kTitleWatchedKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        __weak UIView *weakContent = content;
        SGRObserveText(theirs, ^(UILabel *label) { if (weakContent) placeTitle(weakContent); });
    }
    BOOL focus = SGRFocus();
    CGFloat inset = focus ? kFocusTitleInset : kTitleInset;
    CGFloat full = MAX(0, content.bounds.size.width - 2 * inset);
    BOOL rtl = content.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    BOOL compact = focus && content.bounds.size.height < 92;
    UIView *artwork = focus ? focusArtwork(content) : nil;
    CGFloat availableHeight = compact ? content.bounds.size.height - 20 : content.bounds.size.height * 0.48;
    CGFloat art = artwork ? floor(MIN(content.bounds.size.width * 0.32, availableHeight)) : 0;
    CGFloat width = focus ? MAX(0, full - (art ? art + 8 : 0)) : MIN(holder.bounds.size.width, full);
    UIFont *font = focus ? focusTitleFont(mine, theirs.text, width, compact ? width : full, &width)
                         : SGCategoryCappedFont(UIFontTextStyleHeadline, UIFontWeightSemibold, UIContentSizeCategoryLarge);
    if (![mine.font isEqual:font]) mine.font = font;
    if (![mine.text ?: @"" isEqualToString:theirs.text ?: @""]) mine.text = theirs.text;
    if (theirs.textColor && ![mine.textColor isEqual:theirs.textColor]) mine.textColor = theirs.textColor;
    // UIKit skips the transparent original. Mirror standalone labels only; a card that
    // presents itself to VoiceOver keeps its own label, action and focus target.
    BOOL standalone = focus && theirs.isAccessibilityElement && !holder.isAccessibilityElement &&
                      !content.isAccessibilityElement && !content.superview.isAccessibilityElement &&
                      !content.superview.superview.isAccessibilityElement;
    mine.isAccessibilityElement = standalone;
    mine.accessibilityElementsHidden = !standalone;
    if (standalone) mine.accessibilityLabel = theirs.accessibilityLabel ?: theirs.text;
    if (theirs.alpha != 0) theirs.alpha = 0;
    CGFloat height = ceil([mine sizeThatFits:CGSizeMake(width, CGFLOAT_MAX)].height);
    CGFloat y = inset;
    if (compact) {
        height = MIN(height, MAX(0, content.bounds.size.height - 8));
        y = floor((content.bounds.size.height - height) / 2);
    } else if (focus) {
        height = MIN(height, MAX(0, content.bounds.size.height - 2 * inset));
    }
    mine.textAlignment = NSTextAlignmentNatural;
    CGRect frame = CGRectMake(rtl ? content.bounds.size.width - inset - width : inset, y, width, height);
    if (!CGRectEqualToRect(mine.frame, frame)) mine.frame = frame;
    if (artwork) placeFocusCover(artwork, rtl, compact, art, frame);
}

static void roundCover(UIView *content, CGFloat radius) {
    for (UIView *sub in content.subviews) {
        if (![sub.accessibilityIdentifier isEqualToString:@"Encore.ImageView"]) continue;
        for (UIView *image in sub.subviews) {
            if (![image isKindOfClass:UIImageView.class]) continue;
            roundCorners(image, radius);
            if (!image.layer.masksToBounds) image.layer.masksToBounds = YES;
        }
    }
}

static void watchTitle(UIView *content) {
    if (objc_getAssociatedObject(content, &kTitleWatchedKey)) return;
    objc_setAssociatedObject(content, &kTitleWatchedKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    SGRObserveLayout(content, ^(UIView *view) { placeTitle(view); });
}

// The Focus layout's card. The color is Spotify's fill layer, left alone, so nothing here waits for it: only the
// corners, the title and the cover are the redesign's. The Box cuts the card, as on glass, since Spotify puts its own
// 4pt back on the content view between passes.
static void styleFocus(UIView *box) {
    UIView *content = contentOf(box);
    if (!content) {
        SGLogOnce(&sg_loggedMessages, @"a category card without its content view, left as Spotify's", kLogFormat);
        return;
    }
    roundCorners(box, SGRRadiusCover);
    if (!box.layer.masksToBounds) box.layer.masksToBounds = YES;
    roundCorners(content, SGRRadiusCover);
    placeTitle(content);
    watchTitle(content);
    roundCover(content, kFocusCoverRadius);
    SGLogOnce(&sg_loggedMessages, @"category cards flat on their color, the Focus layout", kLogFormat);
}

static void style(UIView *box) {
    if (!isCategoryCard(box)) return;
    if (SGRFocus()) {
        styleFocus(box);
        return;
    }
    UIView *content = contentOf(box);
    CAShapeLayer *fill = fillLayerOf(box);
    if (!content || !fill) {
        SGLogOnce(&sg_loggedMessages, ([NSString stringWithFormat:@"a category card without its %@, left as Spotify's", content ? @"fill layer" : @"content view"]), kLogFormat);
        return;
    }
    // A pressed card's fill is Spotify's pressed shade; the color is taken while it is not pressed.
    CGColorRef fillColor = fill.fillColor;
    SGRSearchCardParts *parts = partsIn(box, content);
    if (fillColor && CGColorGetAlpha(fillColor) > 0 && ![box isHighlighted]) paint(parts, [UIColor colorWithCGColor:fillColor]);
    if (!parts.color) return;
    hideFills(box);

    // The card is cut at the card radius by the Box, which clips already and which Spotify gives no radius. Spotify puts
    // its own 4pt back on the content view between layout passes, and the color and the cover then showed past the glass
    // at the corners (on the phone, 2026-09-17); the content view keeps the card radius only for as long as it lasts.
    if (content.layer.cornerRadius != SGRRadiusCard && objc_getAssociatedObject(box, &kRoundedKey)) {
        SGLogOnce(&sg_loggedMessages, ([NSString stringWithFormat:@"Spotify set a card's content radius back to %.0f; the Box's corner holds", content.layer.cornerRadius]), kLogFormat);
    }
    objc_setAssociatedObject(box, &kRoundedKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    roundCorners(box, SGRRadiusCard);
    if (!box.layer.masksToBounds) box.layer.masksToBounds = YES;
    roundCorners(content, SGRRadiusCard);
    CGRect bounds = content.bounds;
    if (!CGRectEqualToRect(parts.plate.frame, bounds)) parts.plate.frame = bounds;
    if (parts.glass && !CGRectEqualToRect(parts.glass.frame, bounds)) {
        parts.glass.frame = bounds;
        SGShapeGlass(parts.glass, SGRRadiusCard, NO);
    }
    placeTitle(content);
    watchTitle(content);
    roundCover(content, SGRRadiusThumb);
    SGLogOnce(&sg_loggedMessages, parts.glass ? @"category cards on tinted glass" : @"category cards on their color, no glass", kLogFormat);
}

%hook _TtCE16Encore_LayoutKitO16EncoreFoundation6Encore3Box
- (void)layoutSubviews {
    %orig;
    style((UIView *)self);
}

- (void)setHighlighted:(BOOL)highlighted {
    UIView *box = (UIView *)self;
    BOOL was = [box isHighlighted];
    %orig;
    if (was == highlighted || !isCategoryCard(box)) return;
    SGRAnimate(SGRMotionPress, ^{
        box.transform = highlighted ? CGAffineTransformMakeScale(kPressScale, kPressScale) : CGAffineTransformIdentity;
    }, nil);
}
%end

%ctor {
    if (!SGRedesignedUI()) return;
    // Switched off (SGRKeySearchGlassCards), the cards are Spotify's own; the Focus layout's are flat either way.
    if (!SGRFocus() && !SGEnabled(SGRKeySearchGlassCards)) return;
    %init;
    SGRequireClasses(@[@"_TtCE16Encore_LayoutKitO16EncoreFoundation6Encore3Box"]);
}
