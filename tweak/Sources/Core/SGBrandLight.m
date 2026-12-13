#import "SGBrandLight.h"
#import "SGBrand.h"

// Where the spots may fall, in points: no nearer the ball's center than kClear (the ball is there), no farther than
// kReach, no nearer the view's edge than kEdge (half a spot's diagonal, so none is cut off). Only spots fainter than
// kFaint may leave the ball's side of the view: with the ball at the trailing side, that keeps the leading
// kCleanSide of the width, where the words are, to the faint ones. No ray climbs steeper than kUp (its sine, y
// down): the string and the sparkle are up there.
static const CGFloat kClear = 28, kReach = 150, kEdge = 5, kCleanSide = 0.55, kFaint = 0.30, kUp = -0.30;
// The directions weighed for room, round the ball.
enum { kRays = 96 };
// A spot keeps this far from the words it is told of (-quiet), edge to edge. With fewer than kFewest spots left the
// view shows none: one or two beside the ball read as specks, not as light.
static const CGFloat kQuietGap = 4;
enum { kFewest = 4 };
// The sweep: each spot starts kStart from the ball's center and takes kTravel to reach its place, the farthest
// setting out kStagger after the nearest, 0.6 s in all. Off, they fade in kFade; with Reduce Motion both ways are
// a fade of kPlain.
static const CGFloat kStart = 20;
static const CFTimeInterval kTravel = 0.35, kStagger = 0.25, kFade = 0.25, kPlain = 0.2;

// One spot: where round the ball it goes (0 to 1 of the room there is, so it keeps its turn in the fan whatever the
// view's shape), how far out along its ray (0 to 1), its sides, its tilt in degrees, its color (0 mirror, 1 lilac,
// 2 spot) and its opacity. Small and bright near the ball, larger and fainter far from it, as thrown light is. A
// fixed table, so every spot is the same one in every layout.
typedef struct {
    CGFloat where, far, width, height, tilt;
    int color;
    CGFloat opacity;
} SGLightSpot;
static const SGLightSpot kSpots[] = {
    {0.03, 0.06, 3.5, 3.5, 12, 0, 0.70},
    {0.11, 0.30, 4.5, 4.0, -10, 1, 0.52},
    {0.19, 0.12, 4.0, 4.0, 7, 2, 0.66},
    {0.27, 0.58, 6.0, 5.5, -6, 0, 0.36},
    {0.35, 0.04, 3.5, 4.0, -14, 0, 0.64},
    {0.43, 0.80, 7.0, 6.5, 10, 1, 0.27},
    {0.51, 0.18, 4.0, 4.0, 15, 1, 0.60},
    {0.59, 0.42, 5.0, 5.5, -8, 0, 0.44},
    {0.67, 0.09, 4.0, 3.5, 5, 0, 0.68},
    {0.75, 0.66, 6.5, 6.0, -12, 0, 0.26},
    {0.83, 0.24, 4.5, 4.5, 9, 2, 0.56},
    {0.91, 0.50, 5.5, 5.0, -4, 1, 0.40},
};
enum { kSpotCount = sizeof(kSpots) / sizeof(kSpots[0]) };

typedef struct { CGFloat from, to; } SGLightRoom;

// The stretch of the ray from `source` at `angle` that lies in `rect` and between kClear and kReach; empty (from
// and to both 0) where there is none.
static SGLightRoom rayRoom(CGPoint source, CGFloat angle, CGRect rect) {
    CGFloat dx = cos(angle), dy = sin(angle);
    if (dy < kUp) return (SGLightRoom){0, 0};
    CGFloat from = kClear, to = kReach;
    CGFloat origins[2] = {source.x, source.y}, steps[2] = {dx, dy};
    CGFloat lows[2] = {CGRectGetMinX(rect), CGRectGetMinY(rect)}, highs[2] = {CGRectGetMaxX(rect), CGRectGetMaxY(rect)};
    for (int axis = 0; axis < 2; axis++) {
        if (fabs(steps[axis]) < 1e-6) {
            if (origins[axis] < lows[axis] || origins[axis] > highs[axis]) return (SGLightRoom){0, 0};
            continue;
        }
        CGFloat t0 = (lows[axis] - origins[axis]) / steps[axis], t1 = (highs[axis] - origins[axis]) / steps[axis];
        from = MAX(from, MIN(t0, t1));
        to = MIN(to, MAX(t0, t1));
    }
    return to > from ? (SGLightRoom){from, to} : (SGLightRoom){0, 0};
}

