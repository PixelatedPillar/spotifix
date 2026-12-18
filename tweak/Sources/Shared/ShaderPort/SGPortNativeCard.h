#import <UIKit/UIKit.h>

// MediaPlayer can ask for the same still for both preview and video. Each invocation
// completes on a worker with the image, or nil if cancelled or unable to draw.
typedef void (^SGPortCardImageRequest)(BOOL (^current)(void), void (^reply)(UIImage *));

@interface SGPortNativeCard : NSObject
@property(nonatomic,readonly) UIImage *cover;
// Only built-in designs with a picture have a safe area for animation.
@property(nonatomic,readonly) NSString *motionTheme;
- (instancetype)initWithStyle:(NSDictionary *)style cover:(UIImage *)cover;
- (SGPortCardImageRequest)artworkRequest;
@end
