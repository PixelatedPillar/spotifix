#import "TabBarFocus.h"
#import "Core/SGCore.h"
#import "Shared/Navigation/Links.h"
#import "Redesigned/Kit/SGRTokens.h"

const CGFloat SGRFocusTabRowHeightPt = 49;
// A tab is never wider than this, so on a wide bar the row stays together in the middle instead of spreading out.
static const CGFloat kSlotMaxPt = 128;
// The glyph's box and its top, and the name under it. Without names the glyph stands in the row's middle.
static const CGFloat kGlyphBoxPt = 26, kGlyphTopPt = 5;
static const CGFloat kNameTopPt = 32, kNameHeightPt = 13, kNameSidePt = 2, kNameSizePt = 10.5;
// An SF Symbol has no size of its own (TabBar.x symbolGlyph), so it is drawn at this one.
static const CGFloat kSymbolSizePt = 19;
static const CGFloat kPressedAlpha = 0.5;
// The ground is black, the redesign's page (SGRAmoled.x): whole from kGroundWholeStop of the bar's height down, and
// thinning toward the bar's top edge, so a row of the page goes under the bar without a line across it.
static const CGFloat kGroundTopAlpha = 0.80, kGroundMidAlpha = 0.96, kGroundMidStop = 0.30, kGroundWholeStop = 0.60;

@interface SGRFocusTab : UIControl
@property (nonatomic, copy) UIMenu *(^actions)(void);
- (void)show:(UITabBarItem *)item selected:(BOOL)selected;
@end

@implementation SGRFocusTab {
    UIImageView *_glyph;
    UILabel *_name;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    _glyph = [UIImageView new];
    _glyph.preferredSymbolConfiguration = [UIImageSymbolConfiguration configurationWithPointSize:kSymbolSizePt weight:UIImageSymbolWeightRegular];
    _name = [UILabel new];
    _name.font = [UIFont systemFontOfSize:kNameSizePt weight:UIFontWeightMedium];
    _name.textAlignment = NSTextAlignmentCenter;
    _name.adjustsFontSizeToFitWidth = YES;
    _name.minimumScaleFactor = 0.8;
    [self addSubview:_glyph];
    [self addSubview:_name];
    self.isAccessibilityElement = YES;
    return self;
}

// White and filled for the tab it is on, dimmed and outlined for the rest: the item's two images are template
// images TabBar.x drew, so the tint is the whole of the difference.
- (void)show:(UITabBarItem *)item selected:(BOOL)selected {
    UIImage *image = selected ? item.selectedImage ?: item.image : item.image;
    UIColor *ink = selected ? SGRPrimary() : SGRSecondary();
    NSString *title = item.title ?: @"";
    if (_glyph.image != image || ![_name.text isEqualToString:title]) {
        _glyph.image = image;
        _name.text = title;
        [self setNeedsLayout];
    }
    _glyph.tintColor = ink;
    _name.textColor = ink;
    if (self.selected != selected) self.selected = selected;
    if (self.enabled != item.enabled) self.enabled = item.enabled;
    self.accessibilityLabel = item.accessibilityLabel ?: item.title;
    self.accessibilityHint = item.accessibilityHint;
    self.accessibilityTraits = UIAccessibilityTraitButton | (selected ? UIAccessibilityTraitSelected : 0)
        | (item.enabled ? 0 : UIAccessibilityTraitNotEnabled);
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGSize size = self.bounds.size;
    BOOL named = _name.text.length > 0;
    UIImage *image = _glyph.image;
    // A drawn glyph larger than the box is fitted into it; a symbol, or one that fits, is drawn as it is.
    BOOL asIs = image.isSymbolImage || (image.size.width <= kGlyphBoxPt && image.size.height <= kGlyphBoxPt);
    _glyph.contentMode = asIs ? UIViewContentModeCenter : UIViewContentModeScaleAspectFit;
    _glyph.frame = CGRectMake(round((size.width - kGlyphBoxPt) / 2), named ? kGlyphTopPt : round((size.height - kGlyphBoxPt) / 2),
                              kGlyphBoxPt, kGlyphBoxPt);
    _name.hidden = !named;
    _name.frame = CGRectMake(kNameSidePt, kNameTopPt, MAX(0, size.width - 2 * kNameSidePt), kNameHeightPt);
}

- (UIContextMenuConfiguration *)contextMenuInteraction:(UIContextMenuInteraction *)interaction
                        configurationForMenuAtLocation:(CGPoint)location {
    UIMenu *(^actions)(void) = self.actions;
    if (!actions) return nil;
    return [UIContextMenuConfiguration configurationWithIdentifier:nil previewProvider:nil
        actionProvider:^UIMenu *(NSArray<UIMenuElement *> *suggested) { return actions(); }];
}