// Where each spot goes from `source`, in a view of `size` laid out left to right: `out[i]` is its place from the
// source, `placed[i]` whether it has one (a view too small has no room for some).
static void fan(CGSize size, CGPoint source, CGPoint out[kSpotCount], BOOL placed[kSpotCount]) {
    // The faint spots may fall anywhere in the view; the others only on the ball's side of it: the part of the width
    // left over from the clean side, round the ball, and held inside the view. With the ball near the trailing edge
    // that is the trailing part, and it slides with the ball, so nothing jumps as the ball is moved.
    CGFloat side = size.width * (1 - kCleanSide), start = MAX(0, MIN(size.width - side, source.x - side / 2));
    CGFloat from = MAX(kEdge, start), to = MIN(size.width - kEdge, start + side);
    CGRect rects[2] = {CGRectMake(kEdge, kEdge, size.width - 2 * kEdge, size.height - 2 * kEdge),
                       CGRectMake(from, kEdge, to - from, size.height - 2 * kEdge)};
    // The room along each direction, for each of the two: more spots go where there is more of it.
    SGLightRoom rooms[2][kRays];
    CGFloat totals[2] = {0, 0};
    for (int kind = 0; kind < 2; kind++) {
        BOOL fits = rects[kind].size.width > 0 && rects[kind].size.height > 0;
        for (int k = 0; k < kRays; k++) {
            rooms[kind][k] = fits ? rayRoom(source, 2 * M_PI * (k + 0.5) / kRays, rects[kind]) : (SGLightRoom){0, 0};
            totals[kind] += rooms[kind][k].to - rooms[kind][k].from;
        }
    }
    for (int i = 0; i < kSpotCount; i++) {
        SGLightSpot spot = kSpots[i];
        int kind = spot.opacity < kFaint ? 0 : 1;
        // Its turn round the ball, counted in room and not in degrees.
        CGFloat want = spot.where * totals[kind], run = 0, angle = 0;
        SGLightRoom room = {0, 0};
        for (int k = 0; k < kRays && totals[kind] > 0; k++) {
            CGFloat length = rooms[kind][k].to - rooms[kind][k].from;
            if (length > 0 && run + length >= want) {
                angle = 2 * M_PI * (k + (want - run) / length) / kRays;
                room = rayRoom(source, angle, rects[kind]);
                if (room.to <= room.from) {
                    angle = 2 * M_PI * (k + 0.5) / kRays;
                    room = rooms[kind][k];
                }
                break;
            }
            run += length;
        }
        placed[i] = room.to > room.from;
        if (!placed[i]) continue;
        CGFloat t = room.from + spot.far * (room.to - room.from);
        out[i] = CGPointMake(t * cos(angle), t * sin(angle));
    }
}

