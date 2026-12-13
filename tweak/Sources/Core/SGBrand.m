#import "SGBrand.h"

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
