#import "Core/SGCore.h"
#import "Shared/AdBlock/AdBlock.h"
#import "Settings/SGPageStyle.h"
#import "AlbumQueue.h"
#import "AlbumQueueNotice.h"

@interface SGAlbumQueuePage : NSObject
+ (NSString *)albumURI:(id)controller;
@end

static char kURIKey, kRowKey, kNativeKey, kSeenKey;
static NSString *sg_pending;
static CFTimeInterval sg_markedAt;
static NSString *const kPageClass = @"_TtC28CreativeWorkPlatform_PageKit24CreativeWorkTemplateView";

static NSString *SGAlbumQueueURIForView(UIView *view) {
    // The page model is the authority; a track's own ⋯ shares the page but has another identifier.
    static Class pageClass;
    if (!pageClass) pageClass = NSClassFromString(kPageClass);
    UIView *page = view;
    while (page && ![page isKindOfClass:pageClass]) page = page.superview;
    if (!page) return nil;
    NSString *uri;
    for (UIResponder *r = page.nextResponder; r; r = r.nextResponder) {
        if ([r isKindOfClass:UIViewController.class]) {
            uri = [SGAlbumQueuePage albumURI:r];
            if (uri) break;
        }
    }
    if (!SGAlbumQueueIsAlbumURI(uri)) return nil;
    NSString *identifier = [SGAlbumQueueButtonPrefix stringByAppendingString:[uri substringFromIndex:@"spotify:album:".length]];
    if (![view.accessibilityIdentifier isEqualToString:identifier]) return nil;
    for (UIView *v = view; v != page; v = v.superview) {
        if ([v.accessibilityIdentifier isEqualToString:@"CreativeWorkPlatform.Header"]) return uri;
    }
    // A pinned button lives outside the header. Find the original inside the header only.
    __block BOOL matches = NO;
    SGForEachView(page, ^(UIView *header) {
        if (![header.accessibilityIdentifier isEqualToString:@"CreativeWorkPlatform.Header"]) return;
        SGForEachView(header, ^(UIView *v) { if ([v.accessibilityIdentifier isEqualToString:identifier]) matches = YES; });
    });
    return matches ? uri : nil;
}

void SGAlbumQueueMarkSource(UIView *view) {
    sg_pending = SGAlbumQueueURIForView(view);
    sg_markedAt = CACurrentMediaTime();
}

// Spotify's item number "11" first, so another language still matches, then the English title, as
// Redesigned/ContextMenu's quickItems() does for a sheet without the number.
static BOOL isNativeQueueView(UIView *view) {
    if ([view.accessibilityIdentifier isEqualToString:@"11"]) return YES;
    if (![view isKindOfClass:UILabel.class]) return NO;
    NSString *title = [((UILabel *)view).text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    return [title.lowercaseString isEqualToString:@"add to queue"];
}

static BOOL hasNativeQueueRow(UITableView *table) {
    for (NSInteger section = 0; section < table.numberOfSections; section++) {
        for (NSInteger index = 0; index < [table numberOfRowsInSection:section]; index++) {
            NSIndexPath *path = [NSIndexPath indexPathForRow:index inSection:section];
            UITableViewCell *cell = [table cellForRowAtIndexPath:path];
            cell = cell ?: [table.dataSource tableView:table cellForRowAtIndexPath:path];
            __block BOOL found = NO;
            SGForEachView(cell, ^(UIView *v) { if (isNativeQueueView(v)) found = YES; });
            if (found) return YES;
        }
    }
    return NO;
}

static UIWindow *activeWindow(UIWindow *window) {
    if (window && window.windowScene && !window.hidden) return window;
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
        if (scene.activationState != UISceneActivationStateForegroundActive && scene.activationState != UISceneActivationStateForegroundInactive) continue;
        if (![scene isKindOfClass:UIWindowScene.class]) continue;
        for (UIWindow *w in ((UIWindowScene *)scene).windows) {
            if (!w.hidden && w.windowLevel == UIWindowLevelNormal) return w;
        }
    }
    return window;
}

@interface NSObject (SGSymbolEffects)
+ (id)effect;
+ (id)optionsWithRepeating;
- (id)optionsWithSpeed:(double)speed;
+ (id)replaceDownUpTransition;
- (void)addSymbolEffect:(id)effect options:(id)options animated:(BOOL)animated;
- (void)removeAllSymbolEffects;
- (void)setSymbolImage:(UIImage *)image withContentTransition:(id)transition;
@end

