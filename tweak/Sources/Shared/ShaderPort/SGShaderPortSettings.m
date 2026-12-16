// Adapted from SpyGdev/Clover for Spotifix on 2026-12-15. GPL-3.0, see README.md.
// Spotifix settings for SpyGdev’s Clover shader library.
#import "SGShaderPort.h"
#import "Core/SGCore.h"
#import "Settings/SGModPage.h"

static NSString *spotTitle(SGShaderPortSpot spot) {
    switch (spot) {
        case SGShaderPortSpotPlayer: return SGL(@"settings.player.title", @"Player");
        case SGShaderPortSpotLyrics: return SGL(@"settings.clover.full_lyrics", @"Full-screen lyrics");
        case SGShaderPortSpotLockScreen: return SGL(@"settings.clover.lock_screen", @"Lock Screen");
        case SGShaderPortSpotTabBar: return SGL(@"settings.clover.tab_bar", @"Tab bar");
    }
}

@interface SGSceneParameters : SGModPage
@end

@implementation SGSceneParameters
- (void)sceneChanged:(NSNotification *)note { [self refreshVisibility]; }
@end

static UIViewController *parameters(SGShaderPortSpot spot) {
    SGPortShader *shader = SGShaderPortPick(spot);
    NSMutableArray *rows = [NSMutableArray array];
    if (shader.usesSceneVideo) {
        [rows addObject:SGActionRow(SGL(@"settings.clover.video", @"Choose scene video"),
            SGL(@"settings.clover.video_hint", @"Loop a silent clip from Files, up to 30 seconds. It stays on this device."),
            ^{ SGPortChooseSceneVideo(shader); })];
        SGModRow *remove = SGActionRow(SGL(@"settings.clover.video_remove", @"Remove scene video"), nil, ^{
            SGPortRemoveSceneVideo(shader);
        });
        remove.visible = ^BOOL { return SGPortSceneVideoURL(shader) != nil; };
        [rows addObject:remove];
    }
    for (SGPortShaderParam *p in shader.params) {
        void (^change)(double) = ^(double value) {
            if (p.value == (float)value) return;
            p.value = value;
            [NSUserDefaults.standardUserDefaults setDouble:value forKey:p.preference];
        };
        SGModRow *row = nil;
        if (p.color) {
            row = SGStatActionRow(p.label, nil, ^{ return [NSString stringWithFormat:@"#%06X",(unsigned)p.value]; }, ^{
                SGPickColor(p.label,p.value,^(NSInteger rgb) { change(rgb); });
            });
            row.swatch = ^{ return SGColorRGB(p.value); };
        } else if (p.toggle || p.options.count) {
            NSArray *choices = p.toggle ? @[SGL(@"common.off", @"Off"),SGL(@"common.on", @"On")] : p.options;
            row = SGMenuRow(p.label,choices,^{
                return choices[MIN((NSUInteger)MAX(0,p.value),choices.count-1)];
            },^(NSInteger index) { change(index); });
        } else if (p.maximum > p.minimum && p.step > 0) {
            row = SGSliderRow(p.label,nil,p.minimum,p.maximum,p.step,^{ return (double)p.value; },change,
                ^(double value) { return [NSString stringWithFormat:@"%.4g",value]; });
        }
        if (row) [rows addObject:row];
    }
    if (rows.count) {
        [rows addObject:SGActionRow(SGL(@"settings.clover.reset", @"Reset to defaults"),nil,^{
            for (SGPortShaderParam *p in shader.params) {
                [NSUserDefaults.standardUserDefaults removeObjectForKey:p.preference];
                p.value = p.initial;
            }
        })];
    }
    NSString *title = shader.name ?: spotTitle(spot);
    NSString *intro = rows.count ? nil : SGL(@"settings.clover.adjust_hint", @"Select a shader with adjustable parameters first.");
    NSArray *sections = rows.count ? @[SGSection(nil,rows)] : @[];
    SGModPage *page = [[SGSceneParameters alloc] initWithTitle:title intro:intro sections:sections footer:nil];
    if (shader.usesSceneVideo)
        [NSNotificationCenter.defaultCenter addObserver:page selector:@selector(sceneChanged:) name:SGPortSceneVideoChanged object:shader];
    return page;
}

static NSString *failureHint(SGPortShader *shader) {
    if (!shader.canRetry) return shader.problem;
    NSString *reason = [shader.problem componentsSeparatedByCharactersInSet:NSCharacterSet.newlineCharacterSet].firstObject;
    return [NSString stringWithFormat:@"%@\n%@", reason, SGL(@"settings.clover.retry", @"Tap to retry.")];
}

// Preparation can finish after the table has drawn the checkmark.
@interface SGCloverPicker : SGModPage
@property (nonatomic, strong) NSMapTable<SGPortShader *, SGModRow *> *effectRows;
@end
@implementation SGCloverPicker
- (void)powerChanged:(NSNotification *)note {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (self.viewIfLoaded.window) [self refreshVisibility];
    });
}

