#import <Foundation/Foundation.h>

#define SGKeyLoadAhead @"spotifyglass.loadAhead"
@class SGModRow;
// Defined by Shared's settings composition, not Core.
SGModRow *SGLoadAheadRow(void);

typedef NS_ENUM(NSUInteger, SGOptionalWorkReason) {
    SGOptionalWorkAllowed,
    SGOptionalWorkLowPower,
    SGOptionalWorkHeat,
    SGOptionalWorkNoPath,
    SGOptionalWorkConstrained,
    SGOptionalWorkExpensive,
};

// Pure decision seam: callers/tests supply a coherent snapshot. Foreground lyrics allow expensive
// paths; background advance work and artwork do not. Unknown paths wait for the first update.
SGOptionalWorkReason SGOptionalWorkReasonForInputs(BOOL lowPower, NSProcessInfoThermalState thermal,
                                                  BOOL pathSatisfied, BOOL constrained, BOOL expensive,
                                                  BOOL allowsExpensive);

// Any queue. Only for advance work, never a current-track or visible-page request.
BOOL SGOptionalWorkMayRun(BOOL allowsExpensive);
// Any queue. YES only after the path monitor has reported an unsatisfied path.
BOOL SGOptionalWorkPathKnownUnsatisfied(void);
// Posted on the monitor's own queue when the path changes.
extern NSNotificationName const SGOptionalWorkPathChanged;

// Any queue but the render thread. The path last reported, read in one atomic load; starts the monitor on the first
// ask (all fields NO until it has reported). `constrained` is Low Data Mode; `expensive` is cellular or a hotspot.
typedef struct {
    BOOL known, satisfied, constrained, expensive;
} SGNetworkPath;
SGNetworkPath SGOptionalWorkPath(void);
