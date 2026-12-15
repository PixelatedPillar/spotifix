// Adapted from SpyGdev/Clover for Spotifix on 2026-12-15. GPL-3.0, see README.md.
// Spotifix links Clover directly. Install the view hooks once, on first use.
#import "SGCloverHost.h"
#import "Redesigned/Kit/SGRField.h"
#import "Redesigned/Player/Player.h"

BOOL ShaderHostHook(Class cls, SEL selector, IMP replacement, IMP *previous) {
    Method method = cls ? class_getInstanceMethod(cls, selector) : NULL;
    if (!method) return NO;
    *previous = method_getImplementation(method);
    class_replaceMethod(cls, selector, replacement, method_getTypeEncoding(method));
    return YES;
}

static Ivar typedIvar(id object, const char *name, const char *type) {
    Ivar ivar = class_getInstanceVariable(object_getClass(object), name);
    const char *actual = ivar ? ivar_getTypeEncoding(ivar) : NULL;
    return actual && strncmp(actual, type, strlen(type)) == 0 ? ivar : NULL;
}

id ShaderHostObject(id object, const char *name) {
    Ivar ivar = typedIvar(object, name, "@");
    return ivar ? object_getIvar(object, ivar) : nil;
}

NSInteger ShaderHostInteger(id object, const char *name, NSInteger fallback) {
    Ivar ivar = typedIvar(object, name, @encode(NSInteger));
    if (!ivar) return fallback;
    NSInteger value;
    memcpy(&value, (const char *)(__bridge const void *)object + ivar_getOffset(ivar), sizeof(value));
    return value;
}

CGFloat ShaderHostFloat(id object, const char *name, CGFloat fallback) {
    Ivar ivar = typedIvar(object, name, @encode(CGFloat));
    if (!ivar) return fallback;
    CGFloat value;
    memcpy(&value, (const char *)(__bridge const void *)object + ivar_getOffset(ivar), sizeof(value));
    return value;
}

BOOL ShaderHostBool(id object, const char *name) {
    Ivar ivar = typedIvar(object, name, @encode(BOOL));
    return ivar && *((const BOOL *)((const char *)(__bridge const void *)object + ivar_getOffset(ivar)));
}


static void activate(void) {
    if (!SGShaderPortOn()) return;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        ShaderHostInstallPlayer();
        ShaderHostInstallLyrics();
        ShaderHostRefreshFeed();
        ShaderHostInstallLockScreen();
        if (SGRedesignedUI()) [SGRPlayerField() setNeedsLayout];
    });
}

__attribute__((constructor)) static void installClover(void) {
    dispatch_async(dispatch_get_main_queue(), ^{
        [NSNotificationCenter.defaultCenter addObserverForName:SGShaderPortDidChangeNotification
            object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) { activate(); }];
        activate();
    });
}
