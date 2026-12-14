// Top picks presents square covers in Classic, wide sleeves in Showcase and compact stacks in Focus.
// Leave enough of the next cover in view to suggest horizontal scrolling.
//
// A shelf is a Home_CarouselKit.TouchCancellingCollectionView in a cell of the page's list (HomeSections.x), a
// compositional layout of its own with cards under a 40pt heading (9.1.78: cards 149 by 195, a square picture
// over 46pt of text; 9.1.90's Recents: 98 by 144, the picture 94 at 2pt in, over 38pt of text). Its sizes are
// Spotify's, made by the layout's section provider each time the layout is asked for one. So every
// compositional layout's provider is wrapped, and while the large shelf's provider runs, a size kSmallest or
// more wide is made as many times wider as the card needs to reach kCardShare of the page, and taller by what
// the card grows: the card to its new width plus the net caption height, the row that holds the cards by the same amount.
// The page's cell is made taller by the same amount.
//
// The shelf drawn large is the one nearest the top of the page: the lowest index any shelf has been measured at. One
// Cards from names is taken from the feed's model (HomeFeed.swift) as soon as any section is measured, since its own
// cell is built only once it nears the screen; the heading on screen still decides when the model can't be read.
// Cells are reused across shelves, so each measuring sets or clears the mark on the layout it holds.
//
// SGRHomeStyleLargeCard keeps Spotify's button, its touches and accessibility. A copy of the art sits
// inside a narrow mat. The caption follows Spotify's text order, with room for two lines of artists
// when a mix only has one label.
#import <objc/runtime.h>
#import "Core/SGCore.h"
#import "Settings/SGModPage.h"
#import "Settings/SGPage.h"
#import "Settings/SGPageStyle.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Home.h"
#import "Redesigned/Kit/SGRFocus.h"

static const CGFloat kCardShare = 0.54, kSmallest = 80, kHeading = 40, kHeadroom = 12;
// Spotify's widest ordinary shelf card is 153pt. Keep even a compact Top Picks card distinguishable.
static const CGFloat kLargeCard = 200, kMaxCard = 284;
static const CGFloat kMat = 6, kCaption = 58, kFooterInset = 14, kFooterGap = 2;
static char kLargeKey, kNaturalKey, kWrappedKey, kGrowKey, kAskedKey, kListKey, kOffsetKey, kHeldKey, kShowAllKey, kHeadingKey, kServedKey;
static __weak UICollectionView *sg_largeShelf;
static _Thread_local BOOL sg_enlarging;
// Spotify retains separate lists for Home filters. Their shortcut grids and pinned
// shelves can have entirely different positions even with the same section count.
static NSUInteger sg_pinRevision;
@interface SGRHomeShelfPositions : NSObject
@property (nonatomic) NSUInteger revision;
@property (nonatomic) NSInteger gridSection, topIndex;
@property (nonatomic, strong) NSArray *topFeed, *overruled;
@property (nonatomic, copy) NSString *overruledFrom;
@end
@implementation SGRHomeShelfPositions
@end