- (void)renderFailed:(NSNotification *)note {
    SGModRow *row = [self.effectRows objectForKey:note.object];
    if (!row) return;
    row.subtitle = failureHint(note.object);
    if (!self.viewIfLoaded.window) return;
    [self refreshVisibility];
    [self.tableView reloadData];
}
@end

static NSString *collectionTitle(NSString *folder) {
    if ([folder isEqual:@"Sci-Fi"]) return SGL(@"settings.clover.scifi", @"Sci-Fi");
    if ([folder isEqual:@"After Dark"]) return SGL(@"settings.clover.after_dark", @"After Dark");
    if ([folder isEqual:@"Drama & Suspense"]) return SGL(@"settings.clover.drama", @"Drama & Suspense");
    if ([folder isEqual:@"Animation"]) return SGL(@"settings.clover.animation", @"Animation");
    return folder;
}

static UIViewController *pickPage(SGShaderPortSpot spot) {
    // SGModPage's readValues updates value labels, not checked accessories.
    __block __weak SGModPage *picker;
    void (^select)(SGPortShader *) = ^(SGPortShader *shader) {
        SGShaderPortPrepare(spot, SGShaderPortOn() ? shader : nil);
        SGShaderPortSetPick(spot, shader.identifier);
        [UIView performWithoutAnimation:^{ [picker refreshVisibility]; [picker.tableView reloadData]; }];
    };
    NSMutableArray<SGModRow *> *rows = [NSMutableArray array];
    SGModRow *paused = SGActionRow(SGL(@"settings.clover.paused", @"Clover is paused"),
        SGL(@"settings.clover.resume", @"Effects resume when Low Power Mode is off and your device is cool."), nil);
    paused.visible = ^BOOL { return SGCloverPaused(); };
    [rows addObject:paused];
    SGModRow *off = SGActionRow(SGL(@"common.off", @"Off"), nil, ^{
        select(nil);
    });
    off.checked = ^{
        return [SGShaderPortPickIdentifier(spot) isEqualToString:@"off"];
    };
    [rows addObject:off];
    NSMapTable *effectRows = [NSMapTable strongToStrongObjectsMapTable];
    NSMutableDictionary<NSString *, NSMutableArray *> *groups = [NSMutableDictionary dictionary];
    NSMutableArray *imports = [NSMutableArray array];
    for (SGPortShader *shader in SGShaderPortLibrary()) {
        if (shader.spot != spot) continue;
        BOOL builtin = [shader.identifier hasPrefix:@"builtin:"];
        NSString *subtitle = [shader.name isEqual:shader.film] ? nil : shader.film;
        if (builtin) subtitle = SGL(@"settings.clover.included", @"Included with Clover");
        else if (shader.lockStyle) subtitle = SGL(@"settings.clover.card", @"Synced lyrics card");
        SGModRow *row = SGActionRow(shader.name, shader.problem ? failureHint(shader) : subtitle, nil);
        __weak SGModRow *weakRow = row;
        row.action = ^{
            if (shader.canRetry) {
                shader.problem = nil;
                shader.canRetry = NO;
                weakRow.subtitle = subtitle;
            }
            select(shader);
        };
        row.checked = ^BOOL {
            return !shader.problem && [SGShaderPortPickIdentifier(spot) isEqualToString:shader.identifier];
        };
        if (shader.problem && !shader.canRetry) { row.color = UIColor.secondaryLabelColor; row.action = nil; }
        [effectRows setObject:row forKey:shader];
        if (spot != SGShaderPortSpotPlayer || builtin) [rows addObject:row];
        else if (!shader.collection.length) [imports addObject:row];
        else {
            if (!groups[shader.collection]) groups[shader.collection] = [NSMutableArray array];
            [groups[shader.collection] addObject:row];
        }
    }
    NSMutableArray<SGModSection *> *sections = [NSMutableArray arrayWithObject:SGSection(nil, rows)];
    if (spot == SGShaderPortSpotLockScreen) {
        SGModRow *web = SGBlockSwitchRow(SGL(@"settings.clover.web_layout", @"Use original design"), nil, ^BOOL{
            return SGPortUsesWebLayout(SGShaderPortPick(spot));
        }, ^(BOOL on) {
            NSString *key = SGShaderPortPick(spot).webLayoutPreference;
            if (!key.length) return;
            SGSetEnabled(key, on);
            [NSNotificationCenter.defaultCenter postNotificationName:SGShaderPortDidChangeNotification object:@(SGShaderPortSpotLockScreen)];
        });
        web.visible = ^BOOL { return SGShaderPortPick(spot).webLayoutPreference.length > 0; };
        [sections addObject:SGNotedSection(nil, @[web], SGL(@"settings.clover.web_layout_note",
            @"Clover uses a simplified native layout by default. Showing the imported design with WebKit can use more battery."))];
    } else {
        SGModRow *adjust = SGPageRow(SGL(@"settings.clover.adjust", @"Adjust effect"), ^{ return parameters(spot); });
        adjust.value = ^{ return SGShaderPortPickName(spot); };
        adjust.visible = ^BOOL { return SGShaderPortPick(spot).params.count > 0; };
        [sections addObject:SGSection(nil, @[adjust])];
    }
    for (NSString *folder in [groups.allKeys sortedArrayUsingSelector:@selector(localizedStandardCompare:)])
        [sections addObject:SGSection(collectionTitle(folder), groups[folder])];
    if (imports.count) [sections addObject:SGSection(SGL(@"settings.clover.imported", @"Imported"), imports)];
    NSString *footer = spot == SGShaderPortSpotLockScreen
        ? SGL(@"settings.clover.lock_note", @"Keep Spotify open while the clip is prepared. Choose Off to use your usual Lock Screen artwork.")
        : SGL(@"settings.clover.background", @"Choose Off to use your usual background.");
    SGCloverPicker *page = [[SGCloverPicker alloc] initWithTitle:spotTitle(spot) intro:nil sections:sections footer:footer];
    page.effectRows = effectRows;
    [NSNotificationCenter.defaultCenter addObserver:page selector:@selector(renderFailed:) name:SGShaderPortRenderFailedNotification object:nil];
    for (NSString *name in @[NSProcessInfoPowerStateDidChangeNotification, NSProcessInfoThermalStateDidChangeNotification])
        [NSNotificationCenter.defaultCenter addObserver:page selector:@selector(powerChanged:) name:name object:nil];
    picker = page;
    return page;
}

