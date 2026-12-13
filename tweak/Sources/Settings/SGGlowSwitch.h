// A switch that glows: a capsule whose rim is a slowly circling rainbow with a soft glow of the same
// colors, full when on and softer when off, to invite the tap. A white knob slides on a spring.
// For a switch that changes the whole app (SGModRow.glows). No row asks for it now: Spotifix's pages keep one
// ornament, the mirror ball (Core/SGBrand.h), so Redesigned UI, which it was drawn for, has a UISwitch like the rest.
//
// It answers isOn and sends UIControlEventValueChanged the way a UISwitch does, so a page treats both
// alike. The rim stops circling under Reduce Motion, and the glow is left out under Reduce Transparency.
// Threading: main thread only.
#import <UIKit/UIKit.h>

@interface SGGlowSwitch : UIControl
@property (nonatomic, getter=isOn) BOOL on;
- (void)setOn:(BOOL)on animated:(BOOL)animated;
@end
