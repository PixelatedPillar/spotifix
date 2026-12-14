#import <UIKit/UIKit.h>

// Saving a personal key enables lookups. Changes and callbacks run on main.
#define SGFanartKeyDidChange @"spotifyglass.fanart.keyChanged"
NSString *SGFanartKey(void);
BOOL SGFanartConfigured(void);
BOOL SGFanartValidKey(NSString *key);
BOOL SGFanartSaveKey(NSString *key); // nil removes it
void SGFanartLogo(NSString *artistURI, void (^done)(UIImage *image, BOOL definitive));
