// The home screen icon, picked from the alternate icons the IPA carries: Spotifix's, which
// scripts/pipeline.sh adds from icons/, and any other mod's. iOS keeps the choice, so the row
// reads it back from iOS rather than from the settings.
#import <UIKit/UIKit.h>

@class SGModRow;

// The Appearance card's row, or nil when the IPA carries no alternate icon.
SGModRow *SGAppIconRow(void);

// For Appearance's icon gallery (App/Appearance). Names are Info.plist's, sorted; nil is the app's own icon.
NSArray<NSString *> *SGAppIconNames(void);
NSString *SGAppIconLabel(NSString *name);    // "Rose Gold" for Rose_Gold, "Default" for nil
UIImage *SGAppIconImage(NSString *name);     // the icon's picture from the app's bundle, nil when there is none
NSString *SGAppIconCurrent(void);            // iOS's choice, read back from iOS
void SGAppIconSet(NSString *name, void (^done)(BOOL ok));   // done on main; an alert says why when iOS refuses
