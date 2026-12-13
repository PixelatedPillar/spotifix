#import "RootHeader.h"
#import "Core/SGCore.h"
#import "Core/SGBrand.h"
#import "Core/SGBrandLight.h"
#import "Settings/SGPageStyle.h"
#import "Shared/AutoMix/AutoMix.h"
#import "Shared/MixDJ/MixDJ.h"
#import "Shared/MixDJ/MixDJBadge.h"

// The ball's image is this tall, its own string included, and hangs this far under the header's top edge: the
// header's string covers that run. The word starts kTop down, the sentence kTextGap under it.
static const CGFloat kBallHeight = 56, kBallTop = 14;
static const CGFloat kTop = 12, kBottom = 8, kTextGap = 4, kBallGap = 12;
// Where the string meets the image's top edge, as a share of the image's height from its left edge: the ball sits a
// little left of the image's middle, to leave the sparkle its room (MixDJBadge.m draws both from one geometry). The
// ball's own center is kBallAt of the height down that line.
static const CGFloat kStringAt = 0.46, kBallAt = 0.55;

// The string from the header's top edge down to the ball's image, as wide as that image. It is drawn the way
// SGMixDJBall draws its own string (the same white, the same width, the same place across), so the two meet as
// one line on whatever fraction of a point the string falls.
static UIImage *stringImage(void) {
    CGFloat string = MAX(1, kBallHeight * 0.05 * 0.7);
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat preferredFormat];
    format.opaque = NO;
    format.scale = UIScreen.mainScreen.scale;
    CGSize size = CGSizeMake(round(kBallHeight * 1.2), kBallTop);
    return [[[UIGraphicsImageRenderer alloc] initWithSize:size format:format] imageWithActions:^(UIGraphicsImageRendererContext *context) {
        [[UIColor colorWithWhite:1 alpha:0.28] set];
        UIRectFill(CGRectMake(kBallHeight * kStringAt - string / 2, 0, string, kBallTop));
    }];
}

typedef struct {
    CGRect word, sentence, ball;
    CGFloat height;
} SGRootHeaderFrames;

