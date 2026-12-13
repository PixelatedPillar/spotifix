// The tour goes up the first time Home appears, not at launch: a fresh sideload lands on the login
// screen first, and a tour over that is wrong. A moment after, so Home has drawn under the glass. A
// build that has had its tour and runs a version for the first time shows What's new there instead;
// a fresh install's tour counts as this version's What's new.
//
// Spotifix skips the tour: a fresh install (each sideload of a new build, for this user) starts with the
// redesign (on by default on iOS 26, Core/SGUIMode.m) and SponsorBlock on, stored at launch, and no tour or
// What's new over Home. The Mod page still opens the tour, and each switch stays in Mod Settings.
#import "Core/SGCore.h"
#import "Shared/SponsorBlock/SponsorBlock.h"
#import "Onboarding.h"

static BOOL newVersion(void) {
    return ![[NSUserDefaults.standardUserDefaults stringForKey:SGKeyWhatsNewSeen] isEqualToString:@(SG_VERSION)];
}

%hook _TtC19Home_FunkisPageImpl20FunkisViewController
- (void)viewDidAppear:(BOOL)animated {
    %orig;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.8 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            BOOL fresh = newVersion();
            [NSUserDefaults.standardUserDefaults setObject:@(SG_VERSION) forKey:SGKeyWhatsNewSeen];
            if (!SGFlag(SGKeyOnboardingSeen, NO)) SGShowOnboarding();
            else if (fresh) SGShowWhatsNew();
        });
    });
}
%end

// The tour's picks made for it, once per install: what is unset is set, what was chosen is kept.
static void chooseForTheTour(void) {
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    if (SGRedesignAvailable() && ![defaults objectForKey:SGKeyRedesign]) SGSetEnabled(SGKeyRedesign, YES);
    // SponsorBlock reads its switch each time it looks at an episode, so storing it is enough.
    if (![defaults objectForKey:SGKeySponsorBlock]) SGSetEnabled(SGKeySponsorBlock, YES);
    SGSetEnabled(SGKeyOnboardingSeen, YES);
    [defaults setObject:@(SG_VERSION) forKey:SGKeyWhatsNewSeen];
}

%ctor {
    if (!SGFlag(SGKeyOnboardingSeen, NO)) chooseForTheTour();
    SGCheckEnvironmentOnce();
    // Spotifix never puts the welcome or What's new over Home, on a fresh install or after an update: each
    // sideload of a new build would show it again. Both still open from Mod Settings.
    if (newVersion()) [NSUserDefaults.standardUserDefaults setObject:@(SG_VERSION) forKey:SGKeyWhatsNewSeen];
    if (SGFlag(SGKeyOnboardingSeen, NO)) return;
    %init;
    SGRequireClasses(@[@"_TtC19Home_FunkisPageImpl20FunkisViewController"]);
}
