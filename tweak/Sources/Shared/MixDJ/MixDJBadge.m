// MixDJBadge.h: a disco ball drawn as a template image, kept per size and state; and the same ball in its own
// colors with its facets, for the headers.
#import "MixDJBadge.h"
#import "Core/SGBrand.h"

UIImage *SGMixDJBadge(BOOL on, CGFloat height) {
    static NSMutableDictionary<NSString *, UIImage *> *made;
    NSString *key = [NSString stringWithFormat:@"%d-%.1f", on, height];
    UIImage *image = made[key];
    if (image) return image;
    CGFloat h = height;
    CGSize size = CGSizeMake(round(h * 1.2), h);
    // The string it hangs from, then the ball under it, a little left of the middle so the sparkle has room.
    CGFloat hang = h * 0.12, r = (h - hang) / 2 - h * 0.02;
    CGPoint c = CGPointMake(r + h * 0.04, hang + r + h * 0.01);
    // The gaps between the mirror tiles, about a point at the player's size.
    CGFloat gap = MAX(0.75, h * 0.05);
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat preferredFormat];
    format.opaque = NO;
    image = [[[UIGraphicsImageRenderer alloc] initWithSize:size format:format] imageWithActions:^(UIGraphicsImageRendererContext *context) {
        CGContextRef g = context.CGContext;
        [UIColor.blackColor set];
        UIRectFill(CGRectMake(c.x - gap * 0.35, 0, gap * 0.7, c.y - r + 0.5));
        [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(c.x - r, c.y - r, 2 * r, 2 * r)] fill];
        // The tiles: rows cut by lines across, columns by the meridians of a sphere seen from the front.
        CGContextSetBlendMode(g, kCGBlendModeClear);
        UIBezierPath *cuts = [UIBezierPath bezierPath];
        for (NSNumber *f in @[@-0.62, @-0.22, @0.2, @0.6]) {
            CGFloat y = c.y + f.doubleValue * r;
            [cuts moveToPoint:CGPointMake(c.x - r, y)];
            [cuts addLineToPoint:CGPointMake(c.x + r, y)];
        }
        [cuts moveToPoint:CGPointMake(c.x, c.y - r)];
        [cuts addLineToPoint:CGPointMake(c.x, c.y + r)];
        for (NSNumber *f in @[@0.52, @0.86]) {
            CGFloat half = f.doubleValue * r;
            [cuts appendPath:[UIBezierPath bezierPathWithOvalInRect:CGRectMake(c.x - half, c.y - r, 2 * half, 2 * r)]];
        }
        cuts.lineWidth = gap;
        [cuts stroke];
        if (!on) return;
        // On: a sparkle at its top right, a four-pointed star with a clear ring round it.
        CGPoint s = CGPointMake(c.x + r * 0.98, hang + r * 0.18);
        CGFloat arm = h * 0.2;
        [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(s.x - arm * 0.75, s.y - arm * 0.75, arm * 1.5, arm * 1.5)] fill];
        CGContextSetBlendMode(g, kCGBlendModeNormal);
        UIBezierPath *star = [UIBezierPath bezierPath];
        for (int i = 0; i < 8; i++) {
            CGFloat angle = i * M_PI / 4 - M_PI_2, length = i % 2 ? arm * 0.28 : arm;
            CGPoint p = CGPointMake(s.x + length * cos(angle), s.y + length * sin(angle));
            if (i) [star addLineToPoint:p];
            else [star moveToPoint:p];
        }
        [star closePath];
        [star fill];
    }];
    image = [image imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
    if (!made) made = [NSMutableDictionary dictionary];
    made[key] = image;
    return image;
}

#pragma mark - The ball in its own colors

// A sphere seen from the front, tiled as a real mirror ball is: rows along its latitudes, each cut into as many
// tiles as fit round it there, so the tiles narrow toward the sides and the rows flatten toward the poles. Most are
// dark; a band of them from the upper left rim to the center catches the light; the lower right is darker still.
static const CGFloat kGap = 0.050;                              // half the gap between two tiles, as a part of a row's angle
static const int kSides = 4;                                    // segments in a tile's curved side
static const CGPoint kBandFrom = {-0.66, -0.56}, kBandTo = {0.00, -0.02};   // the band of light, in radii from the center, y down
static const CGFloat kBandHalf = 0.42;
static const CGFloat kBandGain = 1.7, kBandFade = 0.8, kBandNoise = 0.45;   // brightest near the rim, fading toward the center, uneven
static const CGFloat kShadeX = 0.62, kShadeY = 0.78, kShadeFrom = 0.34;     // the darker edge: tiles past this toward the lower right
static const CGFloat kStray = 0.07;                             // the share of dark tiles that catch a glint anyway
// The tiles in each row, top to bottom, and the seed that picks which of them catch the light: one drawing for the
// small sizes, one for a header's, one for the large.
static const int kRows5[] = {3, 4, 5, 4, 3}, kRows7[] = {3, 4, 6, 7, 6, 4, 3}, kRows9[] = {3, 5, 7, 8, 9, 8, 7, 5, 3};
static const uint32_t kSeed5 = 8, kSeed7 = 6, kSeed9 = 6;