- (void)setHighlighted:(BOOL)highlighted {
    BOOL was = self.highlighted;
    [super setHighlighted:highlighted];
    if (was == highlighted) return;
    if (UIAccessibilityIsReduceMotionEnabled()) {
        _glyph.alpha = _name.alpha = highlighted ? kPressedAlpha : 1;
        return;
    }
    [UIView animateWithDuration:highlighted ? 0.05 : 0.2 delay:0
                        options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction
                     animations:^{ self->_glyph.alpha = self->_name.alpha = highlighted ? kPressedAlpha : 1; }
                     completion:nil];
}
@end

@implementation SGRFocusTabRow {
    __weak UITabBar *_bar;
    NSMutableArray<SGRFocusTab *> *_tabs;
    BOOL _painted, _solid;
    SGRFocusTab *_discover, *_me;
    UITabBarItem *_discoverItem, *_meItem;
}

+ (Class)layerClass {
    return CAGradientLayer.class;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    _tabs = [NSMutableArray array];
    self.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    return self;
}

// Solid under Reduce Transparency. Painted again only when that changes.
- (void)paintGround {
    BOOL solid = SGRReduceTransparency();
    if (_painted && solid == _solid) return;
    _painted = YES;
    _solid = solid;
    CAGradientLayer *ground = (CAGradientLayer *)self.layer;
    ground.colors = @[(id)[UIColor colorWithWhite:0 alpha:solid ? 1 : kGroundTopAlpha].CGColor,
                      (id)[UIColor colorWithWhite:0 alpha:solid ? 1 : kGroundMidAlpha].CGColor,
                      (id)UIColor.blackColor.CGColor];
    ground.locations = @[@0, @(kGroundMidStop), @(kGroundWholeStop)];
}

// A tab's frame: the row's tabs share the bar's width, each kSlotMaxPt at most, in the items' order, mirrored right
// to left.
- (CGRect)slotAt:(NSUInteger)index of:(NSUInteger)count {
    CGFloat width = self.bounds.size.width;
    CGFloat slot = MIN(kSlotMaxPt, width / count);
    NSUInteger place = self.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft ? count - 1 - index : index;
    return CGRectMake((width - slot * count) / 2 + slot * place, 0, slot, SGRFocusTabRowHeightPt);
}

// Look up routes on opening, outside the layout pass. In particular, some accounts
// have no handler for concerts or downloads. A disabled item is never sent to Spotify.
static UIAction *routeAction(NSString *title, NSString *symbol, NSString *uri) {
    NSURL *url = [NSURL URLWithString:uri];
    UIAction *action = [UIAction actionWithTitle:title image:[UIImage systemImageNamed:symbol] identifier:nil
        handler:^(UIAction *sender) { SGOpenSpotifyURI(url); }];
    if (!SGLinkDispatcher() || SGSpotifyURIRoute(url, NULL) == SGLinkRouteNone) action.attributes = UIMenuElementAttributesDisabled;
    return action;
}

- (UIMenu *)shortcutsForAccount:(BOOL)account {
    if (!account) return [UIMenu menuWithTitle:@"" children:@[
        routeAction(SGL(@"settings.tabbar.tab.made_for_you", @"Made For You"), @"sparkles", @"spotify:made-for-you"),
        routeAction(SGL(@"settings.tabbar.tab.new_releases", @"New Releases"), @"music.note", @"spotify:new-releases"),
        routeAction(SGL(@"settings.tabbar.tab.browse", @"Browse"), @"square.grid.2x2", @"spotify:browse"),
        routeAction(SGL(@"settings.tabbar.tab.concerts", @"Concerts"), @"ticket", @"spotify:concerts")
    ]];
    __weak typeof(self) weakSelf = self;
    UITabBarItem *create = _bar.items.lastObject;
    UIAction *add = [UIAction actionWithTitle:create.accessibilityLabel ?: SGL(@"settings.tabbar.tab.create", @"Create")
        image:[UIImage systemImageNamed:@"plus"] identifier:nil handler:^(UIAction *sender) {
            SGRFocusTabRow *row = weakSelf;
            if (!row.shortcuts) return;
            UITabBar *bar = row->_bar;
            if (bar.items.lastObject != create || !create.enabled) return;
            // Create presents a modal. Keep the current page selected underneath.
            [bar.delegate tabBar:bar didSelectItem:create];
        }];
    if (!create.enabled) add.attributes = UIMenuElementAttributesDisabled;
    return [UIMenu menuWithTitle:@"" children:@[
        add,
        routeAction(SGL(@"settings.tabbar.tab.liked_songs", @"Liked Songs"), @"heart", @"spotify:collection:tracks"),
        routeAction(SGL(@"settings.tabbar.tab.playlists", @"Playlists"), @"music.note.list", @"spotify:playlists"),
        routeAction(SGL(@"settings.tabbar.tab.your_episodes", @"Your Episodes"), @"bookmark", @"spotify:collection:your-episodes"),
        routeAction(SGL(@"settings.tabbar.tab.downloads", @"Downloads"), @"arrow.down.circle", @"spotify:collection:downloads")
    ]];
}

