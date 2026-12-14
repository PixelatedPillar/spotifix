#pragma once
#import <Foundation/Foundation.h>
#import "Core/SGUIMode.h"
#import "SGRLayout.h"

// All screens use the launch choice, even those first visited after editing the setting.
// Capture it alongside the hooks, before any layout passes or settings edits.
static BOOL sgr_focusAtLaunch;
__attribute__((constructor)) static void sgr_captureFocusLayout(void) {
    if (!SGRedesignedUI()) return;
    sgr_focusAtLaunch = [NSUserDefaults.standardUserDefaults integerForKey:SGRKeyHomeLayout] == SGRLayoutFocus;
}

static inline BOOL SGRFocus(void) { return sgr_focusAtLaunch; }