// The notice's two voices, in the face of the mod's pages (Settings/SGPageStyle.h), grown with Dynamic Type as they
// are. A notice is read at a glance, so it keeps the sizes of a status sentence: the title is a section header's
// semibold at 15pt where a header is 13, the detail a row title's 13pt with digits of one width, so a count does not
// shift as it changes.
static UIFont *noticeTitleFont(void) {
    UIFont *header = SGSectionHeaderFont();
    return [header fontWithSize:round(header.pointSize * 15 / 13)];
}

static UIFont *noticeDetailFont(void) {
    return SGMonospacedDigitsFont(SGTitleFont());
}

// The slot the notice's symbol or image sits in, whatever the text size.
static const CGFloat kNoticeIconSide = 28;

#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wunguarded-availability-new"
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
static void applySymbolToIcon(UIImageView *icon, NSString *symbol, NSString *previousSymbol, BOOL persistent, BOOL previousPersistent) {
    UIImage *img = [UIImage systemImageNamed:symbol];
    BOOL symbolChanged = !previousSymbol || ![previousSymbol isEqualToString:symbol];
    BOOL persistentChanged = persistent != previousPersistent;
    if (@available(iOS 17.0, *)) {
        Class transitionCls = NSClassFromString(@"NSSymbolReplaceContentTransition");
        if (previousSymbol && symbolChanged &&
            [transitionCls respondsToSelector:@selector(replaceDownUpTransition)] &&
            [icon respondsToSelector:@selector(setSymbolImage:withContentTransition:)]) {
            if ([icon respondsToSelector:@selector(removeAllSymbolEffects)]) [icon removeAllSymbolEffects];
            [icon setSymbolImage:img withContentTransition:[transitionCls replaceDownUpTransition]];
        } else if (symbolChanged) {
            icon.image = img;
        }
        if ([icon respondsToSelector:@selector(removeAllSymbolEffects)]) {
            if (persistent) {
                if (symbolChanged || persistentChanged) {
                    Class pulseCls = NSClassFromString(@"NSSymbolPulseEffect");
                    Class optsCls = NSClassFromString(@"NSSymbolEffectOptions");
                    if ([pulseCls respondsToSelector:@selector(effect)] &&
                        [optsCls respondsToSelector:@selector(optionsWithRepeating)] &&
                        [icon respondsToSelector:@selector(addSymbolEffect:options:animated:)]) {
                        id opts = [optsCls optionsWithRepeating];
                        if ([opts respondsToSelector:@selector(optionsWithSpeed:)]) {
                            opts = [opts optionsWithSpeed:0.2];
                        }
                        [icon addSymbolEffect:[pulseCls effect] options:opts animated:YES];
                    }
                }
            } else if (persistentChanged || symbolChanged) {
                [icon removeAllSymbolEffects];
            }
        }
    } else if (symbolChanged) {
        icon.image = img;
    }
}
#pragma clang diagnostic pop

// The outcome as a glass capsule under the Dynamic Island, the way the system confirms an action.
// It materializes on a critically damped spring, leaves the way it came, and a tap or an upward
// swipe sends it off early. VoiceOver hears the same words.
@implementation SGAlbumQueueNotice {
    UIVisualEffectView *_glass;
    UIImageView *_icon;
    UILabel *_top;
    UILabel *_bottom;
    NSString *_symbol;
    CGFloat _restY;
    BOOL _leaving;
    BOOL _persistent;
    BOOL _detailed;   // given a detail, an empty one included: the title then starts at the leading edge
    uint64_t _generation;
}
static __weak SGAlbumQueueNotice *sg_notice;

+ (void)showIn:(UIWindow *)window title:(NSString *)title detail:(NSString *)detail symbol:(NSString *)symbol {
    [self showIn:window title:title detail:detail symbol:symbol persistent:NO];
}

+ (void)showIn:(UIWindow *)window title:(NSString *)title detail:(NSString *)detail symbol:(NSString *)symbol persistent:(BOOL)persistent {
    [self showIn:window title:title detail:detail symbol:symbol persistent:persistent stay:0];
}

// How long a notice that goes by itself stays: `stay` when one is asked, else as before.
static NSTimeInterval stayFor(NSString *detail, NSTimeInterval stay) {
    return stay > 0 ? stay : detail ? 2.5 : 4;
}

