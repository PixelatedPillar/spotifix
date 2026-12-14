// Home shortcuts keep Spotify's button, constraints, artwork and playback indicator. A single translucent
// layer softens the cover tint behind the words. Its base color follows the image as it arrives, using
// the same off-main palette cache as Top picks.
//
// Tree (trees/home 3 more scrolled.txt:36-50, 2026-09-17): InteractableLayoutBackingButton id=Shortcut.Card.Home
// 181x48 clips > UIView 181x48 bg=#FFFFFF@0.10 (the fill), then Encore.StackView > AutoLayoutStackView >
// UIView 173x48 (the row) > UIView {0, 0} 48x48 bg=#000000@0.90 r=4 (the cover's square) > Encore.ImageView >
// UIImageView 48x48 and the PlaceholderView; then the row's 8pt spacer and the title's stack at x 56.
#import "Core/SGCore.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Home.h"
#import "Redesigned/Kit/SGRFocus.h"

// The cover's rounded corners follow the inside of the 14pt tile with a constant 5pt gap.
const CGFloat SGRHomeTileRadius = 14;
static const CGFloat kInset = 5, kCoverRadiusBefore = 4, kTrailing = 10;
static char kSurfaceKey, kImageKey, kShownKey, kTitleKey, kMineKey, kPlayingKey, kOwnershipKey, kPosterKey;

// Tints already worked out, by the image object while it lives, one table per strength (main thread only).
static NSMapTable<UIImage *, UIColor *> *tints(BOOL strong) {
    static NSMapTable *tables[2];
    if (!tables[strong]) tables[strong] = [NSMapTable weakToStrongObjectsMapTable];
    return tables[strong];
}

static UIColor *untinted(void) {
    static UIColor *color;
    if (!color) color = SGRElevated(UIColor.blackColor);
    return color;
}

static BOOL isPosterTile(UIView *tile) {
    return SGRHomeShowcase() && tile.bounds.size.height >= 90 && tile.bounds.size.width >= 60;
}

static BOOL solidShortcuts(void) {
    return UIAccessibilityIsReduceTransparencyEnabled() || UIAccessibilityDarkerSystemColorsEnabled();
}

static UIColor *surfaceColor(UIColor *color, BOOL poster) {
    color = color ?: untinted();
    if (!SGRHomeShortcutGlass()) return SGRFocus() ? [color colorWithAlphaComponent:0.60] : color;
    if (solidShortcuts()) return [color colorWithAlphaComponent:1];
    return [color colorWithAlphaComponent:poster ? 0.72 : (SGRFocus() ? 0.54 : 0.60)];
}

@interface SGRTileParts : NSObject
@property (nonatomic, weak) UIView *fill;
@property (nonatomic, weak) UIView *square;
@property (nonatomic, weak) UIImageView *cover;
@end

@implementation SGRTileParts
@end

static SGRTileParts *partsOf(UIView *tile) {
    UIView *holder = SGRFindByIdentifier(tile, @"Encore.ImageView", &kImageKey);
    SGRTileParts *parts = [SGRTileParts new];
    for (UIView *sub in holder.subviews) {
        if ([sub isKindOfClass:UIImageView.class]) parts.cover = (UIImageView *)sub;
    }
    parts.square = holder.superview;
    UIView *first = tile.subviews.firstObject;
    if (object_getClass(first) == UIView.class && CGRectEqualToRect(first.frame, tile.bounds)) parts.fill = first;
    return parts;
}

// The reflection sits in the top few points. The rest is the cover tint with a little shade at the foot.
// The gradient is the surface's own layer, behind the artwork and text.
@interface SGRShortcutSurface : UIView
@property (nonatomic) BOOL poster;
@end

@implementation SGRShortcutSurface
+ (Class)layerClass { return CAGradientLayer.class; }

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.layer.cornerRadius = SGRHomeTileRadius;
    self.layer.cornerCurve = kCACornerCurveContinuous;
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    [center addObserver:self selector:@selector(refreshLight:) name:UIAccessibilityReduceTransparencyStatusDidChangeNotification object:nil];
    [center addObserver:self selector:@selector(refreshLight:) name:UIAccessibilityDarkerSystemColorsStatusDidChangeNotification object:nil];
    [self refreshLight:nil];
    return self;
}

