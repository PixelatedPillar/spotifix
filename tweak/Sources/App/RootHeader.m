#import "RootHeader.h"
#import "Core/SGCore.h"
#import "Core/SGBrand.h"
#import "Core/SGBrandLight.h"
#import "Settings/SGPageStyle.h"
#import "Shared/AutoMix/AutoMix.h"
#import "Shared/MixDJ/MixDJ.h"

static const CGFloat kLogoSide = 80, kTop = 10, kBottom = 8, kGap = 10;
static const CGFloat kMeterWidth = 19, kMeterGap = 7;

typedef struct {
    CGRect word, sentence, logo, meter;
    CGFloat height;
} SGRootHeaderFrames;

@implementation SGRootHeader {
    SGBrandLightView *_light;
    UIImageView *_logo;
    UILabel *_word, *_sentence;
    UILabel *_measure;          // never shown: measures the sentences the header is not showing
    BOOL _read;                 // the switches have been read once
    BOOL _djOn, _autoMixOn;
    // The height last measured, and what it was measured for: the page asks at every layout, a scroll's included.
    CGFloat _fitHeight, _fitWidth, _fitSide;
    UIFont *_fitFont;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    _light = [SGBrandLightView new];
    _logo = [[UIImageView alloc] initWithImage:SGBrandSleeve() ?: SGBrandLogo(kLogoSide)];
    _logo.contentMode = UIViewContentModeScaleAspectFit;
    _word = [UILabel new];
    _word.text = @"Spotifix";
    _word.textColor = UIColor.whiteColor;
    // One line at any size: on a narrow phone at the largest sizes the word is set smaller, never cut short.
    _word.adjustsFontSizeToFitWidth = YES;
    _word.minimumScaleFactor = 0.5;
    _word.baselineAdjustment = UIBaselineAdjustmentAlignBaselines;
    _sentence = [UILabel new];
    _sentence.textColor = SGQuietText();
    _sentence.numberOfLines = 0;
    _measure = [UILabel new];
    _measure.numberOfLines = 0;
    for (UIView *view in @[_light, _logo, _word, _sentence]) [self addSubview:view];
    // One element for VoiceOver, the word and the sentence together; the meter and mark are decorative.
    self.isAccessibilityElement = YES;
    self.accessibilityTraits = UIAccessibilityTraitStaticText | UIAccessibilityTraitHeader;
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(djChanged) name:SGMixDJChangedNotification object:nil];
    [self refresh];
    return self;
}

- (void)dealloc {
    [NSNotificationCenter.defaultCenter removeObserver:self];
}

// The DJ posts on the main queue; anything that ever posts from elsewhere is brought to it.
- (void)djChanged {
    if (NSThread.isMainThread) {
        [self refresh];
        return;
    }
    __weak typeof(self) weakSelf = self;
    dispatch_async(dispatch_get_main_queue(), ^{ [weakSelf refresh]; });
}

#pragma mark - what it says

// Whole sentences, never phrases joined by a dot, and short enough for one line: "The DJ is on. AutoMix is off."
// The vibe is not named here: it is the DJ row's value below, and a sentence that grew by its name wrapped.
static NSString *statusSentence(BOOL djOn, BOOL autoMixOn) {
    if (djOn && autoMixOn) return SGL(@"settings.root.status.both_on", @"The DJ and AutoMix are on.");
    if (!djOn && !autoMixOn) return SGL(@"settings.root.status.both_off", @"The DJ and AutoMix are off.");
    NSString *dj = djOn ? SGL(@"settings.root.status.dj_on", @"The DJ is on.") : SGL(@"settings.root.status.dj_off", @"The DJ is off.");
    NSString *autoMix = autoMixOn ? SGL(@"settings.root.status.automix_on", @"AutoMix is on.") : SGL(@"settings.root.status.automix_off", @"AutoMix is off.");
    return [NSString stringWithFormat:@"%@ %@", dj, autoMix];
}

- (void)refresh {
    BOOL djOn = SGMixDJOn(), autoMixOn = SGFlag(SGKeyAutoMix, NO);
    if (_read && djOn == _djOn && autoMixOn == _autoMixOn) return;
    BOOL live = djOn || autoMixOn;
    [_light setLive:live animated:_read && self.window != nil];
    _read = YES;
    _djOn = djOn;
    _autoMixOn = autoMixOn;
    _sentence.textColor = live ? SGBrandMirror() : SGQuietText();
    _sentence.text = statusSentence(djOn, autoMixOn);
    self.accessibilityLabel = [NSString stringWithFormat:@"%@. %@", _word.text, _sentence.text];
    [self setNeedsLayout];
}

- (void)didMoveToWindow {
    [super didMoveToWindow];
    if (self.window) [self refresh];
}