@implementation SGBrandLightView {
    NSArray<CALayer *> *_spots;
    // Each spot's place from the ball's center, and whether it has one: a view too small has no room for some.
    CGPoint _out[kSpotCount];
    BOOL _placed[kSpotCount];
    // A sweep asked for before the view was on screen and laid out: it runs when it is.
    BOOL _sweepPending;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.backgroundColor = UIColor.clearColor;
    self.opaque = NO;
    self.userInteractionEnabled = NO;
    self.isAccessibilityElement = NO;
    self.accessibilityElementsHidden = YES;
    self.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    NSArray<UIColor *> *colors = @[SGBrandMirror(), SGBrandLilac(), SGBrandSpot()];
    // Nothing of a spot moves or fades on its own: only the animations below do that.
    NSDictionary<NSString *, id<CAAction>> *still = @{@"position": NSNull.null, @"opacity": NSNull.null, @"transform": NSNull.null, @"bounds": NSNull.null};
    NSMutableArray<CALayer *> *spots = [NSMutableArray array];
    for (int i = 0; i < kSpotCount; i++) {
        SGLightSpot spot = kSpots[i];
        CALayer *layer = [CALayer layer];
        layer.actions = still;
        layer.bounds = CGRectMake(0, 0, spot.width, spot.height);
        layer.cornerRadius = MIN(spot.width, spot.height) / 3;
        layer.backgroundColor = colors[spot.color].CGColor;
        layer.allowsEdgeAntialiasing = YES;
        layer.opacity = 0;
        [self.layer addSublayer:layer];
        [spots addObject:layer];
    }
    _spots = spots;
    return self;
}

- (void)setSource:(CGPoint)source {
    if (CGPointEqualToPoint(source, _source)) return;
    _source = source;
    [self place];
}

- (void)setQuiet:(NSArray<NSValue *> *)quiet {
    if (quiet == _quiet || [quiet isEqualToArray:_quiet]) return;
    _quiet = [quiet copy];
    [self place];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    [self place];
    [self sweepIfDue];
}

- (void)didMoveToWindow {
    [super didMoveToWindow];
    if (self.window) {
        [self sweepIfDue];
        return;
    }
    for (CALayer *spot in _spots) [spot removeAllAnimations];
}

// The opacity a spot rests at: its own while the light is on (and not waiting to sweep out), none otherwise.
- (float)restOf:(int)i {
    return _live && !_sweepPending && _placed[i] ? (float)kSpots[i].opacity : 0;
}

// Whether spot `i` centered at `at` would come within kQuietGap of the words: its center against each box grown by
// half the spot's diagonal and the gap, so whatever its tilt no part of it comes nearer.
- (BOOL)wordsNear:(CGPoint)at spot:(int)i {
    CGFloat reach = hypot(kSpots[i].width, kSpots[i].height) / 2 + kQuietGap;
    for (NSValue *words in _quiet) {
        CGRect box = words.CGRectValue;
        if (!CGRectIsEmpty(box) && CGRectContainsPoint(CGRectInset(box, -reach, -reach), at)) return YES;
    }
    return NO;
}

// Puts every spot in its place for the bounds and the source as they are. Each keeps its own turn round the ball and
// its own share of its ray, so a change of size moves them a little and never swaps or scatters them. One that would
// fall on the words (-quiet) has no place for as long as it would: it is left out, and the rest stay where they are,
// unless too few are left to read as light (kFewest).
- (void)place {
    CGRect bounds = self.bounds;
    // Laid out as for left-to-right and mirrored at the end, so right-to-left is the same fan, flipped: the clean
    // side is the leading one either way.
    BOOL mirrored = self.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    CGPoint source = CGPointMake(_source.x - bounds.origin.x, _source.y - bounds.origin.y);
    if (mirrored) source.x = bounds.size.width - source.x;
    fan(bounds.size, source, _out, _placed);
    int left = 0;
    for (int i = 0; i < kSpotCount; i++) {
        if (!_placed[i]) continue;
        if (mirrored) _out[i].x = -_out[i].x;
        CGPoint at = CGPointMake(_source.x + _out[i].x, _source.y + _out[i].y);
        if ([self wordsNear:at spot:i]) {
            _placed[i] = NO;
            continue;
        }
        left++;
        _spots[i].position = at;
        _spots[i].transform = CATransform3DMakeRotation((mirrored ? -kSpots[i].tilt : kSpots[i].tilt) * M_PI / 180, 0, 0, 1);
    }
    for (int i = 0; i < kSpotCount; i++) {
        if (left < kFewest) _placed[i] = NO;
        // One with no place goes at once, not at the end of a sweep or a fade it was in.
        if (!_placed[i]) [_spots[i] removeAllAnimations];
        _spots[i].opacity = [self restOf:i];
    }
}