typedef struct { CGFloat r, g, b; } SGBallInk;
typedef struct {
    SGBallInk base, tones[4], shade[2], mid, top, cap;
    CGFloat band;
} SGBallPalette;

static SGBallInk ink(uint32_t rgb) {
    return (SGBallInk){((rgb >> 16) & 0xFF) / 255.0, ((rgb >> 8) & 0xFF) / 255.0, (rgb & 0xFF) / 255.0};
}

static SGBallInk inkOf(UIColor *color) {
    CGFloat r = 0, g = 0, b = 0, a = 0;
    [color getRed:&r green:&g blue:&b alpha:&a];
    return (SGBallInk){r, g, b};
}

static SGBallInk blend(SGBallInk a, SGBallInk b, CGFloat t) {
    t = MAX(0, MIN(1, t));
    return (SGBallInk){a.r + (b.r - a.r) * t, a.g + (b.g - a.g) * t, a.b + (b.b - a.b) * t};
}

static UIColor *paint(SGBallInk c) {
    return [UIColor colorWithRed:c.r green:c.g blue:c.b alpha:1];
}

// Lit: dark violet-gray tiles, the band in the brand's lilac and mirror. Unlit: the same ball in grays, its band faint.
static SGBallPalette palette(BOOL lit) {
    if (lit) return (SGBallPalette){ink(0x0B0911), {ink(0x2F2946), ink(0x3A3356), ink(0x463E67), ink(0x524977)}, {ink(0x1F1A2E), ink(0x272138)},
                                    inkOf(SGBrandLilac()), inkOf(SGBrandMirror()), ink(0x8F7FBD), 1.0};
    return (SGBallPalette){ink(0x0A0A0B), {ink(0x2A2A2D), ink(0x333336), ink(0x3C3C40), ink(0x46464A)}, {ink(0x1A1A1C), ink(0x212124)},
                           ink(0x6E6E73), ink(0x98989E), ink(0x6C6C70), 0.45};
}

// A number from 0 up to 1 that is always the same for the same tile: which tiles shine is drawn once, not by chance.
static CGFloat chance(uint32_t seed, uint32_t row, uint32_t col, uint32_t salt) {
    uint32_t x = seed ^ ((row + 1) * 0x9E3779B1u) ^ ((col + 1) * 0x85EBCA77u) ^ ((salt + 1) * 0xC2B2AE3Du);
    x ^= x >> 16;
    x *= 0x7FEB352Du;
    x ^= x >> 15;
    x *= 0x846CA68Bu;
    x ^= x >> 16;
    return (x & 0xFFFFFF) / 16777216.0;
}

// The tile whose middle is at (sx, sy), in radii from the ball's center with y down.
static SGBallInk tileInk(const SGBallPalette *pal, uint32_t seed, uint32_t row, uint32_t col, CGFloat sx, CGFloat sy) {
    // How far along the band it is (0 at the rim, 1 at the center) and how near the band's line.
    CGFloat vx = kBandTo.x - kBandFrom.x, vy = kBandTo.y - kBandFrom.y;
    CGFloat u = ((sx - kBandFrom.x) * vx + (sy - kBandFrom.y) * vy) / (vx * vx + vy * vy);
    u = MAX(0, MIN(1, u));
    CGFloat t = MAX(0, 1 - hypot(sx - (kBandFrom.x + u * vx), sy - (kBandFrom.y + u * vy)) / kBandHalf);
    CGFloat s = (t * (kBandGain - kBandFade * u) - kBandNoise * chance(seed, row, col, 0)) * pal->band;
    s = MAX(0, MIN(1, s));
    CGFloat shade = sx * kShadeX + sy * kShadeY, pick = chance(seed, row, col, 1);
    SGBallInk dark = shade > kShadeFrom ? pal->shade[(int)(pick * 2)] : pal->tones[(int)(pick * 4)];
    if (s <= 0.08) {
        if (shade < 0.1 && chance(seed, row, col, 2) < kStray) return blend(dark, pal->mid, 0.45 * pal->band + 0.1);
        return dark;
    }
    if (s < 0.55) return blend(pal->tones[2], pal->mid, 0.25 + 0.75 * s / 0.55);
    return blend(pal->mid, pal->top, (s - 0.55) / 0.45);
}

// A four-pointed star round `s`, as the badge's sparkle is.
static UIBezierPath *sparkle(CGPoint s, CGFloat arm, CGFloat inner) {
    UIBezierPath *star = [UIBezierPath bezierPath];
    for (int i = 0; i < 8; i++) {
        CGFloat angle = i * M_PI / 4 - M_PI_2, length = i % 2 ? inner : arm;
        CGPoint p = CGPointMake(s.x + length * cos(angle), s.y + length * sin(angle));
        if (i) [star addLineToPoint:p];
        else [star moveToPoint:p];
    }
    [star closePath];
    return star;
}