- (void)setPoster:(BOOL)poster {
    if (_poster == poster) return;
    _poster = poster;
    [self refreshLight:nil];
}

- (void)refreshLight:(NSNotification *)note {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ [self refreshLight:nil]; });
        return;
    }
    CAGradientLayer *light = (CAGradientLayer *)self.layer;
    light.startPoint = CGPointMake(0.5, 0);
    light.endPoint = CGPointMake(0.5, 1);
    if (solidShortcuts()) {
        light.colors = nil;
        light.locations = nil;
        light.borderWidth = 0;
    } else if (_poster) {
        // Showcase keeps its darker caption area when a compact tile is reused as a poster.
        light.colors = @[(id)[UIColor colorWithWhite:1 alpha:0.10].CGColor,
                         (id)[UIColor colorWithWhite:1 alpha:0.015].CGColor,
                         (id)[UIColor colorWithWhite:0.09 alpha:0.52].CGColor];
        light.locations = @[@0, @0.35, @1];
        light.borderWidth = 0.5;
        light.borderColor = [UIColor colorWithWhite:1 alpha:0.10].CGColor;
    } else {
        light.colors = @[(id)[UIColor colorWithWhite:1 alpha:0.085].CGColor,
                         (id)[UIColor colorWithWhite:1 alpha:0.030].CGColor,
                         (id)[UIColor colorWithWhite:1 alpha:0].CGColor,
                         (id)[UIColor colorWithWhite:0 alpha:0].CGColor,
                         (id)[UIColor colorWithWhite:0 alpha:0.065].CGColor];
        light.locations = @[@0, @0.045, @0.34, @0.66, @1];
        light.borderWidth = 1 / MAX(2, self.traitCollection.displayScale ?: UIScreen.mainScreen.scale);
        light.borderColor = [UIColor colorWithWhite:1 alpha:0.065].CGColor;
    }
    self.backgroundColor = surfaceColor(self.backgroundColor, _poster);
}
@end

