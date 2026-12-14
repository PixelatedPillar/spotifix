// The Focus layout's tab row (Redesigned/Kit/SGRFocus.h): a flat dark bar as wide as Spotify's own, each tab its glyph
// over its name, the tab it is on white and filled and the rest dimmed. It stands in the system bar TabBar.x keeps, in
// the place of UIKit's own views, and draws that bar's items: their glyphs, names and selection are TabBar.x's, so the
// order, the hidden tabs, the tabs of the mod's own, Apple symbols and Icons only all carry over. A tap picks an item
// the way a tap on UIKit's button does, through the bar's delegate.
#import <UIKit/UIKit.h>

// Spotify's own row, 49 pt; the bar's safe area is under it.
extern const CGFloat SGRFocusTabRowHeightPt;

@interface SGRFocusTabRow : UIView
// Enable the two shortcut menus only on the unmodified Home/Search/Library/Create row.
@property (nonatomic) BOOL shortcuts;
// Fills `bar` and draws its items, the selected one lit. Hides whatever else `bar` holds, as UIKit lays its own views
// out again on every pass. Safe on every layout.
- (void)layoutForBar:(UITabBar *)bar;
// The tab at `point` in the row's coordinates, excluding side margins and the bottom safe area.
- (UITabBarItem *)itemAt:(CGPoint)point;
@end