UIImage *SGMixDJBall(BOOL lit, CGFloat height) {
    static NSMutableDictionary<NSString *, UIImage *> *made;
    if (!(height >= 1)) return [UIImage new];
    CGFloat scale = UIScreen.mainScreen.scale;
    NSString *key = [NSString stringWithFormat:@"%d-%.1f-%.1f", lit, height, scale];
    UIImage *image = made[key];
    if (image) return image;
    // The badge's own geometry: the string, the ball under it a little left of the middle, the sparkle's place.
    CGFloat h = height;
    CGSize size = CGSizeMake(round(h * 1.2), h);
    CGFloat hang = h * 0.12, r = (h - hang) / 2 - h * 0.02;
    CGPoint c = CGPointMake(r + h * 0.04, hang + r + h * 0.01);
    // Fewer, larger tiles at a small size, so they still read as tiles.
    int rows = h < 48 ? 5 : h <= 80 ? 7 : 9;
    const int *counts = rows == 5 ? kRows5 : rows == 7 ? kRows7 : kRows9;
    uint32_t seed = rows == 5 ? kSeed5 : rows == 7 ? kSeed7 : kSeed9;
    SGBallPalette pal = palette(lit);
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat preferredFormat];
    format.opaque = NO;
    format.scale = scale;
    image = [[[UIGraphicsImageRenderer alloc] initWithSize:size format:format] imageWithActions:^(UIGraphicsImageRendererContext *context) {
        CGContextRef g = context.CGContext;
        // The string, as wide as the badge's and where the badge's is (the root header carries it on up to its top
        // edge in this same white: App/RootHeader.m), down to the cap.
        CGFloat string = MAX(1, h * 0.05 * 0.7);
        [[UIColor colorWithWhite:1 alpha:0.28] set];
        UIRectFill(CGRectMake(c.x - string / 2, 0, string, c.y - r));
        // The ball's body shows only as the gaps between its tiles.
        [paint(pal.base) set];
        [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(c.x - r, c.y - r, 2 * r, 2 * r)] fill];
        CGFloat step = M_PI / rows, gap = kGap * step;
        for (int row = 0; row < rows; row++) {
            CGFloat top = M_PI_2 - row * step - gap, bottom = M_PI_2 - (row + 1) * step + gap, mid = (top + bottom) / 2;
            int n = counts[row];
            // The gap between two tiles of a row is as wide on the ball as the gap between two rows.
            CGFloat span = M_PI / n, inset = MIN(gap / MAX(cos(mid), 0.2), span * 0.2);
            for (int col = 0; col < n; col++) {
                CGFloat a = -M_PI_2 + col * span + inset, b = -M_PI_2 + (col + 1) * span - inset;
                // Its top and bottom edges lie along the row; its sides follow the sphere, down one and up the other.
                UIBezierPath *tile = [UIBezierPath bezierPath];
                for (int k = 0; k <= kSides; k++) {
                    CGFloat phi = top + (bottom - top) * k / kSides;
                    CGPoint p = CGPointMake(c.x + r * cos(phi) * sin(b), c.y - r * sin(phi));
                    if (k) [tile addLineToPoint:p];
                    else [tile moveToPoint:p];
                }
                for (int k = kSides; k >= 0; k--) {
                    CGFloat phi = top + (bottom - top) * k / kSides;
                    [tile addLineToPoint:CGPointMake(c.x + r * cos(phi) * sin(a), c.y - r * sin(phi))];
                }
                [tile closePath];
                [paint(tileInk(&pal, seed, row, col, cos(mid) * sin((a + b) / 2), -sin(mid))) set];
                [tile fill];
            }
        }
        // The cap the string ends in.
        CGFloat capWidth = r * 0.30, capHeight = r * 0.13;
        [paint(pal.cap) set];
        [[UIBezierPath bezierPathWithRoundedRect:CGRectMake(c.x - capWidth / 2, c.y - r - capHeight * 0.55, capWidth, capHeight)
                                    cornerRadius:capHeight * 0.3] fill];
        if (!lit) return;
        // Lit: the sparkle at its top right, over the ball's edge, with a clear margin round it as the badge's has.
        CGPoint s = CGPointMake(c.x + r * 0.98, hang + r * 0.2);
        CGFloat arm = h * 0.2;
        CGContextSetBlendMode(g, kCGBlendModeClear);
        [sparkle(s, arm + h * 0.045, arm * 0.28 + h * 0.05) fill];
        CGContextSetBlendMode(g, kCGBlendModeNormal);
        [SGBrandSpot() set];
        [sparkle(s, arm, arm * 0.28) fill];
    }];
    if (!made) made = [NSMutableDictionary dictionary];
    made[key] = image;
    return image;
}
