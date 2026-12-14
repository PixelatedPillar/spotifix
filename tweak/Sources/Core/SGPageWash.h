#pragma once
#import <UIKit/UIKit.h>

// Main thread, on layout of a known page's collection. The wash stays behind
// scrolling cells and leaves any background view supplied by Spotify alone.
void SGApplyPageWash(UIScrollView *list);