@implementation SGRootHeader {
    SGBrandLightView *_light;
    UIImageView *_string;
    UIImageView *_ball;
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
    _string = [[UIImageView alloc] initWithImage:stringImage()];
    _ball = [UIImageView new];
    _ball.contentMode = UIViewContentModeScaleAspectFit;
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
    for (UIView *view in @[_light, _string, _ball, _word, _sentence]) [self addSubview:view];
    // One element for VoiceOver, the word and the sentence together; the ball and its light are drawing.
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
// The vibe is not named here: it is the DJ row's value two cards down, and a sentence that grew by its name wrapped.
static NSString *statusSentence(BOOL djOn, BOOL autoMixOn) {
    if (djOn && autoMixOn) return SGL(@"settings.root.status.both_on", @"The DJ and AutoMix are on.");
    if (!djOn && !autoMixOn) return SGL(@"settings.root.status.both_off", @"The DJ and AutoMix are off.");
    NSString *dj = djOn ? SGL(@"settings.root.status.dj_on", @"The DJ is on.") : SGL(@"settings.root.status.dj_off", @"The DJ is off.");
    NSString *autoMix = autoMixOn ? SGL(@"settings.root.status.automix_on", @"AutoMix is on.") : SGL(@"settings.root.status.automix_off", @"AutoMix is off.");
    return [NSString stringWithFormat:@"%@ %@", dj, autoMix];
}

- (void)refresh {
    BOOL djOn = SGMixDJOn(), autoMixOn = SGFlag(SGKeyAutoMix, NO);
    if (!_read || djOn != _djOn || autoMixOn != _autoMixOn) {
        BOOL live = djOn || autoMixOn, wasLive = _djOn || _autoMixOn;
        BOOL relit = !_read || live != wasLive;
        _read = YES;
        _djOn = djOn;
        _autoMixOn = autoMixOn;
        // On this page the ball is Spotifix's mark, so it is lit while either of the two is on, exactly when its
        // light shows (-showLight): an unlit ball throws none.
        if (relit) _ball.image = SGMixDJBall(live, kBallHeight);
        _sentence.text = statusSentence(djOn, autoMixOn);
        self.accessibilityLabel = [NSString stringWithFormat:@"%@. %@", _word.text, _sentence.text];
        [self measureAgain];
    }
    [self showLight];
}

// The light follows the two switches. It comes on with its sweep, once, where that can be seen and its spots have
// somewhere to land: on screen and laid out. Before that it waits, and the layout or the window that follows comes
// back here (the light view would hold the sweep back itself; asking it only then keeps it dark until there is
// something to show). A header that comes back on screen as it left keeps its light as it was, with nothing moving.
- (void)showLight {
    BOOL live = _djOn || _autoMixOn;
    if (live == _light.isLive) return;
    if (!live) {
        [_light setLive:NO animated:self.window != nil];
        return;
    }
    if (!self.window || CGRectIsEmpty(_light.bounds)) return;
    [_light setLive:YES animated:YES];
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

// The cards' own inset, so the word starts where they do and the ball ends where they do.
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

// The word and the sentence in a column at the leading side, the ball at the trailing side whatever the text
// size. At the accessibility sizes the sentence takes the whole width, under the ball, so it wraps less.
- (SGRootHeaderFrames)framesAt:(CGFloat)width side:(CGFloat)side {
    _word.font = SGBrandDisplayFont(34, UIFontTextStyleLargeTitle);
    _sentence.font = SGStatusFont();   // the page's own face, at 15pt where its titles are 13
    CGSize ball = _ball.image ? _ball.image.size : CGSizeMake(round(kBallHeight * 1.2), kBallHeight);
    BOOL rtl = self.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    CGFloat full = MAX(1, width - 2 * side), column = MAX(80, full - ball.width - kBallGap);
    SGRootHeaderFrames frames;
    frames.ball = CGRectMake(rtl ? side : width - side - ball.width, kBallTop, ball.width, ball.height);
    frames.word = CGRectMake(rtl ? width - side - column : side, kTop, column, ceil(_word.font.lineHeight));
    BOOL large = SGAccessibilityTextSize();
    CGFloat sentenceWidth = large ? full : column;
    CGFloat y = CGRectGetMaxY(frames.word) + kTextGap;
    if (large) y = MAX(y, CGRectGetMaxY(frames.ball) + 8);
    CGFloat sentenceHeight = ceil([_sentence sizeThatFits:CGSizeMake(sentenceWidth, CGFLOAT_MAX)].height);
    frames.sentence = CGRectMake(large ? side : CGRectGetMinX(frames.word), y, sentenceWidth, sentenceHeight);
    CGFloat room = MAX(sentenceHeight, [self tallestSentenceAt:sentenceWidth]);
    frames.height = MAX(y + room, CGRectGetMaxY(frames.ball)) + kBottom;
    return frames;
}

// Where a label's words are drawn, in the header's coordinates: as wide and as tall as the text, at the leading
// edge of its frame (both labels are aligned naturally), in the middle of its height as a label draws it.
- (CGRect)wordsOf:(UILabel *)label lines:(NSInteger)lines {
    CGRect frame = label.frame;
    CGSize text = [label textRectForBounds:label.bounds limitedToNumberOfLines:lines].size;
    text = CGSizeMake(MIN(text.width, frame.size.width), MIN(text.height, frame.size.height));
    BOOL rtl = self.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    return CGRectMake(rtl ? CGRectGetMaxX(frame) - text.width : CGRectGetMinX(frame),
                      CGRectGetMinY(frame) + (frame.size.height - text.height) / 2, text.width, text.height);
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
    _ball.frame = frames.ball;
    // The string from the header's top edge down to the image, where the image's own string takes over.
    _string.frame = CGRectMake(CGRectGetMinX(frames.ball), 0, _string.image.size.width, kBallTop);
    _light.frame = self.bounds;
    // The light fans out from the ball itself, which hangs under its string in the image.
    CGPoint source = CGPointMake(CGRectGetMinX(frames.ball) + kBallHeight * kStringAt, CGRectGetMinY(frames.ball) + kBallHeight * kBallAt);
    if (!CGPointEqualToPoint(_light.source, source)) _light.source = source;
    // No spot lands on the words, at any text size: the light is told where they are drawn, which is less than
    // their frames (the sentence's is its whole column).
    _light.quiet = @[[NSValue valueWithCGRect:[self wordsOf:_word lines:1]], [NSValue valueWithCGRect:[self wordsOf:_sentence lines:0]]];
    [self showLight];
}

- (void)traitCollectionDidChange:(UITraitCollection *)previous {
    [super traitCollectionDidChange:previous];
    if (![previous.preferredContentSizeCategory isEqualToString:self.traitCollection.preferredContentSizeCategory]) [self measureAgain];
}

@end