+ (void)showIn:(UIWindow *)window title:(NSString *)title detail:(NSString *)detail symbol:(NSString *)symbol persistent:(BOOL)persistent
          stay:(NSTimeInterval)stay {
    window = activeWindow(window);
    if (!window) return;

    SGAlbumQueueNotice *existing = sg_notice;
    if (existing && !existing->_leaving && existing.superview) {
        [existing updateTitle:title detail:detail symbol:symbol persistent:persistent stay:stay];
        return;
    }

    [sg_notice leave:0];
    SGAlbumQueueNotice *notice = [[self alloc] initWithFrame:CGRectZero];
    notice.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    [notice buildIn:window title:title detail:detail symbol:symbol persistent:persistent];
    sg_notice = notice;
    UIAccessibilityPostNotification(UIAccessibilityAnnouncementNotification, notice.accessibilityLabel);

    if (!persistent) {
        uint64_t gen = notice->_generation;
        __weak SGAlbumQueueNotice *weakNotice = notice;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(stayFor(detail, stay) * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            SGAlbumQueueNotice *strongNotice = weakNotice;
            if (strongNotice && strongNotice->_generation == gen) [strongNotice leave:0];
        });
    }
}

+ (void)showIn:(UIWindow *)window title:(NSString *)title detail:(NSString *)detail image:(UIImage *)image symbol:(NSString *)symbol {
    [self showIn:window title:title detail:detail image:image symbol:symbol stay:0];
}

+ (void)showIn:(UIWindow *)window title:(NSString *)title detail:(NSString *)detail image:(UIImage *)image symbol:(NSString *)symbol
          stay:(NSTimeInterval)stay {
    [self showIn:window title:title detail:detail symbol:symbol persistent:NO stay:stay];
    SGAlbumQueueNotice *notice = sg_notice;
    if (!notice || !image) return;
    // UIImageView has it from iOS 17 only, and the build stops on an unguarded call.
    if (@available(iOS 17.0, *)) [notice->_icon removeAllSymbolEffects];
    notice->_icon.image = [image imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
    // Drawn at its own size in the middle of the slot; one larger than the slot is fitted into it.
    BOOL fits = image.size.width <= kNoticeIconSide && image.size.height <= kNoticeIconSide;
    notice->_icon.contentMode = fits ? UIViewContentModeCenter : UIViewContentModeScaleAspectFit;
    // No symbol stands for it: whatever the next notice shows replaces it.
    notice->_symbol = @"";
}

- (void)updateTitle:(NSString *)title detail:(NSString *)detail symbol:(NSString *)symbol persistent:(BOOL)persistent stay:(NSTimeInterval)stay {
    _generation++;
    BOOL titleChanged = ![_top.text isEqualToString:title];
    BOOL previousPersistent = _persistent;
    _persistent = persistent;
    _top.text = title;
    _bottom.text = detail;
    _detailed = detail != nil;
    _icon.contentMode = UIViewContentModeCenter;
    applySymbolToIcon(_icon, symbol, _symbol, persistent, previousPersistent);
    _symbol = [symbol copy];
    self.accessibilityLabel = detail.length ? [NSString stringWithFormat:@"%@, %@", title, detail] : title;
    if (titleChanged || !persistent) {
        UIAccessibilityPostNotification(UIAccessibilityAnnouncementNotification, self.accessibilityLabel);
    }

    UIWindow *window = self.window ?: activeWindow(nil);
    if (window) {
        [UIView animateWithDuration:0.3 delay:0 usingSpringWithDamping:1 initialSpringVelocity:0 options:UIViewAnimationOptionAllowUserInteraction | UIViewAnimationOptionBeginFromCurrentState animations:^{
            [self layOutIn:window];
        } completion:nil];
    }

    if (!persistent) {
        uint64_t gen = _generation;
        __weak SGAlbumQueueNotice *weakNotice = self;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(stayFor(detail, stay) * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            SGAlbumQueueNotice *strongNotice = weakNotice;
            if (strongNotice && strongNotice->_generation == gen) [strongNotice leave:0];
        });
    }
}

