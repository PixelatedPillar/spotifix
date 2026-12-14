#pragma once
#import "Core/SGPrefs.h"
#import "SGRFocus.h"
#import "SGRRefinements.h"

// Preserve the legacy switch, including an explicit Off, when no style has been chosen.
static inline SGRPlayerAddStyle SGRPreferredAddStyle(void) {
    NSInteger stored = SGInt(SGRKeyPlayerAddStyle, -1);
    if (stored == -1 && SGRFocus() && ![NSUserDefaults.standardUserDefaults objectForKey:SGRKeyPlayerStarAdd]
        && !SGHidden(SGKeyStock)) return SGRPlayerAddStyleHeart;
    return SGRPlayerAddStyleFrom(stored, SGHidden(SGRKeyPlayerStarAdd));
}
