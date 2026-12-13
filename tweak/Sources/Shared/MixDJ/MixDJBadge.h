#import <UIKit/UIKit.h>

// Headphones around a vinyl record, with a glint while the DJ is on. Both images are drawn on the
// main thread at the requested height and round(height * 1.2) wide. No external artwork is needed.

// Single-color template for the player, menus, notices and settings tiles.
UIImage *SGMixDJBadge(BOOL on, CGFloat height);

// Original-color header artwork, in muted silver when off. Keeps the original entry point for callers.
UIImage *SGMixDJBall(BOOL lit, CGFloat height);