// Sizes the capsule to its words and places everything in it, for the words it holds now: when it is built, and
// again inside the spring that takes it from one notice's words to the next's.
// Hugs its words, up to a width that keeps a line short enough to read at a glance. The symbol's slot is centered on
// the words as a block, in the capsule's middle.
- (void)layOutIn:(UIWindow *)window {
    _top.font = noticeTitleFont();
    _bottom.font = noticeDetailFont();
    // A title alone is centered. One given a detail starts at the leading edge, even when the detail is empty (a DJ
    // pick with nothing to add): an empty detail takes no room, and the title stays where a detail would join it.
    _top.textAlignment = _detailed ? NSTextAlignmentNatural : NSTextAlignmentCenter;

    const CGFloat iconSide = kNoticeIconSide, pad = 18, gap = 10;
    CGFloat maxWidth = MIN(window.bounds.size.width - 32, 380);
    CGFloat textMax = maxWidth - pad * 2 - iconSide - gap;
    CGSize topSize = [_top sizeThatFits:CGSizeMake(textMax, CGFLOAT_MAX)];
    CGSize bottomSize = _bottom.text.length ? [_bottom sizeThatFits:CGSizeMake(textMax, CGFLOAT_MAX)] : CGSizeZero;
    CGFloat textWidth = MIN(textMax, MAX(topSize.width, bottomSize.width));
    CGFloat textHeight = topSize.height + bottomSize.height;
    // Never under 50pt tall, so the tap that sends it off has more than the 44pt a touch needs.
    CGFloat height = MAX(50, textHeight + 24), width = pad * 2 + iconSide + gap + textWidth;
    _restY = window.safeAreaInsets.top + 6;
    self.frame = CGRectMake((window.bounds.size.width - width) / 2, _restY, width, height);
    _glass.frame = self.bounds;
    SGShapeGlass(_glass, 22, textHeight < 40);

    CGFloat y = (height - textHeight) / 2;
    BOOL rightToLeft = self.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    CGFloat iconX = rightToLeft ? width - pad - iconSide : pad;
    CGFloat textX = rightToLeft ? pad : pad + iconSide + gap;
    _icon.frame = CGRectMake(iconX, (height - iconSide) / 2, iconSide, iconSide);
    _top.frame = CGRectMake(textX, y, textWidth, topSize.height);
    _bottom.frame = CGRectMake(textX, y + topSize.height, textWidth, bottomSize.height);
}

- (void)buildIn:(UIWindow *)window title:(NSString *)title detail:(NSString *)detail symbol:(NSString *)symbol persistent:(BOOL)persistent {
    _persistent = persistent;
    _generation++;
    _symbol = [symbol copy];
    _icon = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:symbol]];
    // A fixed size, not a text style's: the symbol stays inside its slot at every text size.
    _icon.preferredSymbolConfiguration = [UIImageSymbolConfiguration configurationWithPointSize:17 weight:UIImageSymbolWeightRegular scale:UIImageSymbolScaleMedium];
    _icon.tintColor = UIColor.labelColor;
    _icon.contentMode = UIViewContentModeCenter;
    applySymbolToIcon(_icon, symbol, nil, persistent, NO);
    // The title is shown whole, on as many lines as it takes; the detail keeps to one line and is the one trimmed.
    _top = [UILabel new];
    _top.text = title;
    _top.textColor = UIColor.labelColor;
    _top.numberOfLines = 0;
    _bottom = [UILabel new];
    _bottom.text = detail;
    _detailed = detail != nil;
    _bottom.numberOfLines = 1;
    _bottom.lineBreakMode = NSLineBreakByTruncatingTail;
    // secondaryLabelColor reads under 3:1 on the tinted glass; the pages' quiet white (72%) reads about 5:1.
    _bottom.textColor = SGQuietText();

    self.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleRightMargin;
    _glass = [[UIVisualEffectView alloc] initWithEffect:nil];
    _glass.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self addSubview:_glass];
    for (UIView *v in @[_icon, _top, _bottom]) [_glass.contentView addSubview:v];
    [self layOutIn:window];
    CGFloat height = self.bounds.size.height;

    self.isAccessibilityElement = YES;
    self.accessibilityLabel = detail.length ? [NSString stringWithFormat:@"%@, %@", title, detail] : title;
    self.accessibilityHint = SGL(@"settings.album.queue.notice.hint", @"Double-tap to dismiss.");
    [self addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(tapped)]];
    [self addGestureRecognizer:[[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(dragged:)]];
    [window addSubview:self];

    // Reduce Motion keeps the fade and drops the travel.
    BOOL still = UIAccessibilityIsReduceMotionEnabled();
    self.alpha = 0;
    self.transform = still ? CGAffineTransformIdentity : CGAffineTransformScale(CGAffineTransformMakeTranslation(0, -height), 0.9, 0.9);
    // Glass turns light over a light cover; the tint keeps it dark enough for white words.
    UIVisualEffect *effect = SGGlassEffect();
    if ([effect respondsToSelector:@selector(setTintColor:)]) [(id)effect setTintColor:[UIColor colorWithWhite:0 alpha:0.55]];
    [UIView animateWithDuration:0.5 delay:0 usingSpringWithDamping:1 initialSpringVelocity:0 options:UIViewAnimationOptionAllowUserInteraction animations:^{
        self.alpha = 1;
        self.transform = CGAffineTransformIdentity;
        self->_glass.effect = effect;
    } completion:nil];
}