- (void)setLive:(BOOL)live animated:(BOOL)animated {
    BOOL changed = live != _live;
    _live = live;
    if (!animated) {
        _sweepPending = NO;
        for (int i = 0; i < kSpotCount; i++) {
            [_spots[i] removeAllAnimations];
            _spots[i].opacity = [self restOf:i];
        }
        return;
    }
    if (!changed) return;
    if (live) {
        // Out of sight, or with no size yet, there is nowhere to sweep to: it waits for the window and the layout.
        _sweepPending = YES;
        for (int i = 0; i < kSpotCount; i++) _spots[i].opacity = 0;
        [self sweepIfDue];
        return;
    }
    _sweepPending = NO;
    CFTimeInterval duration = UIAccessibilityIsReduceMotionEnabled() ? kPlain : kFade;
    for (CALayer *spot in _spots) {
        // From however lit it is now, which is partway if it was still sweeping out.
        CALayer *shown = spot.presentationLayer;
        float from = shown ? shown.opacity : spot.opacity;
        [spot removeAllAnimations];
        spot.opacity = 0;
        if (from <= 0) continue;
        CABasicAnimation *fade = [CABasicAnimation animationWithKeyPath:@"opacity"];
        fade.fromValue = @(from);
        fade.toValue = @0;
        fade.duration = duration;
        fade.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseOut];
        [spot addAnimation:fade forKey:@"fade"];
    }
}

// The one moment of motion: the spots leave the ball along their rays, the nearest first, fading in as they go, and
// then hold still. Animations that end; no timer and no display link.
- (void)sweepIfDue {
    if (!_sweepPending || !self.window || CGRectIsEmpty(self.bounds)) return;
    // Asked for between a change of size and the layout that follows it, the places would be the old ones.
    [self place];
    _sweepPending = NO;
    BOOL plain = UIAccessibilityIsReduceMotionEnabled();
    CGFloat nearest = CGFLOAT_MAX, farthest = 0;
    for (int i = 0; i < kSpotCount; i++) {
        if (!_placed[i]) continue;
        CGFloat distance = hypot(_out[i].x, _out[i].y);
        nearest = MIN(nearest, distance);
        farthest = MAX(farthest, distance);
    }
    CAMediaTimingFunction *easeOut = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseOut];
    for (int i = 0; i < kSpotCount; i++) {
        CALayer *spot = _spots[i];
        [spot removeAllAnimations];
        spot.opacity = [self restOf:i];
        if (!_placed[i]) continue;
        CGFloat distance = hypot(_out[i].x, _out[i].y);
        CFTimeInterval begin = [spot convertTime:CACurrentMediaTime() fromLayer:nil];
        if (!plain && farthest > nearest) begin += kStagger * (distance - nearest) / (farthest - nearest);
        CABasicAnimation *fade = [CABasicAnimation animationWithKeyPath:@"opacity"];
        fade.fromValue = @0;
        fade.toValue = @(kSpots[i].opacity);
        fade.duration = plain ? kPlain : kTravel;
        fade.beginTime = begin;
        fade.fillMode = kCAFillModeBackwards;
        fade.timingFunction = easeOut;
        [spot addAnimation:fade forKey:@"fade"];
        if (plain || distance <= kStart) continue;
        // Added to wherever its place is, so a layout in the middle of the sweep moves its end and it still lands there.
        CGFloat back = 1 - kStart / distance;
        CABasicAnimation *move = [CABasicAnimation animationWithKeyPath:@"position"];
        move.additive = YES;
        move.fromValue = [NSValue valueWithCGPoint:CGPointMake(-_out[i].x * back, -_out[i].y * back)];
        move.toValue = [NSValue valueWithCGPoint:CGPointZero];
        move.duration = kTravel;
        move.beginTime = begin;
        move.fillMode = kCAFillModeBackwards;
        move.timingFunction = easeOut;
        [spot addAnimation:move forKey:@"move"];
    }
}

@end
