#import "SGBrand.h"
#import "SGLocalize.h"

static UIColor *hex(uint32_t rgb) {
    return [UIColor colorWithRed:((rgb >> 16) & 0xFF) / 255.0 green:((rgb >> 8) & 0xFF) / 255.0 blue:(rgb & 0xFF) / 255.0 alpha:1];
}

UIColor *SGBrandUltraviolet(void) { return hex(0x7C3AED); }
UIColor *SGBrandLilac(void) { return hex(0xB794FF); }
UIColor *SGBrandSpot(void) { return hex(0xFF8FCB); }
UIColor *SGBrandMirror(void) { return hex(0xE9E4F5); }
UIColor *SGBrandOnAir(void) { return hex(0xFF3B5C); }

UIColor *SGBrandAccentText(void) {
    return UIAccessibilityDarkerSystemColorsEnabled() ? UIColor.whiteColor : SGBrandLilac();
}

UIFont *SGBrandDisplayFont(CGFloat size, UIFontTextStyle style) {
    UIFont *font = [UIFont systemFontOfSize:size weight:UIFontWeightHeavy width:UIFontWidthExpanded];
    return [[UIFontMetrics metricsForTextStyle:style ?: UIFontTextStyleTitle1] scaledFontForFont:font maximumPointSize:size * 1.6];
}

UIImage *SGBrandSleeve(void) {
    static UIImage *sleeve;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSBundle *bundle = SGResourceBundle();
        if (bundle) sleeve = [UIImage imageNamed:@"SpotifixSleeve" inBundle:bundle compatibleWithTraitCollection:nil];
    });
    return sleeve;
}

// The icon gallery can change while the app is running. Always use the same mark inside Spotifix.
UIImage *SGBrandLogo(CGFloat side) {
    static NSCache<NSNumber *, UIImage *> *cache;
    if (!cache) cache = [NSCache new];
    UIImage *image = [cache objectForKey:@(side)];
    if (image) return image;
    static UIImage *master;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSString *path = [SGResourceBundle() pathForResource:@"SpotifixMark" ofType:@"png"];
        if (path) master = [UIImage imageWithContentsOfFile:path];
        if (!master) master = [UIImage imageNamed:@"Disco_Violet"];
    });
    CGRect box = CGRectMake(0, 0, side, side);
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:box.size];
    image = [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
        if (master) {
            [[UIBezierPath bezierPathWithRoundedRect:box cornerRadius:side * 0.225] addClip];
            [master drawInRect:box];
        } else {
            // Simulator harnesses and standalone installs without resources.
            [SGBrandLilac() setFill];
            [[UIBezierPath bezierPathWithOvalInRect:CGRectInset(box, side * 0.07, side * 0.07)] fill];
            [UIColor.blackColor setStroke];
            // The three arcs use the same proportions as the globe on the Home Screen.
            for (int i = 0; i < 3; i++) {
                CGFloat y = side * (0.36 + i * 0.135);
                UIBezierPath *arc = [UIBezierPath bezierPath];
                [arc moveToPoint:CGPointMake(side * (0.25 + i * 0.016), y)];
                [arc addQuadCurveToPoint:CGPointMake(side * (0.78 - i * 0.052), y + side * 0.07)
                            controlPoint:CGPointMake(side * (0.52 - i * 0.016), y - side * 0.06)];
                arc.lineCapStyle = kCGLineCapRound;
                arc.lineWidth = side * (0.08 - i * 0.014);
                [arc stroke];
            }
        }
    }];
    image = [image imageWithRenderingMode:UIImageRenderingModeAlwaysOriginal];
    [cache setObject:image forKey:@(side)];
    return image;
}