static UIView *surfaceIn(UIView *tile, UIView *fill) {
    UIView *surface = objc_getAssociatedObject(tile, &kSurfaceKey);
    if (!surface) {
        surface = SGRHomeShortcutGlass() ? [SGRShortcutSurface new] : [UIView new];
        surface.userInteractionEnabled = NO;
        surface.accessibilityElementsHidden = YES;
        if (!SGRHomeShortcutGlass()) surface.backgroundColor = surfaceColor(nil, NO);
        objc_setAssociatedObject(tile, &kSurfaceKey, surface, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (surface.superview != tile) {
        if (fill) [tile insertSubview:surface aboveSubview:fill];
        else [tile insertSubview:surface atIndex:0];
    }
    if (!CGRectEqualToRect(surface.frame, tile.bounds)) surface.frame = tile.bounds;
    if (SGRHomeShortcutGlass()) ((SGRShortcutSurface *)surface).poster = isPosterTile(tile);
    return surface;
}

// The square scaled about its center so it clears the tile's edges by kInset, and everything after it in the
// row moved in by what that took off its trailing side.
static void inset(UIView *square) {
    CGFloat side = square.bounds.size.height;
    if (side <= kInset * 4) return;
    CGFloat scale = (side - kInset * 2) / side;
    CGAffineTransform shrink = CGAffineTransformMakeScale(scale, scale);
    if (!CGAffineTransformEqualToTransform(square.transform, shrink)) square.transform = shrink;
    CALayer *layer = square.layer;
    // The radius is drawn scaled with the square.
    CGFloat radius = (SGRHomeShortcutGlass() ? SGRHomeTileRadius - kInset : kCoverRadiusBefore) / scale;
    if (layer.cornerRadius != radius) layer.cornerRadius = radius;
    if (layer.cornerCurve != kCACornerCurveContinuous) layer.cornerCurve = kCACornerCurveContinuous;
    if (!layer.masksToBounds) layer.masksToBounds = YES;

    // Glass shortcuts position their own title. Plain shortcuts keep the Spotify stack and its spacing.
    if (SGRHomeShortcutGlass()) return;
    CGAffineTransform follow = CGAffineTransformMakeTranslation(-square.bounds.size.width * (1 - scale) / 2, 0);
    BOOL after = NO;
    for (UIView *sibling in square.superview.subviews) {
        if (sibling == square) {
            after = YES;
            continue;
        }
        if (after && !CGAffineTransformEqualToTransform(sibling.transform, follow)) sibling.transform = follow;
    }
}

// Measure from the actual artwork edge, including when Spotify lays out the cover on the right.
// Spotify's label stays in the stack for sizing and accessibility.
static void retitle(UIView *tile, UIView *square) {
    CGRect art = [square convertRect:square.bounds toView:tile];
    BOOL right = CGRectGetMidX(art) > CGRectGetMidX(tile.bounds);

    UIView *theirs = SGRFindByIdentifier(tile, @"Shortcut.Card.Home.Content.title-internal", &kTitleKey);
    if (![theirs isKindOfClass:UILabel.class]) return;
    UILabel *mine = objc_getAssociatedObject(tile, &kMineKey);
    if (!mine) {
        mine = [UILabel new];
        mine.numberOfLines = 2;
        mine.lineBreakMode = NSLineBreakByTruncatingTail;
        mine.textColor = SGRPrimary();
        mine.userInteractionEnabled = NO;
        mine.accessibilityElementsHidden = YES;
        objc_setAssociatedObject(tile, &kMineKey, mine, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    UIFont *font = [[UIFontMetrics metricsForTextStyle:UIFontTextStyleSubheadline]
        scaledFontForFont:[UIFont systemFontOfSize:SGRFocus() ? 13 : 14 weight:UIFontWeightSemibold] maximumPointSize:15];
    if (![mine.font isEqual:font]) mine.font = font;
    NSString *text = ((UILabel *)theirs).text;
    if (text ? ![mine.text isEqualToString:text] : mine.text != nil) mine.text = text;
    if (theirs.alpha != 0) theirs.alpha = 0;
    if (mine.superview != tile) [tile addSubview:mine];

    NSTextAlignment alignment = right ? NSTextAlignmentRight : NSTextAlignmentLeft;
    if (mine.textAlignment != alignment) mine.textAlignment = alignment;
    CGFloat x = right ? kTrailing : CGRectGetMaxX(art) + SGRGrid;
    CGFloat end = right ? CGRectGetMinX(art) - SGRGrid : CGRectGetWidth(tile.bounds) - kTrailing;
    UIView *playing = SGRFindByIdentifier(tile, @"Shortcut.Card.Home.Content.playback", &kPlayingKey);
    if (playing && !playing.hidden) {
        // UIView.center is independent of its transform. A second pass uses the same source geometry
        // without resetting Spotify's view, avoiding two transform writes per tile on each layout.
        CGPoint base = [playing.superview convertPoint:playing.center toView:tile];
        CGFloat width = CGRectGetWidth(playing.bounds);
        if (width > 0 && (right ? base.x < end : base.x > x)) {
            CGFloat target = right ? x + width / 2 : end - width / 2;
            CGAffineTransform moved = CGAffineTransformMakeTranslation(target - base.x, CGRectGetMidY(tile.bounds) - base.y);
            if (!CGAffineTransformEqualToTransform(playing.transform, moved)) playing.transform = moved;
            if (right) x += width + SGRGrid;
            else end -= width + SGRGrid;
        }
    }
    CGRect frame = CGRectMake(x, 0, MAX(0, end - x), tile.bounds.size.height);
    if (!CGRectEqualToRect(mine.frame, frame)) mine.frame = frame;
}

void SGRHomeUnstyleTile(UIView *button) {
    objc_setAssociatedObject(button, &kOwnershipKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    UIView *surface = objc_getAssociatedObject(button, &kSurfaceKey);
    UILabel *mine = objc_getAssociatedObject(button, &kMineKey);
    if (!surface && !mine) return;
    if (objc_getAssociatedObject(button, &kPosterKey)) {
        partsOf(button).square.alpha = 1;
        objc_setAssociatedObject(button, &kPosterKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    [surface removeFromSuperview];
    [mine removeFromSuperview];
    objc_setAssociatedObject(button, &kSurfaceKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(button, &kMineKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(button, &kShownKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    UIView *theirs = SGRFindByIdentifier(button, @"Shortcut.Card.Home.Content.title-internal", &kTitleKey);
    if (theirs.alpha == 0) theirs.alpha = 1;
    UIView *playing = SGRFindByIdentifier(button, @"Shortcut.Card.Home.Content.playback", &kPlayingKey);
    if (playing && !CGAffineTransformIsIdentity(playing.transform)) playing.transform = CGAffineTransformIdentity;
    UIView *square = partsOf(button).square;
    for (UIView *sibling in square.superview.subviews) {
        if (!CGAffineTransformIsIdentity(sibling.transform)) sibling.transform = CGAffineTransformIdentity;
    }
}

static void tint(UIView *tile, UIView *surface, UIColor *color, BOOL animated) {
    BOOL poster = isPosterTile(tile);
    color = surfaceColor(color, poster);
    if ([surface.backgroundColor isEqual:color]) return;
    if (!animated || !tile.window || (SGRHomeShortcutGlass() && !poster)) {
        surface.backgroundColor = color;
        return;
    }
    SGRAnimate(SGRMotionFade, ^{ surface.backgroundColor = color; }, nil);
}

// The original stack still owns the title, playing indicator and asynchronously loaded cover.
// Put a square copy above a one-line caption only in the taller four-column cells.
static void poster(UIView *tile, SGRTileParts *parts, UIView *surface) {
    CGFloat width = tile.bounds.size.width, height = tile.bounds.size.height;
    CGFloat side = floor(MIN(width - 8, height - 28));
    CGRect art = CGRectMake(floor((width - side) / 2), floor((height - 20 - side) / 2), side, side);
    UIImageView *image = objc_getAssociatedObject(tile, &kPosterKey);
    if (!image) {
        image = [UIImageView new];
        image.userInteractionEnabled = NO;
        image.accessibilityElementsHidden = YES;
        image.contentMode = UIViewContentModeScaleAspectFill;
        image.clipsToBounds = YES;
        image.layer.cornerCurve = kCACornerCurveContinuous;
        image.layer.cornerRadius = 10;
        objc_setAssociatedObject(tile, &kPosterKey, image, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (image.superview != surface) [surface addSubview:image];
    if (image.image != parts.cover.image) image.image = parts.cover.image;
    if (!CGRectEqualToRect(image.frame, art)) image.frame = art;
    if (parts.square.alpha != 0) parts.square.alpha = 0;
    UILabel *source = (UILabel *)SGRFindByIdentifier(tile, @"Shortcut.Card.Home.Content.title-internal", &kTitleKey);
    if (![source isKindOfClass:UILabel.class]) return;
    UILabel *label = objc_getAssociatedObject(tile, &kMineKey);
    if (!label) {
        label = [UILabel new];
        label.textColor = SGRPrimary();
        label.userInteractionEnabled = NO;
        label.accessibilityElementsHidden = YES;
        objc_setAssociatedObject(tile, &kMineKey, label, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (label.superview != tile) [tile addSubview:label];
    if (source.alpha != 0) source.alpha = 0;
    if (![label.text isEqualToString:source.text]) label.text = source.text;
    label.numberOfLines = 1;
    label.textAlignment = NSTextAlignmentCenter;
    label.font = [UIFont systemFontOfSize:12 weight:UIFontWeightSemibold];
    CGRect caption = CGRectMake(5, height - 24, width - 10, 20);
    UIView *playing = SGRFindByIdentifier(tile, @"Shortcut.Card.Home.Content.playback", &kPlayingKey);
    if (playing && !playing.hidden && playing.bounds.size.width > 0) {
        CGFloat reserved = playing.bounds.size.width + 3;
        BOOL rtl = tile.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
        CGPoint base = [playing.superview convertPoint:playing.center toView:tile];
        CGFloat target = rtl ? 6 + reserved / 2 : width - 6 - reserved / 2;
        playing.transform = CGAffineTransformMakeTranslation(target - base.x, CGRectGetMidY(caption) - base.y);
        caption.size.width = MAX(0, caption.size.width - reserved);
        if (rtl) caption.origin.x += reserved;
    }
    if (!CGRectEqualToRect(label.frame, caption)) label.frame = caption;
}

static void refresh(UIView *tile) {
    SGRTileParts *parts = partsOf(tile);
    UIImageView *cover = parts.cover;
    UIView *square = parts.square;
    BOOL tall = isPosterTile(tile);
    if (!cover || !square || (!tall && (square.bounds.size.width < 20 || tile.bounds.size.width <= square.bounds.size.width))) return;
    UIView *surface = surfaceIn(tile, parts.fill);
    if (tall) {
        poster(tile, parts, surface);
    } else {
        inset(square);
        if (SGRHomeShortcutGlass()) retitle(tile, square);
    }

    UIImage *image = cover.image;
    if (!image) {
        objc_setAssociatedObject(tile, &kShownKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        tint(tile, surface, nil, NO);
        return;
    }
    if (objc_getAssociatedObject(tile, &kShownKey) == image) return;
    objc_setAssociatedObject(tile, &kShownKey, image, OBJC_ASSOCIATION_RETAIN_NONATOMIC);

    __weak UIView *weakTile = tile;
    SGRHomeTintForCover(image, SGRHomeShortcutGlass(), ^(UIColor *color) {
        UIView *strongTile = weakTile;
        // A tile reused for another cover in the meantime has asked for that one.
        if (!strongTile || objc_getAssociatedObject(strongTile, &kShownKey) != image) return;
        tint(strongTile, surfaceIn(strongTile, partsOf(strongTile).fill), color, YES);
    });
}

void SGRHomeTintForCover(UIImage *image, BOOL strong, void (^completion)(UIColor *color)) {
    SGRHomeProbeEnd(SGRHomeProbeTint, SGRHomeProbeBegin());
    UIColor *known = [tints(strong) objectForKey:image];
    if (known) {
        completion(known);
        return;
    }
    [SGRPalette tintForImage:image surface:untinted() strong:strong completion:^(UIColor *color) {
        if (color) [tints(strong) setObject:color forKey:image];
        completion(color);
    }];
}

void SGRHomeStyleTile(UIView *tile) {
    CFTimeInterval began = SGRHomeProbeBegin();
    UIImageView *cover = partsOf(tile).cover;
    // Clear a reused poster before installing the next image observer.
    if (objc_getAssociatedObject(tile, &kPosterKey) && (tile.bounds.size.height < 90 || tile.bounds.size.width < 60)) {
        SGRHomeUnstyleTile(tile);
    }
    if (!cover) {
        SGRHomeProbeEnd(SGRHomeProbeTiles, began);
        return;
    }
    NSObject *ownership = objc_getAssociatedObject(tile, &kOwnershipKey);
    if (!ownership) {
        ownership = [NSObject new];
        objc_setAssociatedObject(tile, &kOwnershipKey, ownership, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    __weak UIView *weakTile = tile;
    // The block is replaced on every pass, so a cover taken into another tile tells the tile it is in now.
    SGRObserveImage(cover, ^(UIImageView *view) {
        UIView *strongTile = weakTile;
        if (strongTile && objc_getAssociatedObject(strongTile, &kOwnershipKey) == ownership
            && [view isDescendantOfView:strongTile]) refresh(strongTile);
    });
    refresh(tile);
    SGRHomeProbeEnd(SGRHomeProbeTiles, began);
}