- (SGRFocusTab *)shortcutForAccount:(BOOL)account {
    SGRFocusTab *tab = [SGRFocusTab new];
    __weak typeof(self) weakSelf = self;
    tab.actions = ^UIMenu *{ return [weakSelf shortcutsForAccount:account]; };
    tab.contextMenuInteractionEnabled = YES;
    tab.showsMenuAsPrimaryAction = YES;
    [self addSubview:tab];
    return tab;
}

- (void)layoutForBar:(UITabBar *)bar {
    _bar = bar;
    for (UIView *sub in bar.subviews) if (sub != self && !sub.hidden) sub.hidden = YES;
    if (!CGRectEqualToRect(self.frame, bar.bounds)) self.frame = bar.bounds;
    [self paintGround];
    NSArray<UITabBarItem *> *items = bar.items;
    NSUInteger count = items.count;
    while (_tabs.count > count) {
        [_tabs.lastObject removeFromSuperview];
        [_tabs removeLastObject];
    }
    while (_tabs.count < count) {
        SGRFocusTab *tab = [SGRFocusTab new];
        [tab addTarget:self action:@selector(picked:) forControlEvents:UIControlEventTouchUpInside];
        [self addSubview:tab];
        [_tabs addObject:tab];
    }
    BOOL shortcuts = self.shortcuts && count == 4 && self.bounds.size.width >= 5 * 44;
    if (shortcuts) {
        if (!_discover) _discover = [self shortcutForAccount:NO];
        if (!_me) _me = [self shortcutForAccount:YES];
        BOOL labels = items.firstObject.title.length > 0;
        if (!_discoverItem) {
            _discoverItem = [[UITabBarItem alloc] initWithTitle:nil image:[UIImage systemImageNamed:@"sparkle"] tag:0];
            _meItem = [[UITabBarItem alloc] initWithTitle:nil image:[UIImage systemImageNamed:@"person"] tag:0];
            _discoverItem.accessibilityLabel = SGL(@"focus.tab.discover", @"Discover");
            _meItem.accessibilityLabel = SGL(@"focus.tab.me", @"Me");
        }
        if (labels != (_discoverItem.title.length > 0)) {
            _discoverItem.title = labels ? _discoverItem.accessibilityLabel : nil;
            _meItem.title = labels ? _meItem.accessibilityLabel : nil;
        }
        _discover.frame = [self slotAt:1 of:5];
        _me.frame = [self slotAt:4 of:5];
        [_discover show:_discoverItem selected:NO];
        [_me show:_meItem selected:NO];
    }
    _discover.hidden = _me.hidden = !shortcuts;
    for (NSUInteger i = 0; i < count; i++) {
        _tabs[i].hidden = shortcuts && i == 3;
        if (_tabs[i].hidden) continue;
        CGRect frame = [self slotAt:shortcuts && i > 0 ? i + 1 : i of:shortcuts ? 5 : count];
        if (!CGRectEqualToRect(_tabs[i].frame, frame)) _tabs[i].frame = frame;
        [_tabs[i] show:items[i] selected:items[i] == bar.selectedItem];
    }
    if (shortcuts && self.accessibilityElements.count != 5)
        self.accessibilityElements = @[_tabs[0], _discover, _tabs[1], _tabs[2], _me];
    else if (!shortcuts && self.accessibilityElements) self.accessibilityElements = nil;
}

- (UITabBarItem *)itemAt:(CGPoint)point {
    NSArray<UITabBarItem *> *items = _bar.items;
    for (NSUInteger i = 0; i < items.count && i < _tabs.count; i++) {
        if (!_tabs[i].hidden && CGRectContainsPoint(_tabs[i].frame, point)) return items[i];
    }
    return nil;
}

// The bar is told as UIKit tells it of a tap on one of its own buttons, and its delegate (TabBar.x) passes the tap on
// to Spotify's tab. The row is lit at once; a tap Spotify did not take is put back by TabBar.x's next pass.
- (void)picked:(SGRFocusTab *)tab {
    UITabBar *bar = _bar;
    NSUInteger index = [_tabs indexOfObjectIdenticalTo:tab];
    if (!bar || index >= bar.items.count || !bar.items[index].enabled) return;
    UITabBarItem *item = bar.items[index];
    bar.selectedItem = item;
    [bar.delegate tabBar:bar didSelectItem:item];
    [self layoutForBar:bar];
}
@end
