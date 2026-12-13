// The light the mirror ball throws: a scatter of about a dozen small soft-cornered spots, fanned out from where the
// ball is. A lit ball throws light and nothing else does: it shows only while the ball beside it is lit, so the
// ornament says something; off, the view draws nothing. See Core/SGBrand.h for the rules it goes with. The root
// page's header (App/RootHeader.m) is its one user: the ball there has open black round it for the light to land on,
// which a ball at the leading side with words beside and under it has not.
//
// It takes no touches and is hidden from VoiceOver. Its spots keep their places between layouts (a fixed seed), and
// nothing in it loops: the spots sweep out from the ball once and hold still. Main thread.
#import <UIKit/UIKit.h>

@interface SGBrandLightView : UIView
// The ball's center in this view's coordinates: the spots fan out from it, denser near it, across the view's bounds.
// None falls within 28pt of it (the ball is there), above it (its string and sparkle are there) or outside the
// bounds. The bright ones keep to the ball's side of the view, 45% of the width round the ball: with the ball at the
// trailing side, as on the root page, only the two faintest reach the leading 55%, where the words are. A view too
// small for a spot shows fewer.
@property (nonatomic) CGPoint source;
// Where the words are, in this view's coordinates (NSValues of CGRect; nil, the default, for none). A spot that would
// come within 4pt of one is not shown; the others keep their places. With fewer than four left, for the words or for
// want of room, none is shown: one or two beside the ball read as specks, and the lit ball says the same alone.
@property (nonatomic, copy) NSArray<NSValue *> *quiet;
// Whether something is live. Turning it on with `animated` sweeps the spots out from the ball once (0.6 s, each
// fading in along its ray a moment after the last); off, they fade (0.25 s). With Reduce Motion both are a plain
// 0.2 s fade. Without `animated` the change is immediate. Turned on with `animated` before the view is in a window
// and has a size, the sweep waits and runs once it does.
- (void)setLive:(BOOL)live animated:(BOOL)animated;
@property (nonatomic, readonly, getter=isLive) BOOL live;
@end