- (void)tapped {
    [self leave:0];
}

// Follows the finger up, resists going down, and leaves on a flick or a short lift.
- (void)dragged:(UIPanGestureRecognizer *)pan {
    CGFloat dy = [pan translationInView:self.superview].y;
    if (pan.state == UIGestureRecognizerStateChanged) {
        self.transform = CGAffineTransformMakeTranslation(0, dy < 0 ? dy : dy / (1 + dy / 30));
    } else if (pan.state == UIGestureRecognizerStateEnded || pan.state == UIGestureRecognizerStateCancelled) {
        CGFloat velocity = [pan velocityInView:self.superview].y;
        if (dy < -16 || velocity < -300) {
            [self leave:velocity];
        } else {
            [UIView animateWithDuration:0.4 delay:0 usingSpringWithDamping:1 initialSpringVelocity:0 options:UIViewAnimationOptionAllowUserInteraction animations:^{
                self.transform = CGAffineTransformIdentity;
            } completion:nil];
        }
    }
}

- (void)leave:(CGFloat)velocity {
    if (_leaving) return;
    _leaving = YES;
    _generation++;
    BOOL still = UIAccessibilityIsReduceMotionEnabled();
    CGFloat distance = self.frame.origin.y + self.bounds.size.height;
    CGFloat spring = distance > 0 && velocity < 0 ? -velocity / distance : 0;
    [UIView animateWithDuration:0.35 delay:0 usingSpringWithDamping:1 initialSpringVelocity:spring options:UIViewAnimationOptionBeginFromCurrentState animations:^{
        self.alpha = 0;
        if (!still) self.transform = CGAffineTransformScale(CGAffineTransformMakeTranslation(0, -distance), 0.9, 0.9);
        self->_glass.effect = nil;
    } completion:^(BOOL finished) {
        [self removeFromSuperview];
    }];
}
@end

@interface SGAlbumQueueRow : UIControl
@property (nonatomic, copy) NSString *uri;
@property (nonatomic, weak) UIViewController *menu;
@end
@implementation SGAlbumQueueRow {
    UILabel *_title;
    UIImageView *_icon;
}
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    _title = [UILabel new];
    _title.text = SGL(@"settings.album.queue.add", @"Add to Queue");
    _title.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
    _title.adjustsFontForContentSizeCategory = YES;
    _title.textColor = UIColor.whiteColor;
    _icon = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"text.line.last.and.arrowtriangle.forward"]];
    _icon.tintColor = [UIColor colorWithWhite:1 alpha:0.65];
    _icon.contentMode = UIViewContentModeScaleAspectFit;
    for (UIView *v in @[_title, _icon]) { v.userInteractionEnabled = NO; [self addSubview:v]; }
    self.isAccessibilityElement = YES;
    self.accessibilityLabel = SGL(@"settings.album.queue.add", @"Add to Queue");
    self.accessibilityIdentifier = @"spotifyglass.albumQueue";
    self.accessibilityTraits = UIAccessibilityTraitButton;
    [self addTarget:self action:@selector(addAlbum) forControlEvents:UIControlEventTouchUpInside];
    return self;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat h = self.bounds.size.height, w = self.bounds.size.width;
    _icon.frame = CGRectMake(16, (h - 24) / 2, 24, 24);
    _title.frame = CGRectMake(56, 0, MAX(0, w - 72), h);
}
- (void)setHighlighted:(BOOL)highlighted {
    [super setHighlighted:highlighted];
    self.backgroundColor = [UIColor colorWithWhite:1 alpha:highlighted ? 0.08 : 0];
}
- (void)addAlbum {
    self.enabled = NO;
    UIViewController *menu = self.menu;
    // The app's own window: the redesign presents the menu from a window of the mod's that drops under the app's
    // once the menu is gone, which would hide the notice.
    UIWindow *window;
    for (UIWindow *w in menu.viewIfLoaded.window.windowScene.windows) {
        if (!w.hidden && w.windowLevel == UIWindowLevelNormal) { window = w; break; }
    }
    NSString *uri = self.uri;
    [menu dismissViewControllerAnimated:YES completion:nil];
    SGAlbumQueueAdd(uri, ^(NSUInteger count, NSString *error) {
        if (error) {
            [SGAlbumQueueNotice showIn:window title:error detail:nil symbol:@"exclamationmark.circle"];
        } else {
            NSString *songs = count == 1 ? SGL(@"settings.album.queue.one_song", @"1 song") : [NSString stringWithFormat:SGL(@"settings.album.queue.songs_format", @"%lu songs"), (unsigned long)count];
            [SGAlbumQueueNotice showIn:window title:SGL(@"settings.album.queue.added", @"Added to Queue") detail:songs symbol:@"text.line.last.and.arrowtriangle.forward"];
        }
    });
}
@end

