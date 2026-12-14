// Included by Tour.m to share its glass cards, type and primary button.
#import "Redesigned/Kit/SGRLayout.h"
#import "Settings/SGModPage.h"

static __weak UIViewController *sg_layoutChoice;

// Each thumbnail shows the same little set of sleeves. The layout changes
// around them, so the choice is visible before reading the descriptions.
static UIImage *layoutThumbnail(NSInteger layout) {
    BOOL focus = layout == SGRLayoutFocus, showcase = layout == SGRLayoutShowcase;
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(104, 100)];
    return [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
        CGContextRef g = context.CGContext;
        void (^tile)(CGFloat, CGFloat, CGFloat, CGFloat, CGFloat, NSInteger) =
        ^(CGFloat x, CGFloat y, CGFloat width, CGFloat height, CGFloat radius, NSInteger rgb) {
            [SGColorRGB(rgb) setFill];
            [[UIBezierPath bezierPathWithRoundedRect:CGRectMake(x, y, width, height) cornerRadius:radius] fill];
        };
        void (^sleeve)(CGFloat, CGFloat, CGFloat, NSInteger) = ^(CGFloat x, CGFloat y, CGFloat side, NSInteger i) {
            const NSInteger paper[] = {0xBBA2FF, 0xFF8059, 0xB8E6DD, 0xFCCA5B};
            const NSInteger ink[] = {0x472997, 0x6F193C, 0x136866, 0xC34724};
            NSInteger n = i % 4;
            CGFloat r = side * 0.10;
            CGContextSaveGState(g);
            [[UIBezierPath bezierPathWithRoundedRect:CGRectMake(x, y, side, side) cornerRadius:r] addClip];
            tile(x, y, side, side, 0, paper[n]);
            if (n % 2) {
                tile(x + 0.16 * side, y + 0.12 * side, side * 0.68, side * 0.68, side, ink[n]);
                tile(x, y + 0.55 * side, side, side * 0.06, 0, paper[n]);
                tile(x, y + 0.68 * side, side, side * 0.04, 0, paper[n]);
            } else {
                [SGColorRGB(ink[n]) setStroke];
                CGContextSetLineWidth(g, side * 0.074);
                for (int j = 0; j < 5; j++) {
                    CGFloat radius = side * (0.21 + j * 0.16);
                    CGContextStrokeEllipseInRect(g, CGRectMake(x + side * 0.1 - radius, y + side * 0.87 - radius, 2 * radius, 2 * radius));
                }
            }
            CGContextRestoreGState(g);
        };
        tile(0, 0, 104, 100, 0, 0x0B0B10);
        if (focus) {
            tile(6, 6, 70, 11, 6, 0x343139);
            tile(7, 7, 19, 9, 5, 0xF6F4FF);
            tile(31, 10, 15, 2, 1, 0xDAD8E0);
            tile(51, 10, 18, 2, 1, 0xDAD8E0);
            tile(80, 6, 18, 11, 6, 0x343139);
            tile(88, 8, 7, 7, 4, 0xC4B2FF);
        } else {
            tile(7, 9, 29, 5, 2, 0xF6F4FF);
            tile(78, 6, 20, 11, 6, 0x343139);
            tile(88, 8, 7, 7, 4, 0xC4B2FF);
        }
        if (showcase) {
            tile(6, 22, 84, 50, 6, 0x39285A);
            tile(94, 22, 84, 50, 6, 0x622834);
            tile(11, 43, 24, 3, 1, 0xFFFFFF);
            tile(11, 49, 16, 2, 1, 0xBAAEC8);
            tile(55, 30, 34, 34, 17, 0x101015);
            tile(66, 41, 12, 12, 6, 0xAB89FF);
            sleeve(40, 29, 36, 0);
            for (int i = 0; i < 4; i++) sleeve(6 + i * 24, 77, 20, i + 1);
        } else {
            CGFloat side = focus ? 36 : 43;
            for (int i = 0; i < 3; i++) {
                CGFloat x = 6 + i * (side + 5);
                if (focus) {
                    tile(x + 4, 21, side - 8, 8, 3, 0x41404C);
                    tile(x + 2, 23, side - 4, 8, 3, 0x716D7C);
                    sleeve(x, 25, side, i);
                    tile(x, 64, 28, 2, 1, 0xE2DEE6);
                    tile(x, 68, 19, 2, 1, 0x8A8891);
                } else {
                    tile(x, 21, side, 52, 4, i ? 0x622834 : 0x39285A);
                    sleeve(x, 21, side, i);
                    tile(x + 4, 67, 27, 2, 1, 0xF3F2F7);
                }
            }
            for (int i = 0; i < 4; i++) {
                CGFloat x = 6 + (i % 2) * 48, y = 77 + (i / 2) * 11;
                tile(x, y, 44, 9, focus ? 4 : 2, 0x2C2B33);
                sleeve(x + 1, y + 1, 7, i + 2);
                tile(x + 11, y + 4, 24 - i * 2, 1.5, 1, 0xE8E5EE);
            }
        }
    }];
}