static SGRHomeShelfPositions *positionsFor(UICollectionView *list) {
    static char key;
    SGRHomeShelfPositions *positions = objc_getAssociatedObject(list, &key);
    if (!positions) {
        positions = [SGRHomeShelfPositions new];
        positions.gridSection = NSNotFound;
        positions.topIndex = NSIntegerMax;
        if (list) objc_setAssociatedObject(list, &key, positions, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    // A pin chosen on one filter also changes the source for every retained filter.
    if (positions.revision != sg_pinRevision) {
        positions.revision = sg_pinRevision;
        positions.topIndex = NSIntegerMax;
        positions.topFeed = positions.overruled = nil;
        positions.overruledFrom = nil;
    }
    return positions;
}

static _Thread_local CGFloat sg_containerWidth;
// Spotify's card in the running provider: the narrowest size kSmallest or more wide, and how much taller the
// large one is than it. 0 until a card is made.
static _Thread_local CGFloat sg_cardWidth, sg_cardGrow;
// SGRKeyHomeTopPicksHeading, read at launch.
static BOOL sg_showHeading;

// The layout a wrapped provider belongs to, set once the layout is made.
@interface SGRLayoutBox : NSObject
@property (nonatomic, weak) UICollectionViewCompositionalLayout *layout;
@end
@implementation SGRLayoutBox
@end

static CGFloat targetWidth(void) {
    if (SGRFocus()) return MIN(192, MAX(128, round(sg_containerWidth * 0.36)));
    if (SGRHomeShowcase()) return MIN(440, MAX(252, round(sg_containerWidth * 0.86)));
    return MIN(kMaxCard, MAX(kLargeCard, round(sg_containerWidth * kCardShare)));
}

// The large shelf's heading goes, and the band it took with it, unless Show Top picks heading keeps both. Its
// section's header is a boundary item (kind UICollectionElementKindSectionHeader, 39pt tall over the cards on
// 9.1.90, extending the section); it is made again not extending the section, so it takes no room and lies over the
// cards' top instead, where it stays in the shelf's visible rect, and so alive with the Show all the header's menu
// offers, transparent and without touches (the shelf's layout pass). Keep a short top inset below Home. What
// the shelf gives back is read from kOffsetKey when the page measures its cell.
static void headingAside(NSCollectionLayoutSection *made, UICollectionViewLayout *layout) {
    NSMutableArray<NSCollectionLayoutBoundarySupplementaryItem *> *items = [NSMutableArray array];
    CGFloat band = made.contentInsets.top;
    for (NSCollectionLayoutBoundarySupplementaryItem *item in made.boundarySupplementaryItems) {
        if (![item.elementKind isEqualToString:UICollectionElementKindSectionHeader] || !item.extendsBoundary) {
            [items addObject:item];
            continue;
        }
        NSCollectionLayoutBoundarySupplementaryItem *aside = [NSCollectionLayoutBoundarySupplementaryItem boundarySupplementaryItemWithLayoutSize:item.layoutSize
                                                                                                                                      elementKind:item.elementKind
                                                                                                                                        alignment:item.alignment];
        aside.extendsBoundary = NO;
        aside.pinToVisibleBounds = item.pinToVisibleBounds;
        aside.zIndex = item.zIndex;
        [items addObject:aside];
        if (item.layoutSize.heightDimension.isAbsolute || item.layoutSize.heightDimension.isEstimated) band += item.layoutSize.heightDimension.dimension;
    }
    made.boundarySupplementaryItems = items;
    NSDirectionalEdgeInsets insets = made.contentInsets;
    // Keep the space below Home inside the measured shelf, so the grid and the next section
    // stay within their original layout band.
    insets.top = MIN(kHeadroom, MAX(0, band));
    band -= insets.top;
    made.contentInsets = insets;
    if (layout) objc_setAssociatedObject(layout, &kOffsetKey, band > 0 ? @(band) : nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

// Leave a little more space above the first row than between ordinary shelves.
// Grow the header itself so the card frames, taps and outer feed all agree.
static CGFloat roomForTitle(NSCollectionLayoutSection *section) {
    NSMutableArray *items = [section.boundarySupplementaryItems mutableCopy];
    for (NSUInteger i = 0; i < items.count; i++) {
        NSCollectionLayoutBoundarySupplementaryItem *item = items[i];
        if (![item.elementKind isEqual:UICollectionElementKindSectionHeader] || !item.extendsBoundary) continue;
        NSCollectionLayoutDimension *height = item.layoutSize.heightDimension;
        if (!(height.isAbsolute || height.isEstimated) || height.dimension < 20) continue;
        CGFloat room = 46;
        NSCollectionLayoutSize *size = [NSCollectionLayoutSize sizeWithWidthDimension:item.layoutSize.widthDimension
            heightDimension:[NSCollectionLayoutDimension absoluteDimension:height.dimension + room]];
        // Centre the whole control, including its menu and hit area, in the
        // space between the filter bar and the stacked sleeve edges.
        CGPoint offset = item.offset;
        offset.y += 9;
        NSCollectionLayoutBoundarySupplementaryItem *title = [NSCollectionLayoutBoundarySupplementaryItem
            boundarySupplementaryItemWithLayoutSize:size elementKind:item.elementKind alignment:item.alignment absoluteOffset:offset];
        NSDirectionalEdgeInsets padding = item.contentInsets;
        // Reserve 18 points inside the view for the larger line of type.
        padding.top += 22;
        padding.bottom += 6;
        title.contentInsets = padding;
        title.edgeSpacing = item.edgeSpacing;
        title.pinToVisibleBounds = item.pinToVisibleBounds;
        title.zIndex = item.zIndex;
        items[i] = title;
        section.boundarySupplementaryItems = items;
        return room;
    }
    return 0;
}

// The original button can finish its layout before the shelf is marked as
// Top picks. Ask it to restyle once on promotion or reuse, even at the same size.
static void updateTitle(UIView *shelf) {
    if (!SGRFocus() || !sg_showHeading) return;
    UIView *heading = SGRFindByIdentifier(shelf, @"Components.UI.SectionHeadingHome", &kHeadingKey);
    if (heading) SGForEachView(heading, ^(UIView *view) {
        if ([view isKindOfClass:UIButton.class]) [view setNeedsLayout];
    });
}

static UICollectionViewCompositionalLayoutSectionProvider wrapped(UICollectionViewCompositionalLayoutSectionProvider provider, SGRLayoutBox *box) {
    return ^NSCollectionLayoutSection *(NSInteger section, id<NSCollectionLayoutEnvironment> environment) {
        UICollectionViewCompositionalLayout *layout = box.layout;
        BOOL was = sg_enlarging;
        CGFloat wasWidth = sg_cardWidth, wasGrow = sg_cardGrow, wasContainer = sg_containerWidth;
        sg_enlarging = layout && objc_getAssociatedObject(layout, &kLargeKey) != nil;
        sg_containerWidth = environment.container.effectiveContentSize.width;
        sg_cardWidth = sg_cardGrow = 0;
        NSCollectionLayoutSection *made = provider(section, environment);
        if (sg_enlarging && made && !sg_showHeading) headingAside(made, layout);
        else if (sg_enlarging && made && SGRFocus() && sg_cardGrow > 0) {
            // Leave the provider's section intact if it reuses one across invalidations.
            // Ignore the new header dimensions in the card measurement hook.
            sg_containerWidth = 0;
            made = [made copy];
            sg_cardGrow += roomForTitle(made);
        }
        if (layout && sg_cardGrow > 0) objc_setAssociatedObject(layout, &kGrowKey, @(sg_cardGrow), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        sg_enlarging = was;
        sg_cardWidth = wasWidth;
        sg_cardGrow = wasGrow;
        sg_containerWidth = wasContainer;
        return made;
    };
}

static UICollectionViewCompositionalLayout *boxed(UICollectionViewCompositionalLayout *made, SGRLayoutBox *box) {
    box.layout = made;
    if (made) objc_setAssociatedObject(made, &kWrappedKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return made;
}

#pragma mark - the shelf above the grid

// Spotify's feed puts the shortcuts grid first and the shelves after it; the reference puts the large shelf first,
// right under the title, and the grid under it. The list's layout is Spotify's, one cell per section, so its
// attributes are moved as the list asks for them: the shelf's block takes the grid's place and the grid's moves
// down by the shelf's height, the gap between them kept. The sections between (dropped, 0 tall) stay where they
// are. Nothing else about the layout changes: its content size and every other section's place are its own.
static _Thread_local BOOL sg_unmoved;   // reading the layout's own frames, not the moved ones

// The grid's and the shelf's frames as the layout has them, and where the sections before the shelf end (the
// grid's bottom, or a kept shelf's when Cards from names a later one), worked out once per layout pass (the
// cache goes as the layout prepares again); NO while there is no swap to make. The sections and items asked for
// are checked against what the list has now: the feed can have changed under the indexes the measuring left.
static void topLost(UICollectionView *list);
static NSArray *feed(UICollectionView *list);
static __weak UICollectionViewLayout *sg_blocksLayout;
static BOOL sg_blocksKnown, sg_blocksSwap;
static CGRect sg_blocksGrid, sg_blocksShelf;
static CGFloat sg_blocksBefore;
// The sections the cached frames belong to: move() reads these, not the globals, which the measuring can change
// between two queries of one pass.
static NSInteger sg_blocksGridSection, sg_blocksShelfSection;

static BOOL blocks(UICollectionViewLayout *layout, CGRect *grid, CGRect *shelf, CGFloat *before) {
    if (!objc_getAssociatedObject(layout, &kListKey)) return NO;
    if (sg_blocksKnown && sg_blocksLayout == layout) {
        *grid = sg_blocksGrid;
        *shelf = sg_blocksShelf;
        *before = sg_blocksBefore;
        return sg_blocksSwap;
    }
    sg_blocksLayout = layout;
    sg_blocksKnown = YES;
    sg_blocksSwap = NO;
    UICollectionView *list = layout.collectionView;
    if (!list) return NO;
    SGRHomeShelfPositions *positions = positionsFor(list);
    NSInteger shelfSection = positions.topIndex == NSIntegerMax ? NSNotFound : positions.topIndex / 10000, shelfItem = positions.topIndex % 10000;
    if (shelfSection == NSNotFound) return NO;
    NSInteger sections = list.numberOfSections;
    NSInteger anchor = positions.gridSection;
    if (anchor == NSNotFound || anchor >= sections || [list numberOfItemsInSection:anchor] < 1) {
        positions.gridSection = anchor = NSNotFound;
    }
    // Some filters have no shortcuts. A pinned shelf still moves ahead of the other
    // visible shelves, without moving unrelated controls above the first shelf.
    if (SGRFocus() && (anchor == NSNotFound || SGHidden(SGRKeyHomeHideShortcuts)) && SGRHomeTopPicksFrom()) {
        anchor = NSNotFound;
        NSArray *names = feed(list);
        for (NSInteger i = 0; i < shelfSection && i < (NSInteger)names.count; i++) {
            id name = names[i];
            if (![name isKindOfClass:NSString.class] || SGRHomeShelfHidden(name)) continue;
            if ([list numberOfItemsInSection:i] > 0) { anchor = i; break; }
        }
    }
    if (anchor == NSNotFound || anchor >= shelfSection) return NO;
    sg_blocksGridSection = anchor;
    sg_blocksShelfSection = shelfSection;
    if (shelfSection >= sections || shelfItem >= [list numberOfItemsInSection:shelfSection]) {
        // The feed changed under the index (a filter, a reload): the shelves on screen are measured again for a new top.
        topLost(list);
        return NO;
    }
    sg_unmoved = YES;
    UICollectionViewLayoutAttributes *a = [layout layoutAttributesForItemAtIndexPath:[NSIndexPath indexPathForItem:0 inSection:anchor]];
    UICollectionViewLayoutAttributes *b = [layout layoutAttributesForItemAtIndexPath:[NSIndexPath indexPathForItem:shelfItem inSection:shelfSection]];
    CGFloat last = CGRectGetMaxY(a.frame);
    if (a && b) {
        for (UICollectionViewLayoutAttributes *between in [layout layoutAttributesForElementsInRect:CGRectUnion(a.frame, b.frame)]) {
            NSInteger section = between.indexPath.section;
            if (section >= anchor && section < shelfSection) last = MAX(last, CGRectGetMaxY(between.frame));
        }
    }
    sg_unmoved = NO;
    if (!a || !b || last > CGRectGetMinY(b.frame)) return NO;
    *grid = sg_blocksGrid = a.frame;
    *shelf = sg_blocksShelf = b.frame;
    *before = sg_blocksBefore = last;
    sg_blocksSwap = YES;
    return YES;
}

// Swap the two blocks while preserving their original gap and combined outer bounds.
static UICollectionViewLayoutAttributes *placed(UICollectionViewLayoutAttributes *attributes, CGRect grid, CGRect shelf, CGFloat before) {
    NSInteger section = attributes.indexPath.section, gridSection = sg_blocksGridSection, shelfSection = sg_blocksShelfSection;
    CGRect frame = attributes.frame;
    if (section >= gridSection && section < shelfSection) frame.origin.y += CGRectGetMaxY(shelf) - before;
    else if (section == shelfSection) frame.origin.y += CGRectGetMinY(grid) - CGRectGetMinY(shelf);
    else return attributes;
    attributes = [attributes copy];
    attributes.frame = frame;
    return attributes;
}

%hook UICollectionViewCompositionalLayout
- (instancetype)initWithSectionProvider:(UICollectionViewCompositionalLayoutSectionProvider)provider
                          configuration:(UICollectionViewCompositionalLayoutConfiguration *)configuration {
    if (!provider) return %orig;
    SGRLayoutBox *box = [SGRLayoutBox new];
    return boxed(%orig(wrapped(provider, box), configuration), box);
}
- (instancetype)initWithSectionProvider:(UICollectionViewCompositionalLayoutSectionProvider)provider {
    if (!provider) return %orig;
    SGRLayoutBox *box = [SGRLayoutBox new];
    return boxed(%orig(wrapped(provider, box)), box);
}
- (void)prepareLayout {
    %orig;
    if (sg_blocksLayout == (UICollectionViewLayout *)self) sg_blocksKnown = NO;
}

- (NSArray<UICollectionViewLayoutAttributes *> *)layoutAttributesForElementsInRect:(CGRect)rect {
    if (sg_unmoved) return %orig;
    CFTimeInterval began = SGRHomeProbeBegin();
    CGRect grid, shelf;
    CGFloat before;
    BOOL swap = blocks((UICollectionViewLayout *)self, &grid, &shelf, &before);
    if (!swap) {
        SGRHomeProbeEnd(SGRHomeProbeListAttrs, began);
        return %orig;
    }
    // Query both complete blocks when either is visible, including the original gap.
    CGRect band = CGRectUnion(grid, shelf);
    if (!CGRectIntersectsRect(rect, band)) {
        SGRHomeProbeEnd(SGRHomeProbeListAttrs, began);
        return %orig;
    }
    NSMutableArray<UICollectionViewLayoutAttributes *> *moved = [NSMutableArray array];
    CGRect whole = CGRectUnion(rect, band);
    NSArray<UICollectionViewLayoutAttributes *> *all = %orig(whole);
    for (UICollectionViewLayoutAttributes *attributes in all) {
        UICollectionViewLayoutAttributes *item = placed(attributes, grid, shelf, before);
        if (CGRectIntersectsRect(item.frame, rect)) [moved addObject:item];
    }
    SGRHomeProbeEnd(SGRHomeProbeListAttrs, began);
    return moved;
}

- (UICollectionViewLayoutAttributes *)layoutAttributesForItemAtIndexPath:(NSIndexPath *)indexPath {
    UICollectionViewLayoutAttributes *attributes = %orig;
    if (sg_unmoved || !attributes) return attributes;
    CFTimeInterval began = SGRHomeProbeBegin();
    CGRect grid, shelf;
    CGFloat before;
    if (blocks((UICollectionViewLayout *)self, &grid, &shelf, &before)) {
        attributes = placed(attributes, grid, shelf, before);
    }
    SGRHomeProbeEnd(SGRHomeProbeListAttrs, began);
    return attributes;
}
%end

%hook NSCollectionLayoutSize
+ (instancetype)sizeWithWidthDimension:(NSCollectionLayoutDimension *)width heightDimension:(NSCollectionLayoutDimension *)height {
    if (!width.isAbsolute || width.dimension < kSmallest || sg_containerWidth <= 0) return %orig;
    BOOL sized = height.isAbsolute || height.isEstimated;
    // The cards come first, then the row that holds them all (1634 by 195 on the phone): the row is as many cards
    // wide, so it widens as much, but grows in height only as much as a card does.
    if (sg_cardWidth == 0 || width.dimension < sg_cardWidth) {
        sg_cardWidth = width.dimension;
        // A square inset by kMat starts at kMat and ends at width - kMat.
        if (sized) {
            // Keep the shelf and its parent in step, even when only the card width needs to grow.
            if (SGRFocus()) sg_cardGrow = MAX(1, targetWidth() + 54 - height.dimension);
            else if (SGRHomeShowcase()) sg_cardGrow = MAX(1, round(targetWidth() * 0.62) - height.dimension);
            else sg_cardGrow = MAX(0, targetWidth() - kMat + kCaption - height.dimension);
        }
    }
    if (!sg_enlarging || !sized || sg_cardGrow <= 0) return %orig;
    CGFloat scale = targetWidth() / sg_cardWidth;
    NSCollectionLayoutDimension *wider = [NSCollectionLayoutDimension absoluteDimension:round(width.dimension * scale)];
    NSCollectionLayoutDimension *taller = (height.isAbsolute || SGRHomeShowcase() || SGRFocus()) ? [NSCollectionLayoutDimension absoluteDimension:height.dimension + sg_cardGrow]
                                                            : [NSCollectionLayoutDimension estimatedDimension:height.dimension + sg_cardGrow];
    return %orig(wider, taller);
}
%end

#pragma mark - the shelf Cards from names, from the feed

// HomeFeed.swift.
@interface SGRHomeFeed : NSObject
+ (NSArray *)headingsOf:(id)page;
@end

// The model's identities as last read (NSNull for a section with no heading) and the list's section count then.
// Spotify's feed comes again with a new count nearly always (30 to 31 at launch, 18, 20, 21 through a refresh on
// 9.1.90); one that keeps the count is caught by the first heading read off a cell that disagrees with it.
static NSArray *sg_feed;
static __weak UICollectionView *sg_feedOwner;
static NSInteger sg_feedSections = -1;
// One identity per section of the list from the model, nil when the model can't be read or does not match the
// list's sections (a snapshot the list has not taken yet).
static NSArray *feed(UICollectionView *list) {
    NSInteger sections = list.numberOfSections;
    if (sg_feed && sg_feedOwner == list && sg_feedSections == sections) return sg_feed;
    sg_feedOwner = list;
    CFTimeInterval began = SGRHomeProbeBegin();
    NSArray *headings = [SGRHomeFeed headingsOf:list.delegate];
    NSMutableArray *identities = [NSMutableArray arrayWithCapacity:headings.count];
    for (id heading in headings) {
        [identities addObject:[heading isKindOfClass:NSArray.class] ? SGRHomeShelfIdentityFrom(heading[0], heading[1]) : NSNull.null];
    }
    SGRHomeProbeEnd(SGRHomeProbeFeed, began);
    sg_feed = headings && (NSInteger)headings.count == sections ? identities : nil;
    sg_feedSections = sections;
    return sg_feed;
}

// The section's identity in the model, nil for none or when the model can't be read.
static NSString *feedIdentity(UICollectionView *list, NSInteger section) {
    NSArray *identities = feed(list);
    id identity = section < (NSInteger)identities.count ? identities[section] : nil;
    return [identity isKindOfClass:NSString.class] ? identity : nil;
}

// A heading read off a shelf's cell that is not what the model last said of its section: the model moved on under
// the same section count, and is read again.
static void feedRead(UICollectionView *list, NSInteger section, NSString *onScreen) {
    if (sg_feedOwner != list || !sg_feed || sg_feedSections != list.numberOfSections || section >= (NSInteger)sg_feed.count) return;
    id entry = sg_feed[section];
    if ([entry isKindOfClass:NSString.class] && [entry isEqualToString:onScreen]) return;
    SGLog(@"redesign home: the feed's model moved on under section %ld (\"%@\" on screen, %@ in the model)", (long)section, onScreen, entry);
    sg_feed = nil;
}

// With no top yet and Cards from naming a shelf, the top is that shelf's section in the model, measured or not: the
// swap brings its cell on screen, and its measuring draws it large.
static void topFromFeed(UICollectionView *list) {
    SGRHomeShelfPositions *positions = positionsFor(list);
    NSString *from = SGRHomeTopPicksFrom();
    if (positions.topIndex != NSIntegerMax || !from || SGRHomeShelfHidden(from)) return;
    NSArray *identities = feed(list);
    if (!identities) return;
    NSUInteger section = [identities indexOfObject:from];
    if (section == NSNotFound || ([identities isEqualToArray:positions.overruled] && [from isEqualToString:positions.overruledFrom])) return;
    positions.topIndex = (NSInteger)section * 10000;
    positions.topFeed = identities;
    sg_blocksKnown = NO;
    // Mid-measure here: the list lays out again once this pass is over, so the swap shows now and not on a scroll.
    __weak UICollectionView *weakList = list;
    dispatch_async(dispatch_get_main_queue(), ^{ [weakList.collectionViewLayout invalidateLayout]; });
}

// The top shelf is no longer one (hidden, not the one Cards from names, or gone with the feed): the page's color goes,
// and every shelf on screen is measured again, so the next one takes the place now rather than on the next scroll.
static void topLost(UICollectionView *list) {
    SGRHomeShelfPositions *positions = positionsFor(list);
    positions.topIndex = NSIntegerMax;
    positions.topFeed = nil;
    sg_blocksKnown = NO;
    sg_largeShelf = nil;
    SGRHomeSetPageTint(nil);
    static Class shelf;
    if (!shelf) shelf = NSClassFromString(@"_TtC16Home_CarouselKit29TouchCancellingCollectionView");
    for (UICollectionViewCell *cell in list.visibleCells) {
        UIView *root = cell.contentView.subviews.firstObject.subviews.firstObject;
        if (shelf && [root isKindOfClass:shelf]) SGRHomeMeasureAgain(root);
    }
}

// A shelf stops being large: its mark goes, and what read the mark as "the top" (the Show all control, the page's
// color) with it. Its cells are made again from Spotify's layout: a cell the new layout puts off screen kept its old
// frame on screen.
static void dropLarge(UICollectionView *shelf) {
    objc_setAssociatedObject(shelf.collectionViewLayout, &kLargeKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    updateTitle(shelf);
    if (sg_largeShelf == shelf) sg_largeShelf = nil;
    SGRHomeSetPageTint(nil);
    [shelf.collectionViewLayout invalidateLayout];
    __weak UICollectionView *weakShelf = shelf;
    dispatch_async(dispatch_get_main_queue(), ^{ [weakShelf reloadData]; });
}

%hook _TtC12Element_List18CollectionViewCell
- (UICollectionViewLayoutAttributes *)preferredLayoutAttributesFittingAttributes:(UICollectionViewLayoutAttributes *)attributes {
    static Class shelf;
    if (!shelf) shelf = NSClassFromString(@"_TtC16Home_CarouselKit29TouchCancellingCollectionView");
    UIView *content = ((UICollectionViewCell *)self).contentView.subviews.firstObject;
    // Home's sections only, as HomeSections.x tells them: a shelf on another page is not Home's top.
    if (!SGClassNamed(object_getClass(content), @"Home_EvoPageImpl13HomeStructure")) return %orig;
    UIView *root = content.subviews.firstObject;
    NSInteger index = attributes.indexPath.section * 10000 + attributes.indexPath.item;
    UIView *list = ((UIView *)self).superview;
    while (list && ![list isKindOfClass:UICollectionView.class]) list = list.superview;
    SGRHomeShelfPositions *positions = positionsFor((UICollectionView *)list);
    UICollectionViewLayout *listLayout = ((UICollectionView *)list).collectionViewLayout;
    if (listLayout && !objc_getAssociatedObject(listLayout, &kListKey)) objc_setAssociatedObject(listLayout, &kListKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    // The heading on screen, read before the measuring sizes the cell; nil while the shelf has none to read, when
    // the model's heading for the section stands in.
    NSString *onScreen = nil;
    // Spotify reuses a shelf's view for another section as the feed scrolls (and for another shelf at the same index
    // when the feed comes again), and its layout, which carries the mark and the sizes read from it, comes along. A
    // view serving a new shelf drops both before Spotify lays it out for this measuring: the other shelf's cards are
    // never drawn large for a pass, and a view back on the top is measured at Spotify's size first, then made large.
    if (shelf && [root isKindOfClass:shelf]) {
        UICollectionViewLayout *layout = ((UICollectionView *)root).collectionViewLayout;
        BOOL marked = objc_getAssociatedObject(layout, &kLargeKey) != nil;
        if (marked && index != positions.topIndex) dropLarge((UICollectionView *)root);
        onScreen = SGRHomeShelfIdentity(root);
        if (list && onScreen) feedRead((UICollectionView *)list, attributes.indexPath.section, onScreen);
        // The same name before and after the heading comes in, so the sizes and the mark stay with the shelf.
        NSString *served = onScreen ?: (list ? feedIdentity((UICollectionView *)list, attributes.indexPath.section) : nil) ?: [@(index) stringValue];
        if (![served isEqualToString:objc_getAssociatedObject(layout, &kServedKey)]) {
            objc_setAssociatedObject(layout, &kServedKey, served, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            char *keys[] = {&kNaturalKey, &kGrowKey, &kOffsetKey, &kAskedKey};
            for (size_t i = 0; i < sizeof(keys) / sizeof(keys[0]); i++) objc_setAssociatedObject(layout, keys[i], nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            if (objc_getAssociatedObject(layout, &kLargeKey)) dropLarge((UICollectionView *)root);
        }
    }
    UICollectionViewLayoutAttributes *result = %orig;
    if (list) topFromFeed((UICollectionView *)list);
    if (!shelf || ![root isKindOfClass:shelf] || result.size.height <= kHeading) {
        // The top's place holds something else now (the feed came again): the next shelf measured takes it.
        if (index == positions.topIndex) topLost((UICollectionView *)list);
        // The shortcuts grid is the one bare list Home has (HomeSections.x); a section of anything else in its place
        // (no shortcuts) leaves the order alone.
        BOOL grid = [root isKindOfClass:UICollectionView.class] && !(shelf && [root isKindOfClass:shelf]) && !root.accessibilityIdentifier.length
                    && result.size.height > 0;
        if (grid) positions.gridSection = attributes.indexPath.section;
        else if (attributes.indexPath.section == positions.gridSection) positions.gridSection = NSNotFound;
        sg_blocksKnown = NO;
        return result;
    }
    UICollectionViewLayout *layout = ((UICollectionView *)root).collectionViewLayout;
    // The shelf drawn large: the one Cards from names, else the one nearest the top; never one switched off.
    NSString *identity = onScreen ?: feedIdentity((UICollectionView *)list, attributes.indexPath.section), *from = SGRHomeTopPicksFrom();
    // A pin on another filter should not take this filter's first shelf away.
    if (SGRFocus() && from && list) {
        NSArray *identities = feed((UICollectionView *)list);
        if (SGRHomeShelfHidden(from) || (identities && ![identities containsObject:from])) from = nil;
    }
    BOOL candidate = !SGRHomeShelfHidden(identity) && (!from || [identity isEqualToString:from]);
    // The heading bears the model's top out, or reads otherwise: then that model's answer is not taken again.
    if (onScreen && index == positions.topIndex && positions.topFeed) {
        if (!candidate) {
            positions.overruled = positions.topFeed;
            positions.overruledFrom = from;
            SGLog(@"redesign home: top picks from the model read \"%@\" on screen, not \"%@\": going by headings until the feed changes", onScreen, from);
        }
        positions.topFeed = nil;
    }
    if (candidate && index < positions.topIndex) positions.topIndex = index;
    else if (!candidate && index == positions.topIndex) topLost((UICollectionView *)list);
    BOOL large = index == positions.topIndex, was = objc_getAssociatedObject(layout, &kLargeKey) != nil;
    if (large) sg_largeShelf = (UICollectionView *)root;
    // The shelf's height as Spotify sizes it, from a measuring before it was large.
    if (!was) objc_setAssociatedObject(layout, &kNaturalKey, @(result.size.height), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (was && !large) dropLarge((UICollectionView *)root);
    if (large && !was) {
        objc_setAssociatedObject(layout, &kLargeKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        updateTitle(root);
        [layout invalidateLayout];
        // Laid out large now, so the band its heading took (kOffsetKey) and the cards' height are known to the size
        // below on this pass, not on a later one, which would set the cell to a wrong height in between.
        [root layoutIfNeeded];
        static dispatch_once_t once;
        dispatch_once(&once, ^{
            SGLog(@"redesign home: top picks at %ld, its layout %@ (%@)", (long)index, NSStringFromClass(layout.class),
                  objc_getAssociatedObject(layout, &kWrappedKey) ? @"sized by a provider" : @"not made by a provider: left as it is");
        });
    }
    NSNumber *natural = objc_getAssociatedObject(layout, &kNaturalKey);
    // Spotify's height for the shelf: its first measuring can be an estimate (244 for 235), so a lower one replaces
    // it. Measured with its cards drawn large it comes out taller, and is not taken: grown again, it would grow on
    // every pass.
    if (large && natural && result.size.height < natural.doubleValue) {
        natural = @(result.size.height);
        objc_setAssociatedObject(layout, &kNaturalKey, natural, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    NSNumber *grow = objc_getAssociatedObject(layout, &kGrowKey);
    // The net space recovered by hiding the heading, after retaining the top inset (headingAside): its
    // cell is that much shorter.
    CGFloat offset = large ? [objc_getAssociatedObject(layout, &kOffsetKey) doubleValue] : 0;
    // Never shorter than what the shelf lays out: Spotify's height can be taken before its tallest card sized
    // itself (a title on 4 lines), and the shelf then scrolls inside its cell. The shelf's height comes from its
    // cards, not from the cell, so taking it does not feed back.
    if (natural && large && grow) result.size = CGSizeMake(result.size.width, MAX(natural.doubleValue + grow.doubleValue - offset,
                                                                              ceil(layout.collectionViewContentSize.height)));
    else if (natural && was) result.size = CGSizeMake(result.size.width, natural.doubleValue);
    return result;
}
%end

%hook _TtC16Home_CarouselKit29TouchCancellingCollectionView
// The large shelf's cards sized themselves after its cell was measured and no longer fit: measure the cell again.
- (void)setContentSize:(CGSize)size {
    %orig;
    UICollectionView *shelf = (UICollectionView *)self;
    UICollectionViewLayout *layout = shelf.collectionViewLayout;
    if (!objc_getAssociatedObject(layout, &kLargeKey) || size.height <= shelf.bounds.size.height + 0.5) return;
    NSNumber *asked = objc_getAssociatedObject(layout, &kAskedKey);
    if (asked && asked.doubleValue == size.height) return;
    objc_setAssociatedObject(layout, &kAskedKey, @(size.height), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    SGRHomeMeasureAgain(shelf);
}

// VoiceOver reads a list's cells in their index order, which the swap no longer draws: while the swap is in
// effect, the page's list reads the cells on screen in the order they are on screen (the list's own answer is its
// cells on screen too; reaching the rest is UIScrollView's accessibilityScroll:, which this leaves alone).
- (NSArray *)accessibilityElements {
    UICollectionView *list = (UICollectionView *)self;
    CGRect grid, shelf;
    CGFloat before;
    if (!blocks(list.collectionViewLayout, &grid, &shelf, &before)) return %orig;
    NSArray<UICollectionViewCell *> *cells = [list.visibleCells sortedArrayUsingComparator:^NSComparisonResult(UIView *a, UIView *b) {
        return a.frame.origin.y < b.frame.origin.y ? NSOrderedAscending : a.frame.origin.y > b.frame.origin.y ? NSOrderedDescending : NSOrderedSame;
    }];
    NSMutableArray *elements = [NSMutableArray array];
    for (UICollectionViewCell *cell in cells) {
        if (!cell.accessibilityElementsHidden && cell.bounds.size.height > 0) [elements addObject:cell];
    }
    return elements;
}
%end

// Installed only while the heading is hidden.
%group SGRTopPicksHeadingAside
%hook _TtC16Home_CarouselKit29TouchCancellingCollectionView
// The large shelf's heading lies over its cards' top (headingAside), transparent and without touches; a shelf no
// longer large gets it back. Set here, on the shelf's own pass, since the heading's button lays out before the
// shelf is marked and not after.
- (void)layoutSubviews {
    %orig;
    CFTimeInterval began = SGRHomeProbeBegin();
    UICollectionView *shelf = (UICollectionView *)self;
    BOOL large = objc_getAssociatedObject(shelf.collectionViewLayout, &kLargeKey) != nil;
    BOOL held = objc_getAssociatedObject(shelf, &kHeldKey) != nil;
    // Every shelf and the page's list are this class: only the large one, or one that was, has work here.
    if (large || held) {
        UIView *heading = SGRFindByIdentifier(shelf, @"Components.UI.SectionHeadingHome", &kHeadingKey);
        if (heading && heading.alpha != (large ? 0 : 1)) {
            heading.alpha = large ? 0 : 1;
            heading.userInteractionEnabled = !large;
            heading.accessibilityElementsHidden = large;
        }
        if (held != large) objc_setAssociatedObject(shelf, &kHeldKey, large ? @YES : nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    SGRHomeProbeEnd(SGRHomeProbeShelfLayout, began);
}
%end
%end

UIControl *SGRHomeTopPicksShowAll(NSString **title) {
    UICollectionView *shelf = sg_largeShelf;
    // A heading kept on screen offers its own.
    if (sg_showHeading || !shelf.window) return nil;
    UIView *showAll = SGRFindByIdentifier(shelf, @"Components.UI.NavigationButtonHome", &kShowAllKey);
    __block UIControl *control = [showAll isKindOfClass:UIControl.class] ? (UIControl *)showAll : nil;
    if (!control) control = (UIControl *)SGFirstView(showAll, ^BOOL(UIView *v) {
        return [v isKindOfClass:UIControl.class];
    });
    if (!control || showAll.bounds.size.width < 1 || !SGShownUnder(showAll, shelf)) return nil;
    if (title) *title = SGRHomeShelfTitle(shelf);
    return control;
}

// Use the same shelf identities as Home > Cards from. Keep the page's list, scroll position,
// and section model intact. Remeasure only the visible shelves after changing the pin.
void SGRHomePinShelf(UICollectionView *list, NSString *identity) {
    if (!list.window || !SGRHomeCanEditShelves(list) || SGRHomeShelfHidden(identity)) return;
    if (identity.length) [NSUserDefaults.standardUserDefaults setObject:identity forKey:SGRKeyHomeTopPicksFrom];
    else [NSUserDefaults.standardUserDefaults removeObjectForKey:SGRKeyHomeTopPicksFrom];
    sg_pinRevision++;
    sg_feed = nil;
    topLost(list);
    topFromFeed(list);
    SGRHomeShelvesChanged(list);
}

void SGRHomeSetShelfHidden(UICollectionView *list, NSString *identity, BOOL hidden) {
    if (!list.window || !SGRHomeCanEditShelves(list) || !identity.length || SGRHomeShelfHidden(identity) == hidden) return;
    SGRHomeNoteShelf(identity);
    SGSetEnabled(SGRHomeShelfHideKey(identity), hidden);
    if (hidden && [identity isEqualToString:SGRHomeTopPicksFrom()])
        [NSUserDefaults.standardUserDefaults removeObjectForKey:SGRKeyHomeTopPicksFrom];
    SGRHomeShelvesChanged(list);
    if (SGEnabled(SGRKeyHomeTopPicks)) {
        sg_pinRevision++;
        sg_feed = nil;
        topLost(list);
        topFromFeed(list);
    }
}

static UIMenu *pinMenu(UICollectionView *list) {
    __weak UICollectionView *weakList = list;
    sg_feed = nil; // Read the live menu, including filters that reuse the same section count.
    NSArray *identities = feed(list);
    // Without a matching model, only offer shelves this filter actually displays.
    if (!identities) {
        NSMutableArray *visible = [NSMutableArray array];
        Class shelf = NSClassFromString(@"_TtC16Home_CarouselKit29TouchCancellingCollectionView");
        for (UICollectionViewCell *cell in list.visibleCells) {
            UIView *root = cell.contentView.subviews.firstObject.subviews.firstObject;
            NSString *name = shelf && [root isKindOfClass:shelf] ? SGRHomeShelfIdentity(root) : nil;
            if (name.length) [visible addObject:name];
        }
        identities = visible;
    }
    NSString *current = SGRHomeTopPicksFrom();
    NSMutableArray<UIAction *> *items = [NSMutableArray array];
    UIAction *automatic = [UIAction actionWithTitle:SGL(@"settings.home.layout.unpin", @"Use Spotify’s order")
        image:[UIImage systemImageNamed:@"arrow.up.to.line"] identifier:nil handler:^(UIAction *action) {
            SGRHomePinShelf(weakList, nil);
        }];
    automatic.state = current.length ? UIMenuElementStateOff : UIMenuElementStateOn;
    [items addObject:automatic];
    for (NSString *identity in SGRHomeShelvesSeen()) {
        if (SGRHomeShelfHidden(identity) || ![identities containsObject:identity]) continue;
        UIAction *choice = [UIAction actionWithTitle:identity image:nil identifier:nil handler:^(UIAction *action) {
            SGRHomePinShelf(weakList, identity);
        }];
        choice.state = [identity isEqualToString:current] ? UIMenuElementStateOn : UIMenuElementStateOff;
        [items addObject:choice];
    }
    if (!current.length && items.count < 2) return nil;
    return [UIMenu menuWithTitle:SGL(@"settings.home.layout.choose_first", @"Choose first shelf") image:[UIImage systemImageNamed:@"pin"]
                     identifier:nil options:0 children:items];
}

UIMenu *SGRHomeOptionsMenu(UICollectionView *list) {
    NSMutableArray<UIMenuElement *> *options = [NSMutableArray array];
    if (SGRHomeCanEditShelves(list)) {
        UIMenu *pin = SGEnabled(SGRKeyHomeTopPicks) ? pinMenu(list) : nil;
        if (pin) [options addObject:pin];
        NSMutableArray<UIAction *> *hidden = [NSMutableArray array];
        __weak UICollectionView *weakList = list;
        for (NSString *name in SGRHomeShelvesSeen()) {
            if (!SGRHomeShelfHidden(name)) continue;
            [hidden addObject:[UIAction actionWithTitle:name image:nil identifier:nil handler:^(UIAction *action) {
                SGRHomeSetShelfHidden(weakList, name, NO);
            }]];
        }
        if (hidden.count) [options addObject:[UIMenu menuWithTitle:SGL(@"settings.home.layout.restore", @"Restore shelf")
            image:[UIImage systemImageNamed:@"eye"] identifier:nil options:0 children:hidden]];
    }
    [options addObject:[UIAction actionWithTitle:SGL(@"settings.home.layout.customize", @"Customize Home")
        image:[UIImage systemImageNamed:@"slider.horizontal.3"] identifier:nil handler:^(UIAction *action) {
            UIViewController *owner = SGTopController();
            if (owner) SGShowPage(owner, SGRHomeSettingsPage());
        }]];
    return [UIMenu menuWithTitle:@"" image:nil identifier:nil options:UIMenuOptionsDisplayInline children:options];
}

#pragma mark - the large card

static char kPartsKey, kCoverKey, kShownKey;

@interface SGRLargeCardParts : NSObject
@property (nonatomic, strong) UIView *surface;
@property (nonatomic, strong) UIImageView *cover;
@property (nonatomic, strong) CAGradientLayer *shade;
@property (nonatomic, strong) CALayer *stackMask;
@property (nonatomic, strong) UILabel *lead, *second, *eyebrow, *position;
@property (nonatomic, strong) CAGradientLayer *record;
@property (nonatomic, strong) CAShapeLayer *grooves;
@property (nonatomic, copy) NSArray<UILabel *> *theirs;   // Spotify's labels made transparent, to bring back
@end
@implementation SGRLargeCardParts
@end

static UILabel *footerLabel(UIFont *font, UIColor *color) {
    UILabel *label = [UILabel new];
    label.font = font;
    label.textColor = color;
    label.lineBreakMode = NSLineBreakByTruncatingTail;
    label.userInteractionEnabled = NO;
    label.accessibilityElementsHidden = YES;   // the button reads the whole card out already
    return label;
}

// Spotify's labels with text, top to bottom: its first line, then its second (the kind over the name on a
// "More like" card, the name over "Album • Artist" in Recents), then the sponsored line when there is one.
static NSArray<UILabel *> *spotifyLabels(UIView *card, SGRLargeCardParts *parts) {
    NSMutableArray<UILabel *> *labels = [NSMutableArray array];
    SGForEachView(card, ^(UIView *v) {
        if (![v isKindOfClass:UILabel.class] || v == parts.lead || v == parts.second || v == parts.eyebrow || v == parts.position) return;
        if (((UILabel *)v).text.length && SGShownUnder(v, card)) [labels addObject:(UILabel *)v];
    });
    return [labels sortedArrayUsingComparator:^NSComparisonResult(UILabel *a, UILabel *b) {
        CGFloat ya = [a convertRect:a.bounds toView:card].origin.y, yb = [b convertRect:b.bounds toView:card].origin.y;
        return ya < yb ? NSOrderedAscending : ya > yb ? NSOrderedDescending : NSOrderedSame;
    }];
}

static void restore(UIView *card, SGRLargeCardParts *parts) {
    UIView *holder = SGRFindByIdentifier(card, @"Encore.ImageView", &kCoverKey);
    if (holder.alpha == 0) holder.alpha = 1;
    card.layer.cornerRadius = 0;
    card.layer.masksToBounds = NO;
    [parts.cover removeFromSuperview];
    [parts.surface removeFromSuperview];
    [parts.lead removeFromSuperview];
    [parts.second removeFromSuperview];
    [parts.eyebrow removeFromSuperview];
    [parts.position removeFromSuperview];
    for (UILabel *label in parts.theirs) label.alpha = 1;
    objc_setAssociatedObject(card, &kPartsKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(card, &kShownKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static void setColor(SGRLargeCardParts *parts, UIColor *color, BOOL animated) {
    color = color ?: SGRElevated(UIColor.blackColor);
    if ([parts.surface.backgroundColor isEqual:color]) return;
    if (!animated || !parts.surface.window) {
        parts.surface.backgroundColor = color;
        return;
    }
    SGRAnimate(SGRMotionFade, ^{ parts.surface.backgroundColor = color; }, nil);
}

// The first card of the large shelf: the page takes its color.
static BOOL isFirstCard(UIView *card) {
    UIView *cell = card;
    while (cell && ![cell isKindOfClass:UICollectionViewCell.class]) cell = cell.superview;
    UICollectionView *shelf = sg_largeShelf;
    if (!cell || !shelf || ![cell isDescendantOfView:shelf]) return NO;
    NSIndexPath *path = [shelf indexPathForCell:(UICollectionViewCell *)cell];
    return path && path.item == 0;
}

static void tintCard(UIView *card, UIImageView *cover) {
    SGRLargeCardParts *parts = objc_getAssociatedObject(card, &kPartsKey);
    UIImage *image = cover.image;
    if (!parts) return;
    if (!SGEnabled(SGRKeyHomeTopPicksColour)) {
        objc_setAssociatedObject(card, &kShownKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        setColor(parts, nil, NO);
        if (isFirstCard(card)) SGRHomeSetPageTint(nil);
        return;
    }
    // A cover Spotify is loading again (back on Home) has no image for a moment: the colors stay until it comes,
    // rather than the card and the page going black between.
    if (!image) return;
    if (objc_getAssociatedObject(card, &kShownKey) == image) return;
    objc_setAssociatedObject(card, &kShownKey, image, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    __weak UIView *weakCard = card;
    // Top picks is the Home look's, whose cards take the strong tint.
    SGRHomeTintForCover(image, YES, ^(UIColor *color) {
        UIView *strongCard = weakCard;
        // A card reused for another cover in the meantime has asked for that one.
        if (!strongCard || objc_getAssociatedObject(strongCard, &kShownKey) != image) return;
        SGRLargeCardParts *now = objc_getAssociatedObject(strongCard, &kPartsKey);
        if (now) setColor(now, color, YES);
        if (isFirstCard(strongCard)) SGRHomeSetPageTint(color);
    });
}

// The record sits behind the uncut square. Only its outer edge shows beside the sleeve.
static void prepareSleeve(SGRLargeCardParts *parts) {
    parts.shade.locations = @[@0, @0.48, @1];
    parts.shade.colors = @[(id)[UIColor colorWithWhite:0 alpha:0.58].CGColor,
                           (id)[UIColor colorWithWhite:0 alpha:0.18].CGColor,
                           (id)[UIColor colorWithWhite:1 alpha:0.18].CGColor];
    parts.record = [CAGradientLayer layer];
    UIColor *black = [UIColor colorWithWhite:0.035 alpha:1];
    UIColor *glint = [UIColor colorWithWhite:0.23 alpha:1];
    parts.record.colors = @[(id)black.CGColor, (id)glint.CGColor, (id)black.CGColor, (id)black.CGColor, (id)glint.CGColor];
    parts.record.locations = @[@0, @0.24, @0.38, @0.76, @1];
    parts.record.borderColor = [UIColor colorWithWhite:1 alpha:0.26].CGColor;
    parts.record.borderWidth = 0.5;
    parts.grooves = [CAShapeLayer layer];
    parts.grooves.fillColor = nil;
    parts.grooves.strokeColor = [UIColor colorWithWhite:1 alpha:0.15].CGColor;
    parts.grooves.lineWidth = 0.5;
    [parts.record addSublayer:parts.grooves];
    [parts.surface.layer addSublayer:parts.record];
    parts.cover.layer.cornerRadius = 8;
    parts.eyebrow = footerLabel([UIFont systemFontOfSize:11 weight:UIFontWeightBold], SGRSecondary());
    parts.eyebrow.text = SGL(@"settings.home.top_picks.title", @"Top picks").localizedUppercaseString;
    parts.position = footerLabel([UIFont monospacedDigitSystemFontOfSize:12 weight:UIFontWeightSemibold], SGRSecondary());
    parts.second.numberOfLines = 2;
}

static void layoutSleeve(UIView *card, SGRLargeCardParts *parts) {
    CGFloat w = card.bounds.size.width, h = card.bounds.size.height;
    BOOL rtl = card.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    CGFloat pad = round(w * 0.055), side = floor(MIN(w * 0.42, h * 0.78));
    CGFloat artX = round(w * 0.465);
    CGFloat textWidth = artX - pad - 10, x = rtl ? w - pad - textWidth : pad;
    CGFloat center = rtl ? w - artX - side / 2 : artX + side / 2;
    parts.cover.bounds = CGRectMake(0, 0, side, side);
    parts.cover.center = CGPointMake(center, h / 2);
    parts.cover.transform = CGAffineTransformMakeRotation(rtl ? 0.065 : -0.065);
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    parts.shade.startPoint = CGPointMake(rtl ? 1 : 0, 0.8);
    parts.shade.endPoint = CGPointMake(rtl ? 0 : 1, 0.2);
    CGFloat vinyl = MAX(0, side - 6);
    if (parts.record.bounds.size.width != vinyl) {
        parts.record.bounds = CGRectMake(0, 0, vinyl, vinyl);
        parts.record.cornerRadius = vinyl / 2;
        parts.grooves.frame = parts.record.bounds;
        UIBezierPath *path = [UIBezierPath bezierPath];
        for (CGFloat inset = 3; inset < vinyl / 3; inset += 3) {
            [path appendPath:[UIBezierPath bezierPathWithOvalInRect:CGRectInset(parts.record.bounds, inset, inset)]];
        }
        parts.grooves.path = path.CGPath;
    }
    parts.record.position = CGPointMake(center + (rtl ? -1 : 1) * side * 0.20, h / 2);
    [CATransaction commit];

    if (parts.eyebrow.superview != card) [card addSubview:parts.eyebrow];
    if (parts.position.superview != card) [card addSubview:parts.position];
    UIView *cell = card;
    while (cell && ![cell isKindOfClass:UICollectionViewCell.class]) cell = cell.superview;
    UICollectionView *shelf = sg_largeShelf;
    NSIndexPath *path = shelf && cell && [cell isDescendantOfView:shelf] ? [shelf indexPathForCell:(UICollectionViewCell *)cell] : nil;
    NSInteger count = path && path.section < shelf.numberOfSections ? [shelf numberOfItemsInSection:path.section] : 0;
    parts.position.text = count > path.item ? [NSString stringWithFormat:@"%02ld  /  %02ld", (long)path.item + 1, (long)count] : nil;
    NSTextAlignment alignment = rtl ? NSTextAlignmentRight : NSTextAlignmentLeft;
    parts.eyebrow.textAlignment = parts.position.textAlignment = parts.lead.textAlignment = parts.second.textAlignment = alignment;
    parts.eyebrow.frame = CGRectMake(x, pad, textWidth, 16);
    parts.position.frame = CGRectMake(x, h - pad - 16, textWidth, 16);
    parts.lead.font = [UIFont systemFontOfSize:MIN(24, round(w * 0.056)) weight:UIFontWeightBold];
    CGFloat space = MAX(0, h - 2 * (pad + 21));
    CGFloat detail = parts.second.text.length ? MIN(ceil(parts.second.font.lineHeight * 2),
        [parts.second sizeThatFits:CGSizeMake(textWidth, CGFLOAT_MAX)].height) + 4 : 0;
    CGFloat title = MIN(MAX(0, space - detail), ceil([parts.lead sizeThatFits:CGSizeMake(textWidth, CGFLOAT_MAX)].height));
    parts.lead.frame = CGRectMake(x, floor((h - title - detail) / 2), textWidth, title);
    parts.second.frame = CGRectMake(x, CGRectGetMaxY(parts.lead.frame) + 4, textWidth, MAX(0, detail - 4));
}

// Two offset edges behind the original square distinguish a collection from a lone cover.
// One masked surface lets both edges and the narrow lower lip follow the existing palette.
static void focusStack(SGRLargeCardParts *parts, CGFloat side) {
    if (!parts.stackMask) {
        parts.stackMask = [CALayer layer];
        for (NSInteger i = 0; i < 3; i++) {
            CALayer *sheet = [CALayer layer];
            sheet.backgroundColor = UIColor.whiteColor.CGColor;
            sheet.cornerRadius = 8;
            sheet.cornerCurve = kCACornerCurveContinuous;
            [parts.stackMask addSublayer:sheet];
        }
        parts.surface.layer.mask = parts.stackMask;
        parts.shade.colors = @[(id)[UIColor colorWithWhite:0 alpha:0.42].CGColor,
                               (id)[UIColor colorWithWhite:1 alpha:0.09].CGColor,
                               (id)[UIColor colorWithWhite:1 alpha:0.25].CGColor];
        parts.shade.locations = @[@0, @0.04, @1];
    }
    if (parts.stackMask.bounds.size.width == side) return;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    parts.stackMask.frame = CGRectMake(0, 0, side, side + 11);
    for (NSInteger i = 0; i < 3; i++) {
        CGFloat inset = (2 - i) * 6;
        parts.stackMask.sublayers[i].frame = CGRectMake(inset, i * 4, side - 2 * inset, side + (i == 2 ? 3 : 0));
    }
    [CATransaction commit];
}

static BOOL styleLargeCard(UIView *card);
BOOL SGRHomeStyleLargeCard(UIView *card) {
    CFTimeInterval began = SGRHomeProbeBegin();
    BOOL styled = styleLargeCard(card);
    SGRHomeProbeEnd(SGRHomeProbeLargeCard, began);
    return styled;
}
static BOOL styleLargeCard(UIView *card) {
    SGRLargeCardParts *parts = objc_getAssociatedObject(card, &kPartsKey);
    UIView *holder = SGRFindByIdentifier(card, @"Encore.ImageView", &kCoverKey);
    UIImageView *cover = nil;
    for (UIView *sub in holder.subviews) {
        if ([sub isKindOfClass:UIImageView.class]) cover = (UIImageView *)sub;
    }
    // Confirm shelf membership first. Compact covers and shortcut tiles can have the same width.
    if (!SGRHomeInTopPicks(card) || card.bounds.size.width < (SGRFocus() ? 120 : kLargeCard) || !cover) {
        if (parts) restore(card, parts);
        return NO;
    }
    if (!parts) {
        parts = [SGRLargeCardParts new];
        parts.surface = [UIView new];
        parts.surface.userInteractionEnabled = NO;
        parts.surface.backgroundColor = SGRElevated(UIColor.blackColor);
        // A slight catchlight on the upper edge and a darker caption area over the sampled color.
        // The tint can still crossfade behind this layer as artwork arrives.
        parts.shade = [CAGradientLayer layer];
        parts.shade.colors = @[(id)[UIColor colorWithWhite:1 alpha:0.14].CGColor,
                               (id)[UIColor colorWithWhite:1 alpha:0].CGColor,
                               (id)[UIColor colorWithWhite:0 alpha:0.34].CGColor];
        parts.shade.locations = @[@0, @0.68, @1];
        [parts.surface.layer addSublayer:parts.shade];
        UIFontTextStyle caption = SGRFocus() ? UIFontTextStyleFootnote : UIFontTextStyleSubheadline;
        parts.lead = footerLabel(SGCategoryCappedFont(caption, UIFontWeightSemibold, UIContentSizeCategoryLarge), SGRPrimary());
        parts.second = footerLabel(SGCategoryCappedFont(UIFontTextStyleFootnote, UIFontWeightRegular, UIContentSizeCategoryLarge), SGRSecondary());
        // Keep the entire source square, including mix numbers and titles printed near the edge.
        parts.cover = [UIImageView new];
        parts.cover.contentMode = UIViewContentModeScaleAspectFit;
        parts.cover.layer.cornerCurve = kCACornerCurveContinuous;
        parts.cover.layer.cornerRadius = SGRFocus() ? 8 : SGRRadiusCard - kMat;
        parts.cover.clipsToBounds = YES;
        parts.cover.userInteractionEnabled = NO;
        if (SGRHomeShowcase()) prepareSleeve(parts);
        parts.cover.accessibilityElementsHidden = YES;
        objc_setAssociatedObject(card, &kPartsKey, parts, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        static dispatch_once_t once;
        dispatch_once(&once, ^{ SGLog(@"redesign home: top picks card %@ styled", NSStringFromCGRect(card.bounds)); });
    }
    // On every pass: the block is replaced, so a cover taken into another card tells the card it is in now, and a
    // card given a new image view is followed from this pass on.
    __weak UIView *weakCard = card;
    SGRObserveImage(cover, ^(UIImageView *view) {
        UIView *strongCard = weakCard;
        if (!strongCard || ![view isDescendantOfView:strongCard]) return;
        SGRLargeCardParts *now = objc_getAssociatedObject(strongCard, &kPartsKey);
        if (now.cover.image != view.image) now.cover.image = view.image;
        tintCard(strongCard, view);
    });
    CALayer *layer = card.layer;
    CGFloat radius = SGRFocus() ? 0 : SGRRadiusCard;
    if (layer.cornerRadius != radius) layer.cornerRadius = radius;
    if (layer.cornerCurve != kCACornerCurveContinuous) layer.cornerCurve = kCACornerCurveContinuous;
    if (!layer.masksToBounds) layer.masksToBounds = YES;
    // Spotify still handles input and loading through its own view.
    if (holder.alpha != 0) holder.alpha = 0;
    if (parts.cover.image != cover.image) parts.cover.image = cover.image;

    if (parts.surface.superview != card) [card insertSubview:parts.surface atIndex:0];
    if (!CGRectEqualToRect(parts.surface.frame, card.bounds)) parts.surface.frame = card.bounds;
    // Above the surface and under Spotify's views, which draw nothing over it but keep their place for touches.
    if (parts.cover.superview != card) [card insertSubview:parts.cover aboveSubview:parts.surface];
    if (!CGRectEqualToRect(parts.shade.frame, parts.surface.bounds)) {
        [CATransaction begin];
        [CATransaction setDisableActions:YES];
        parts.shade.frame = parts.surface.bounds;
        [CATransaction commit];
    }
    CGFloat side = card.bounds.size.width - 2 * kMat;
    CGRect square = CGRectMake(kMat, kMat, side, side);
    if (SGRFocus()) {
        side = card.bounds.size.width;
        focusStack(parts, side);
        square = CGRectMake(0, 8, side, side);
    }
    if (!parts.record && !CGRectEqualToRect(parts.cover.frame, square)) parts.cover.frame = square;

    NSArray<UILabel *> *theirs = spotifyLabels(card, parts);
    for (UILabel *label in theirs) {
        if (label.alpha != 0) label.alpha = 0;
    }
    if (![parts.theirs isEqualToArray:theirs]) {
        for (UILabel *label in parts.theirs) {
            if (![theirs containsObject:label]) label.alpha = 1;
        }
        parts.theirs = theirs;
    }
    // Spotify's lines in Spotify's order, the first bold and the rest on one line ("Album" over "Name – Artist"
    // for a card of three). A sponsored card's "Limited ads" is an ad's line and stays out.
    NSMutableArray<NSString *> *lines = [NSMutableArray array];
    for (UILabel *label in theirs) {
        if (![label.accessibilityIdentifier containsString:@"SponsoredLabel"]) [lines addObject:label.text];
    }
    NSString *lead = lines.firstObject;
    NSString *second = lines.count > 1 ? [[lines subarrayWithRange:NSMakeRange(1, lines.count - 1)] componentsJoinedByString:@" – "] : nil;
    // The wider card has room for up to four lines beside the art.
    NSInteger lineCount = parts.record ? (second.length ? 3 : 4) : (second.length ? 1 : 2);
    if (parts.lead.numberOfLines != lineCount) parts.lead.numberOfLines = lineCount;
    if (![parts.lead.text isEqualToString:lead]) parts.lead.text = lead;
    if (second ? ![parts.second.text isEqualToString:second] : parts.second.text != nil) parts.second.text = second;
    if (parts.lead.superview != card) [card addSubview:parts.lead];
    if (parts.second.superview != card) [card addSubview:parts.second];

    if (parts.record) {
        layoutSleeve(card, parts);
        tintCard(card, cover);
        return YES;
    }
    // Center the lines in the actual space below the art. The native card can be taller than our estimate.
    // A two-line UILabel centers a short line by itself.
    CGFloat top = CGRectGetMaxY(square), available = MAX(0, card.bounds.size.height - top);
    CGFloat x = SGRFocus() ? 0 : kFooterInset, width = MAX(0, card.bounds.size.width - x * 2);
    CGFloat secondHeight = second.length ? ceil(parts.second.font.lineHeight) : 0;
    CGFloat detail = second.length ? secondHeight + kFooterGap : 0;
    CGFloat leadHeight = MIN(MAX(0, available - detail), ceil(parts.lead.font.lineHeight * lineCount));
    if (SGRFocus()) {
        // Keep one-line and two-line captions on the same first baseline. Single-line
        // artist summaries already have the mix name printed on the cover.
        if (!second.length) leadHeight = MIN(leadHeight, ceil([parts.lead sizeThatFits:CGSizeMake(width, CGFLOAT_MAX)].height));
        parts.lead.textColor = second.length ? SGRPrimary() : [UIColor colorWithWhite:0.80 alpha:1];
    }
    CGFloat y = top + (SGRFocus() ? MIN(8, MAX(0, available - leadHeight - detail)) : floor(MAX(0, available - leadHeight - detail) / 2));
    CGRect leadFrame = CGRectMake(x, y, width, leadHeight);
    CGRect secondFrame = CGRectMake(x, CGRectGetMaxY(leadFrame) + kFooterGap, width, secondHeight);
    if (!CGRectEqualToRect(parts.lead.frame, leadFrame)) parts.lead.frame = leadFrame;
    if (!CGRectEqualToRect(parts.second.frame, secondFrame)) parts.second.frame = secondFrame;
    tintCard(card, cover);
    return YES;
}

BOOL SGRHomeInTopPicks(UIView *view) {
    static Class shelf;
    if (!shelf) shelf = NSClassFromString(@"_TtC16Home_CarouselKit29TouchCancellingCollectionView");
    for (UIView *v = view; v; v = v.superview) {
        if (shelf && [v isKindOfClass:shelf]) return objc_getAssociatedObject(((UICollectionView *)v).collectionViewLayout, &kLargeKey) != nil;
    }
    return NO;
}

SGModRow *SGRHomeTopPicksRow(void) {
    return SGWithSymbol(SGSwitchRow(SGL(@"settings.home.top_picks.title", @"Top picks"), SGL(@"settings.home.top_picks.subtitle", @"Home's first shelf above the shortcuts, as large cards in their covers' colors"), SGRKeyHomeTopPicks), @"rectangle.stack");
}

%ctor {
    if (!SGRedesignedUI() || !SGRHomeLook() || !SGEnabled(SGRKeyHomeTopPicks)) return;
    sg_showHeading = SGFlag(SGRKeyHomeTopPicksHeading, SGRFocus());
    %init;
    if (!sg_showHeading) %init(SGRTopPicksHeadingAside);
}
