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
        if (!master) master = [UIImage imageNamed:@"Spotifix"];
    });
    CGRect box = CGRectMake(0, 0, side, side);
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:box.size];
    image = [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
        if (master) {
            [[UIBezierPath bezierPathWithRoundedRect:box cornerRadius:side * 0.225] addClip];
            [master drawInRect:box];
        } else {
            // Simulator harnesses and standalone installs without resources.
            UIFont *font = [UIFont systemFontOfSize:side * 0.84 weight:UIFontWeightBlack width:UIFontWidthExpanded];
            NSDictionary *style = @{NSFontAttributeName:font, NSForegroundColorAttributeName:SGBrandLilac()};
            CGSize text = [@"S" sizeWithAttributes:style];
            [@"S" drawAtPoint:CGPointMake((side - text.width) / 2, (side - text.height) / 2) withAttributes:style];
        }
    }];
    image = [image imageWithRenderingMode:UIImageRenderingModeAlwaysOriginal];
    [cache setObject:image forKey:@(side)];
    return image;
}
