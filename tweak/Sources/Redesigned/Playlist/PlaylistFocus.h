#pragma once
#import "Redesigned/Kit/SGRFocus.h"
#import "Redesigned/Kit/SGRHeaderInfo.h"

// Resolve the existing cover setting first so old, explicitly configured full-screen
// covers survive the split into album and playlist preferences. Focus only changes
// the initial choice, leaving the other layouts' defaults untouched.
static inline BOOL SGRPlaylistFullCover(void) {
    BOOL full = SGRPageFullCover(SGRKeyPlaylistFullCover);
    if (SGRFocus() && UIDevice.currentDevice.userInterfaceIdiom == UIUserInterfaceIdiomPhone &&
        ![NSUserDefaults.standardUserDefaults objectForKey:SGRKeyPlaylistFullCover]) return NO;
    return full;
}
