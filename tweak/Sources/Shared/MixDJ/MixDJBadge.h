// The DJ's own glyph: a disco ball hanging from its string, as a template image (it takes the tint of wherever it
// sits). An SF Symbol would not do: headphones, the one it had, is also what the audio output button beside it on the
// player shows, and there is no disco ball among them. A sparkle shines at its top right while the DJ is on. Main
// thread.
#import <UIKit/UIKit.h>

// `height` in points; the glyph is a fifth wider, for the sparkle.
UIImage *SGMixDJBadge(BOOL on, CGFloat height);

// The ball in its own colors, for a header of 36pt and up (the root page's, the DJ sheet's, the tour's): the same
// ball on its string with its facets drawn: rows of small tiles following the sphere, a band of them lit in
// Core/SGBrand's mirror and lilac where the light falls, a spot-colored sparkle at the top right. Unlit (the DJ
// off) it is the same ball in grays with no sparkle. An image to show as it is, never a template. `height` in
// points, string included; the image is a fifth wider, for the sparkle, like the badge.
UIImage *SGMixDJBall(BOOL lit, CGFloat height);