@interface SGLayoutChoiceController : UIViewController
@end

@implementation SGLayoutChoiceController {
    NSArray<SGLookCard *> *_cards;
    UIButton *_confirm;
    UILabel *_hint;
    NSInteger _choice;
    BOOL _finished;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor colorWithWhite:0.015 alpha:0.93];
    self.view.accessibilityViewIsModal = YES;
    UIScrollView *scroll = [UIScrollView new];
    scroll.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:scroll];
    UILabel *heading = [UILabel new];
    heading.text = SGL(@"settings.onboarding.look.heading", @"Pick your look.");
    heading.font = SGBrandDisplayFont(29, UIFontTextStyleTitle1);
    heading.adjustsFontForContentSizeCategory = YES;
    heading.numberOfLines = 0;
    heading.textColor = UIColor.whiteColor;
    heading.accessibilityTraits |= UIAccessibilityTraitHeader;
    UIStackView *column = [[UIStackView alloc] initWithArrangedSubviews:@[heading]];
    column.axis = UILayoutConstraintAxisVertical;
    column.spacing = 12;
    column.translatesAutoresizingMaskIntoConstraints = NO;
    [column setCustomSpacing:24 afterView:heading];
    [scroll addSubview:column];

    NSArray *names = @[SGL(@"settings.home.layout.classic", @"Classic"), SGL(@"settings.home.layout.showcase", @"Showcase"),
                       SGL(@"settings.home.layout.focus", @"Focus")];
    NSArray *notes = @[SGL(@"settings.home.layout.classic_note", @"Square Top picks and two columns of shortcuts."),
                       SGL(@"settings.home.layout.showcase_note", @"Wide record sleeves and four shortcuts per row."),
                       SGL(@"settings.home.layout.focus_note", @"Glass controls, quick filters and shelves you can pin or hide.")];
    NSMutableArray *cards = [NSMutableArray array];
    for (NSInteger i = SGRLayoutClassic; i <= SGRLayoutFocus; i++) {
        SGLookCard *card = [[SGLookCard alloc] initWithSymbol:nil title:names[i] subtitle:notes[i]
                                                   accessory:nil preview:layoutThumbnail(i)];
        card.tag = i;
        card.isAccessibilityElement = YES;
        card.accessibilityLabel = names[i];
        card.accessibilityValue = notes[i];
        [card addTarget:self action:@selector(pick:) forControlEvents:UIControlEventTouchUpInside];
        [cards addObject:card];
        [column addArrangedSubview:card];
    }
    _cards = [cards copy];
    _hint = [UILabel new];
    _hint.font = tourFont(UIFontTextStyleFootnote, 14, UIFontWeightRegular);
    _hint.adjustsFontForContentSizeCategory = YES;
    _hint.textColor = UIColor.secondaryLabelColor;
    _hint.numberOfLines = 0;
    _hint.textAlignment = NSTextAlignmentCenter;
    [column addArrangedSubview:_hint];
    _confirm = SGOnboardingButton(SGL(@"settings.onboarding.start", @"Start listening"));
    [_confirm addTarget:self action:@selector(confirm) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:_confirm];

    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
    UILayoutGuide *frame = scroll.frameLayoutGuide, *content = scroll.contentLayoutGuide;
    NSLayoutConstraint *width = [column.widthAnchor constraintEqualToAnchor:frame.widthAnchor constant:-36];
    width.priority = UILayoutPriorityRequired - 1;
    [NSLayoutConstraint activateConstraints:@[
        [scroll.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor],
        [scroll.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor],
        [scroll.topAnchor constraintEqualToAnchor:safe.topAnchor],
        [scroll.bottomAnchor constraintEqualToAnchor:_confirm.topAnchor constant:-12],
        [content.widthAnchor constraintEqualToAnchor:frame.widthAnchor],
        [column.centerXAnchor constraintEqualToAnchor:content.centerXAnchor],
        [column.topAnchor constraintEqualToAnchor:content.topAnchor constant:32],
        [column.bottomAnchor constraintEqualToAnchor:content.bottomAnchor constant:-12],
        width, [column.widthAnchor constraintLessThanOrEqualToConstant:490],
        [_confirm.centerXAnchor constraintEqualToAnchor:safe.centerXAnchor],
        [_confirm.widthAnchor constraintEqualToAnchor:column.widthAnchor],
        [_confirm.bottomAnchor constraintEqualToAnchor:safe.bottomAnchor constant:-12],
    ]];
    [self pick:_cards[SGRLayoutClassic]];
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    SGFinishLayoutChoice();
}