void SGAlbumQueueInstall(UIViewController *menu) {
    NSString *uri = objc_getAssociatedObject(menu, &kURIKey);
    if (!uri) return;
    UITableView *table = SGTableIn(menu.viewIfLoaded, 6);
    if (table.bounds.size.width <= 0) return;
    NSInteger rows = 0;
    for (NSInteger section = 0; section < table.numberOfSections; section++) rows += [table numberOfRowsInSection:section];
    // Wait for Spotify's rows, so its own queue row wins whenever it is present. Decided once per menu,
    // because the scan asks the data source for cells it never shows.
    if (!rows) return;
    NSNumber *native = objc_getAssociatedObject(menu, &kNativeKey);
    if (!native) {
        native = @(hasNativeQueueRow(table));
        objc_setAssociatedObject(menu, &kNativeKey, native, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (native.boolValue) return;
    SGAlbumQueueRow *row = objc_getAssociatedObject(menu, &kRowKey);
    if (table.tableFooterView && table.tableFooterView != row && table.tableFooterView.bounds.size.height > 0) return;
    if (!row) {
        row = [[SGAlbumQueueRow alloc] initWithFrame:CGRectZero];
        row.menu = menu;
        objc_setAssociatedObject(menu, &kRowKey, row, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        SGLog(@"album queue: row offered for %@", uri);
    }
    row.uri = uri;
    CGFloat height = MAX(56, [UIFont preferredFontForTextStyle:UIFontTextStyleBody].lineHeight + 24);
    CGSize size = CGSizeMake(table.bounds.size.width, height);
    // The table moves its footer to the end of the content, so only the size says whether it changed.
    if (table.tableFooterView != row || !CGSizeEqualToSize(row.bounds.size, size)) {
        // Outside the sheet's rise, or the row slides down over Spotify's rows from the table's top.
        [UIView performWithoutAnimation:^{
            row.frame = (CGRect){CGPointZero, size};
            table.tableFooterView = row;
            [table invalidateIntrinsicContentSize];
            [table layoutIfNeeded];
        }];
    }
}

%hook _TtC24ContextMenu_InternalImpl25ContextMenuViewController
- (void)viewWillAppear:(BOOL)animated {
    // Only the first appearance takes the marker; coming back from a page pushed in the sheet keeps the row.
    if (!objc_getAssociatedObject(self, &kSeenKey)) {
        objc_setAssociatedObject(self, &kSeenKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        NSString *uri = CACurrentMediaTime() - sg_markedAt <= 1.5 ? sg_pending : nil;
        sg_pending = nil;
        if (uri) {
            objc_setAssociatedObject(self, &kURIKey, uri, OBJC_ASSOCIATION_COPY_NONATOMIC);
            SGAlbumQueueInstall((UIViewController *)self);
        }
    }
    %orig;
}
- (void)viewDidLayoutSubviews {
    %orig;
    SGAlbumQueueInstall((UIViewController *)self);
}
%end
%ctor {
    if (!SGHidden(SGKeyFakePremium)) return;
    %init;
    SGRequireClasses(@[@"_TtC24ContextMenu_InternalImpl25ContextMenuViewController",
                       kPageClass,
                       @"SPTPlayerQueueWrapperImpl", @"SPTPlayerTrack"]);
}