#pragma mark - layout

// The table the header heads, for its side margin and to have it measured again.
- (UITableView *)table {
    for (UIView *view = self.superview; view; view = view.superview) {
        if ([view isKindOfClass:UITableView.class]) return (UITableView *)view;
    }
    return nil;
}

// The cards' own inset, so the word starts where they do and the mark ends where they do.
- (CGFloat)side {
    UITableView *table = [self table];
    return table ? MAX(16, table.layoutMargins.left) : 16;
}

// The height of the tallest of the four sentences at this width, in the sentence's font. The header keeps room for
// it whichever one it shows, so its height depends on the width and the text size alone: a switch flipped while the
// page is scrolled changes the words and never moves the rows under them.
- (CGFloat)tallestSentenceAt:(CGFloat)width {
    _measure.font = _sentence.font;
    CGFloat tallest = 0;
    for (int state = 0; state < 4; state++) {
        _measure.text = statusSentence((state & 1) != 0, (state & 2) != 0);
        tallest = MAX(tallest, ceil([_measure sizeThatFits:CGSizeMake(width, CGFLOAT_MAX)].height));
    }
    return tallest;
}

// Keep the mark on the trailing edge. Move the status below the whole lockup for narrow or enlarged text.
- (SGRootHeaderFrames)framesAt:(CGFloat)width side:(CGFloat)side {
    _word.font = SGBrandDisplayFont(34, UIFontTextStyleLargeTitle);
    _sentence.font = SGStatusFont();
    CGFloat full = MAX(1, width - 2 * side);
    CGFloat logoW = MIN(kLogoSide * 1.2, floor(full * 0.28));
    CGFloat logoH = ceil(logoW / 1.2);
    CGFloat column = MAX(1, full - logoW - kGap);
    CGFloat titleH = ceil(_word.font.lineHeight);
    BOOL stacked = SGAccessibilityTextSize() || column < 205 || titleH > 49;
    CGFloat lineW = MAX(1, (stacked ? full : column) - kMeterWidth - kMeterGap);
    CGFloat lineH = [self tallestSentenceAt:lineW];
    CGFloat gap = stacked ? 6 : 4;
    CGFloat rowH = MAX(logoH, titleH + (stacked ? 0 : gap + lineH));
    CGFloat top = kTop + floor((rowH - (stacked ? titleH : titleH + gap + lineH)) / 2);
    CGFloat statusY = stacked ? kTop + rowH + gap : top + titleH + gap;
    BOOL rtl = self.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    SGRootHeaderFrames frames;
    frames.logo = CGRectMake(rtl ? side : width - side - logoW, kTop + floor((rowH - logoH) / 2), logoW, logoH);
    frames.word = CGRectMake(rtl ? width - side - column : side, top, column, titleH);
    frames.meter = CGRectMake(rtl ? width - side - kMeterWidth : side,
        statusY + floor((MIN(lineH, ceil(_sentence.font.lineHeight)) - 16) / 2), kMeterWidth, 16);
    CGFloat sentenceH = ceil([_sentence sizeThatFits:CGSizeMake(lineW, CGFLOAT_MAX)].height);
    frames.sentence = CGRectMake(rtl ? width - side - kMeterWidth - kMeterGap - lineW : side + kMeterWidth + kMeterGap,
        statusY, lineW, sentenceH);
    frames.height = kTop + rowH + (stacked ? gap + lineH : 0) + kBottom;
    return frames;
}

// What the header says or the size of its text changed: the page measures it at its next layout.
- (void)measureAgain {
    _fitHeight = 0;
    [self setNeedsLayout];
    [[self table] setNeedsLayout];
}

- (CGSize)sizeThatFits:(CGSize)size {
    UIFont *font = SGTitleFont();   // made again at another text size, and once Spotify's typeface is there
    CGFloat side = [self side];
    if (_fitHeight <= 0 || _fitWidth != size.width || _fitSide != side || _fitFont != font) {
        _fitHeight = [self framesAt:size.width side:side].height;
        _fitWidth = size.width;
        _fitSide = side;
        _fitFont = font;
        [self setNeedsLayout];
    }
    return CGSizeMake(size.width, _fitHeight);
}

- (void)layoutSubviews {
    [super layoutSubviews];
    SGRootHeaderFrames frames = [self framesAt:self.bounds.size.width side:[self side]];
    _word.frame = frames.word;
    _sentence.frame = frames.sentence;
    _logo.frame = frames.logo;
    _light.frame = frames.meter;
}

- (void)traitCollectionDidChange:(UITraitCollection *)previous {
    [super traitCollectionDidChange:previous];
    if (![previous.preferredContentSizeCategory isEqualToString:self.traitCollection.preferredContentSizeCategory]) [self measureAgain];
}

@end
