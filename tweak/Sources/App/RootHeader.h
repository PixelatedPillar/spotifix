// The head of Spotifix settings' main page: the word Spotifix set wide (Core/SGBrand.h), one plain sentence saying
// whether the DJ and AutoMix are on, and the DJ's mirror ball (Shared/MixDJ/MixDJBadge.h) hanging at the trailing side
// from the header's top edge on its string. While the DJ or AutoMix is on the ball is lit and throws its light across
// the header (Core/SGBrandLight.h), never on the words; with both off the ball is unlit and there is no light, so the
// light says something is live.
//
// It is the page's banner (SGModPage.banner): the page spans it across the table and sizes it by -sizeThatFits:, so
// it grows with Dynamic Type (the sentence is one line at the standard sizes and wraps under the word at the larger
// ones, and at the accessibility sizes under the ball too).
// VoiceOver reads it as one heading: "Spotifix. The DJ and AutoMix are on." Main thread.
#import <UIKit/UIKit.h>

@interface SGRootHeader : UIView
// Reads the DJ's and AutoMix's switches again, and shows what changed. The first of the two turned on while the
// header is on screen lights the ball and sweeps the light out from it once; nothing else moves. The header reads them
// by itself as it comes on screen and whenever the DJ says something changed; the page asks with each tick, which is
// how AutoMix's switch reaches it.
- (void)refresh;
@end
