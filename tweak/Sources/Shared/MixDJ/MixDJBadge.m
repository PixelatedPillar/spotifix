#import "MixDJBadge.h"
#import "Core/SGBrand.h"

// The headphones and the vinyl share a 120 x 100 master. At player size the label is a knockout and the
// groove disappears. At header size the needle hole, pressed rim and reflected light become visible.
static void arc(CGPoint center, CGFloat radius, CGFloat a, CGFloat b, CGFloat width, UIColor *color) {
    UIBezierPath *path = [UIBezierPath bezierPathWithArcCenter:center radius:radius startAngle:a endAngle:b clockwise:YES];
    path.lineWidth = width;
    path.lineCapStyle = kCGLineCapRound;
    [color setStroke];
    [path stroke];
}

static void disc(CGPoint center, CGFloat radius, UIColor *color) {
    [color setFill];
    [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(center.x - radius, center.y - radius, radius * 2, radius * 2)] fill];
}

static void headphones(CGContextRef g, BOOL color, BOOL on) {
    UIColor *metal = color && on ? SGBrandMirror() : [UIColor colorWithWhite:color ? 0.74 : 1 alpha:1];
    UIColor *cushion = color && on ? SGBrandLilac() : metal;
    CGPoint center = CGPointMake(58, 53);
    arc(center, 45, M_PI - 0.12, 2 * M_PI + 0.12, color ? 9 : 11, metal);
    if (color) {
        arc(center, 42, M_PI + 0.36, 2 * M_PI - 0.36, 4, cushion);
        arc(center, 47, M_PI + 0.5, M_PI * 1.45, 2, UIColor.whiteColor);
    }
    for (int side = -1; side <= 1; side += 2) {
        CGContextSaveGState(g);
        CGContextTranslateCTM(g, 58 + side * 44, 67);
        CGContextRotateCTM(g, side * 0.13);
        [cushion setFill];
        [[UIBezierPath bezierPathWithRoundedRect:CGRectMake(-10, -20, 20, 40) cornerRadius:9] fill];
        if (color) {
            UIColor *pad = on ? SGBrandUltraviolet() : [UIColor colorWithWhite:0.43 alpha:1];
            [pad setFill];
            [[UIBezierPath bezierPathWithRoundedRect:CGRectMake(-side * 5 - 5, -20, 10, 40) cornerRadius:5] fill];
            [metal setFill];
            [[UIBezierPath bezierPathWithRoundedRect:CGRectMake(side * 5 - 1.5, -13, 3, 17) cornerRadius:1.5] fill];
        }
        CGContextRestoreGState(g);
    }
}

static void vinyl(CGContextRef g, BOOL color, BOOL on) {
    CGPoint center = CGPointMake(58, 66);
    if (!color) {
        disc(center, 29, UIColor.whiteColor);
        CGContextSetBlendMode(g, kCGBlendModeClear);
        disc(center, 13, UIColor.whiteColor);
        CGContextSetBlendMode(g, kCGBlendModeNormal);
        disc(center, 4.5, UIColor.whiteColor);
        return;
    }
    UIColor *edge = on ? SGBrandLilac() : [UIColor colorWithWhite:0.62 alpha:1];
    UIColor *ink = [UIColor colorWithWhite:0.09 alpha:1];
    disc(center, 30, edge);
    disc(center, 27, ink);
    for (int i = 0; i < 2; i++) {
        CGFloat a = i * M_PI + 0.37;
        arc(center, 23, a, a + 0.74, 2.6, [edge colorWithAlphaComponent:0.8]);
        arc(center, 18, a + 0.19, a + 0.93, 2.3, [edge colorWithAlphaComponent:0.56]);
    }
    disc(center, 13, on ? SGBrandSpot() : edge);
    disc(center, 4, ink);
}

// Cut a narrow clear margin round the glint where it crosses the headband. It stays distinct even on a
// single-color template tinted by Spotify against the current track's cover.
static void glint(CGContextRef g, BOOL color) {
    UIBezierPath *star = [UIBezierPath bezierPath];
    [star moveToPoint:CGPointMake(101, 0)];
    [star addQuadCurveToPoint:CGPointMake(119, 19) controlPoint:CGPointMake(104, 16)];
    [star addQuadCurveToPoint:CGPointMake(101, 38) controlPoint:CGPointMake(104, 22)];
    [star addQuadCurveToPoint:CGPointMake(83, 19) controlPoint:CGPointMake(98, 22)];
    [star addQuadCurveToPoint:CGPointMake(101, 0) controlPoint:CGPointMake(98, 16)];
    [star closePath];
    star.lineJoinStyle = kCGLineJoinRound;
    star.lineWidth = color ? 6 : 9;
    CGContextSetBlendMode(g, kCGBlendModeClear);
    [star stroke];
    CGContextSetBlendMode(g, kCGBlendModeNormal);
    [(color ? SGBrandSpot() : UIColor.whiteColor) setFill];
    [star fill];
}

static UIImage *mark(BOOL on, CGFloat height, BOOL color) {
    if (!(height >= 1)) return [UIImage new];
    static NSMutableDictionary<NSString *, UIImage *> *made;
    if (!made) made = [NSMutableDictionary dictionary];
    NSString *key = [NSString stringWithFormat:@"%d-%d-%.1f", on, color, height];
    UIImage *image = made[key];
    if (image) return image;
    CGSize size = CGSizeMake(round(height * 1.2), height);
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:size];
    image = [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
        CGContextRef g = context.CGContext;
        CGContextScaleCTM(g, size.width / 120, height / 100);
        headphones(g, color, on);
        vinyl(g, color, on);
        if (on) glint(g, color);
    }];
    image = [image imageWithRenderingMode:color ? UIImageRenderingModeAlwaysOriginal : UIImageRenderingModeAlwaysTemplate];
    made[key] = image;
    return image;
}

UIImage *SGMixDJBadge(BOOL on, CGFloat height) {
    return mark(on, height, NO);
}

UIImage *SGMixDJBall(BOOL lit, CGFloat height) {
    return mark(lit, height, YES);
}