static SGModRow *pickRow(SGShaderPortSpot spot, NSString *symbol, UIColor *tint) {
    SGModRow *row = SGPageRow(spotTitle(spot), ^{ return pickPage(spot); });
    row.symbol = symbol;
    row.tint = tint;
    row.value = ^NSString *{
        NSString *status = spot == SGShaderPortSpotLockScreen && SGShaderPortOn() ? SGShaderPortPick(spot).clipStatus : nil;
        return status ?: SGShaderPortPickName(spot);
    };
    row.waitsOn = SGKeyShaderPort;
    return row;
}

UIViewController *SGCloverSettingsPage(void) {
    SGModRow *toggle = SGOptionRow(SGL(@"settings.clover.name", @"Clover"), SGL(@"settings.clover.subtitle", @"Choose animated effects for your music."), SGKeyShaderPort);
    toggle.changed = ^(BOOL on) {
        BOOL warm = on && SGRedesignedUI() && !SGCloverPaused();
        SGShaderPortPrepare(SGShaderPortSpotPlayer, warm ? SGShaderPortPick(SGShaderPortSpotPlayer) : nil);
        SGShaderPortPrepare(SGShaderPortSpotLyrics, warm ? SGShaderPortPick(SGShaderPortSpotLyrics) : nil);
        SGShaderPortChanged();
    };
    toggle.symbol = @"suit.club.fill";
    toggle.tint = UIColor.systemTealColor;
    NSMutableArray *sections = [NSMutableArray arrayWithObject:SGNotedSection(nil, @[toggle],
        SGL(@"settings.clover.power", @"Low Power Mode pauses Clover. Turning Clover off keeps your choices."))];
    NSMutableArray *rows = [NSMutableArray array];
    if (SGRedesignedUI()) {
        [rows addObject:pickRow(SGShaderPortSpotPlayer, @"play.fill", UIColor.systemIndigoColor)];
        [rows addObject:pickRow(SGShaderPortSpotLyrics, @"quote.bubble.fill", UIColor.systemPinkColor)];
    }
    NSString *note = SGRedesignedUI() ? SGL(@"settings.clover.try_prism", @"Choose a scene in Player, then tap the artwork during playback to interact.")
        : SGL(@"settings.clover.requires_ui", @"Turn on Redesigned UI and restart Spotify to use player and lyrics effects.");
    if (@available(iOS 26.0, *)) {
        [rows addObject:pickRow(SGShaderPortSpotLockScreen, @"lock.fill", UIColor.systemBlueColor)];
    } else {
        note = [note stringByAppendingFormat:@" %@", SGL(@"settings.clover.requires_ios", @"Lock Screen effects require iOS 26.")];
    }
    if (rows.count) [sections addObject:SGNotedSection(SGL(@"settings.clover.effects", @"Effects"), rows, note)];
    else sections[0] = SGNotedSection(nil, @[toggle], note);

    SGModRow *add = SGActionRow(SGL(@"settings.clover.import", @"Import from Files"), SGL(@"settings.clover.formats", @"Workshop JSON, Metal or a WGSL draft ZIP"), ^{
        SGShaderPortImport();
    });
    add.symbol = @"square.and.arrow.down.fill";
    add.tint = UIColor.systemTealColor;
    SGModRow *refresh = SGActionRow(SGL(@"settings.clover.reload", @"Reload library"), nil, ^{ SGShaderPortReloadLibrary(); });
    refresh.symbol = @"arrow.clockwise";
    refresh.tint = UIColor.systemGrayColor;
    [sections addObject:SGNotedSection(SGL(@"settings.library.title", @"Library"), @[add, refresh],
        SGL(@"settings.clover.trust", @"Only import effects you trust. Files are compiled on this device."))];
    SGModPage *page = [[SGModPage alloc] initWithTitle:SGL(@"settings.clover.name", @"Clover") intro:nil sections:sections footer:nil];
    page.tiles = YES;
    return page;
}
