#import "SGPrefs.h"

// The switch remembers permission to simplify visuals. Only iOS decides when
// the temporary mode is active. Never write over individual style preferences.
#define SGKeyOptimizeLowPower @"spotifyglass.optimizeLowPower"
#define SGOptimizedModeDidChange @"spotifyglass.optimizedModeChanged"

static inline BOOL SGOptimizedModeActive(void) {
    return SGFlag(SGKeyOptimizeLowPower, NO) && NSProcessInfo.processInfo.lowPowerModeEnabled;
}