- (void)pick:(SGLookCard *)card {
    _choice = card.tag;
    for (SGLookCard *option in _cards) {
        option.selected = option == card;
        option.accessibilityTraits = UIAccessibilityTraitButton | (option.selected ? UIAccessibilityTraitSelected : 0);
    }
    // The hooks chose Classic at launch. A changed layout takes effect on the next launch.
    BOOL restart = _choice != SGRLayoutClassic;
    _hint.text = restart ? SGL(@"settings.layout.reopen", @"Reopen Spotify after it closes to use this layout.")
                         : SGL(@"settings.layout.later", @"You can change this later in Spotifix → App layout.");
    NSString *title = restart ? SGL(@"settings.onboarding.restart", @"Restart Spotify") : SGL(@"settings.onboarding.start", @"Start listening");
    UIButtonConfiguration *config = _confirm.configuration;
    config.attributedTitle = [[NSAttributedString alloc] initWithString:title attributes:@{
        NSFontAttributeName: SGCategoryCappedFont(UIFontTextStyleBody, UIFontWeightSemibold, kBarLargestTextSize)
    }];
    _confirm.configuration = config;
    _confirm.accessibilityHint = _hint.text;
}

- (void)confirm {
    if (_finished) return;
    _finished = YES;
    SGSetInt(SGRKeyHomeLayout, _choice);
    SGFinishLayoutChoice();
    if (_choice != SGRLayoutClassic) {
        SGRestartSpotify();
        return;
    }
    [self dismissViewControllerAnimated:YES completion:^{ SGShowSigningFixIfPending(); }];
}

@end

BOOL SGShowLayoutChoice(UIViewController *home) {
    if (!home.viewIfLoaded.window || home.presentedViewController || SGOnboardingShowing()) return NO;
    SGLayoutChoiceController *picker = [SGLayoutChoiceController new];
    picker.modalPresentationStyle = UIModalPresentationOverFullScreen;
    picker.modalTransitionStyle = UIModalTransitionStyleCrossDissolve;
    SGPresentDark(picker);
    sg_layoutChoice = picker;
    [home presentViewController:picker animated:YES completion:nil];
    return picker.presentingViewController != nil;
}
