#import "SGPageWash.h"
#import "SGAccentWash.h"
#import <QuartzCore/QuartzCore.h>

// A collection background follows its viewport. Nothing is drawn over artwork,
// controls or text, and the original surface remains visible through the fade.
@interface SGPageWash : UIView
@end

@implementation SGPageWash
+ (Class)layerClass { return CAGradientLayer.class; }

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat height = CGRectGetHeight(self.bounds);
    if (height > 0) ((CAGradientLayer *)self.layer).endPoint = CGPointMake(0.5, MIN(0.8, 420 / height));
}
@end

static NSHashTable<UICollectionView *> *pages;
static NSArray *colors;

static void paint(UICollectionView *list) {
    UIView *wash = list.backgroundView;
    if (wash && ![wash isKindOfClass:SGPageWash.class]) return;
    if (!colors) {
        if (wash) list.backgroundView = nil;
        return;
    }
    if (!wash) {
        wash = [[SGPageWash alloc] initWithFrame:list.bounds];
        wash.userInteractionEnabled = NO;
        wash.accessibilityElementsHidden = YES;
        wash.opaque = NO;
        ((CAGradientLayer *)wash.layer).locations = @[@0, @0.24, @0.64, @1];
    }
    CAGradientLayer *layer = (CAGradientLayer *)wash.layer;
    if (![colors isEqualToArray:layer.colors]) layer.colors = colors;
    if (!list.backgroundView) list.backgroundView = wash;
}

// Build one ramp per selection, including accessibility changes. Retained tabs
// and offscreen feeds pick up the new selection without another layout pass.
static void refresh(void) {
    UIColor *top = SGAccentWash(0.14);
    CGFloat alpha = top ? CGColorGetAlpha(top.CGColor) : 0;
    colors = top ? @[(id)top.CGColor, (id)[top colorWithAlphaComponent:alpha * 0.87].CGColor,
                     (id)[top colorWithAlphaComponent:alpha * 0.30].CGColor,
                     (id)[top colorWithAlphaComponent:0].CGColor] : nil;
    for (UICollectionView *list in pages.allObjects) paint(list);
}

void SGApplyPageWash(UIScrollView *scroll) {
    if (![scroll isKindOfClass:UICollectionView.class]) return;
    UICollectionView *list = (UICollectionView *)scroll;
    if (!pages) {
        pages = NSHashTable.weakObjectsHashTable;
        refresh();
        [NSNotificationCenter.defaultCenter addObserverForName:SGAccentWashDidChangeNotification object:nil
            queue:nil usingBlock:^(NSNotification *note) { refresh(); }];
    }
    [pages addObject:list];
    paint(list);
}
