// Adapted from SpyGdev/Clover for Spotifix on 2026-12-15. GPL-3.0, see README.md.
#import "SGCloverHost.h"
#import "Redesigned/Kit/SGRField.h"
#import "Redesigned/Kit/SGRBridges.h"
#import "Redesigned/Kit/SGRAccent.h"
#import "Redesigned/Player/Player.h"
#import "Redesigned/Player/SGRSpectrum.h"

static void (*fieldLayout)(UIView *, SEL);
static void (*overlayMove)(UIView *, SEL);
static void (*fullLayout)(UIView *, SEL);
static void (*landscapeLayout)(UIViewController *, SEL);
static Class overlayClass, fullscreenClass, landscapeClass;
static NSMapTable<UIView *, UIView *> *landscapeCovers;
static void (*coverLayout)(UIView *, SEL);
static __weak UICollectionView *maskedList;
static CALayer *listMask;
static NSHashTable<UIView *> *disabledCells;
static NSHashTable<UITapGestureRecognizer *> *disabledTaps;
static BOOL restoreSelection;
static NSMapTable<UIView *, CALayer *> *coverMasks;
static NSMapTable<UIView *, UIView *> *fieldOwners;
static char fieldMasksKey;
static NSHashTable<UIView *> *videoOwners;

BOOL ShaderHostOffscreen(UIView *field) {
    return [field isKindOfClass:SGRArtworkField.class] && ((SGRArtworkField *)field).offscreen;
}

BOOL ShaderHostClosing(UIView *field) {
    return field && field == SGRPlayerField() && SGRPlayerClosePending();
}

// Only the artwork plane belongs to us. Keep the host's motion and spectrum
// sources available to shaders, without drawing their original effects too.
static void reconcileField(UIView *field) {
    NSMapTable<CALayer *, CALayer *> *masks = objc_getAssociatedObject(field, &fieldMasksKey);
    SGRFieldShaderMode mode = SGRFieldShaderOff;
    for (UIView *owner in fieldOwners) {
        if ([fieldOwners objectForKey:owner] != field) continue;
        mode = [videoOwners containsObject:owner] ? SGRFieldShaderWithVideo : SGRFieldShaderOpaque;
        if (mode == SGRFieldShaderWithVideo) break;
    }
    ((SGRArtworkField *)field).shaderMode = mode;
    BOOL active = mode != SGRFieldShaderOff;
    for (CALayer *layer in masks.keyEnumerator.allObjects) {
        CALayer *mask = [masks objectForKey:layer];
        if (active && layer.superlayer == field.layer && layer.mask == mask) continue;
        if (layer.mask == mask) layer.mask = nil;
        [masks removeObjectForKey:layer];
    }
    if (!active) return;
    if (!masks) {
        masks = [NSMapTable weakToStrongObjectsMapTable];
        objc_setAssociatedObject(field, &fieldMasksKey, masks, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    // The companion's player and lyric backdrop use z=1 and z=2 respectively.
    for (CALayer *layer in field.layer.sublayers) {
        if (layer.zPosition > 0 || layer.mask) continue;
        CALayer *mask = [CALayer layer];
        [masks setObject:mask forKey:layer];
        layer.mask = mask;
    }
}

void ShaderHostOwnField(UIView *shader, UIView *field, BOOL usesVideo) {
    UIView *old = [fieldOwners objectForKey:shader];
    if (field && ![field isKindOfClass:SGRArtworkField.class]) field = nil;
    if (old == field) return;
    [videoOwners removeObject:shader];
    if (field && usesVideo) [videoOwners addObject:shader];
    [fieldOwners removeObjectForKey:shader];
    if (old) reconcileField(old);
    if (field) {
        [fieldOwners setObject:field forKey:shader];
        reconcileField(field);
    }
}

void SGRShaderAudio(BOOL need, BOOL detailed) {
    // The cinema effects use the regular bands. Only request a waveform,
    // extra bins and pitch analysis when a shader consumes them.
    static NSUInteger detailedReaders;
    if (detailed) {
        if (need) {
            if (detailedReaders++ == 0) SGRSpectrumShaderEnabled(1);
        } else if (detailedReaders && --detailedReaders == 0) {
            SGRSpectrumShaderEnabled(0);
        }
    }
    SGRPlayerNeedSpectrum(need);
}

CGRect SGRShaderCover(UIView *view) {
    UIView *field = view.superview;
    if (field == SGRPlayerField()) return SGRPlayerCoverFrameIn(view);
    UIView *cover = [landscapeCovers objectForKey:field];
    return cover ? [view convertRect:cover.bounds fromView:cover] : CGRectNull;
}

static UIImage *artwork(NSString *track, NSString **identity) {
    NSString *owner = nil;
    UIImage *image = SGRNowPlayingArtwork(&owner, identity);
    return track && [track isEqualToString:owner] ? image : nil;
}

UIImage *SGRShaderArtworkForURI(NSString *uri) { return artwork(uri, NULL); }

static UIViewController *controllerOf(UIView *view) {
    for (UIResponder *next = view.nextResponder; next; next = next.nextResponder) {
        if ([next isKindOfClass:UIViewController.class]) return (UIViewController *)next;
    }
    return nil;
}

UIView *SGRShaderLyricsCanvas(UIView *page) {
    for (UIView *view = page.superview; view; view = view.superview) {
        if (fullscreenClass && [view isKindOfClass:fullscreenClass]) return view;
        if (overlayClass && [view isKindOfClass:overlayClass]) return SGRPlayerField();
    }
    UIViewController *controller = controllerOf(page);
    return landscapeClass && [controller isKindOfClass:landscapeClass] ? ShaderHostObject(controller, "_field") : nil;
}

BOOL ShaderHostIsFullLyrics(UIView *page) {
    for (UIView *view = page.superview; view; view = view.superview) {
        if (fullscreenClass && [view isKindOfClass:fullscreenClass]) return YES;
        if (overlayClass && [view isKindOfClass:overlayClass]) return SGRPlayerLyricsOpen();
    }
    return landscapeClass && [controllerOf(page) isKindOfClass:landscapeClass];
}

static void maskCover(UIView *view, BOOL hide) {
    CALayer *mask = [coverMasks objectForKey:view];
    if (!hide) {
        if (mask && view.layer.mask == mask) view.layer.mask = nil;
        [coverMasks removeObjectForKey:view];
    } else if (!view.layer.mask) {
        mask = [CALayer layer];
        [coverMasks setObject:mask forKey:view];
        view.layer.mask = mask;
    }
}

static void restoreCarousel(void) {
    UICollectionView *list = maskedList;
    maskedList = nil;
    if (listMask && list.layer.mask == listMask) list.layer.mask = nil;
    listMask = nil;
    if (restoreSelection) list.allowsSelection = YES;
    restoreSelection = NO;
    for (UIView *cell in disabledCells) cell.userInteractionEnabled = YES;
    for (UITapGestureRecognizer *tap in disabledTaps) tap.enabled = YES;
    [disabledCells removeAllObjects];
    [disabledTaps removeAllObjects];
    for (UIView *view in coverMasks.keyEnumerator.allObjects)
        if ([view isKindOfClass:UICollectionViewCell.class]) maskCover(view, NO);
}

// Keep the scroll view's pan recognizer and Clover's window taps alive. An
// empty layer mask alone does not remove Spotify's artwork from hit testing.
static void suppressCell(UICollectionView *list, UIView *cell) {
    if (!list.layer.mask) {
        listMask = [CALayer layer];
        list.layer.mask = listMask;
    }
    // The host may already own the list mask during a motion transition.
    maskCover(cell, YES);
    if (cell.userInteractionEnabled) {
        [disabledCells addObject:cell];
        cell.userInteractionEnabled = NO;
    }
    if (list.allowsSelection) {
        restoreSelection = YES;
        list.allowsSelection = NO;
    }
    for (UIGestureRecognizer *gesture in list.gestureRecognizers) {
        if (gesture.enabled && [gesture isKindOfClass:UITapGestureRecognizer.class]) {
            [disabledTaps addObject:(UITapGestureRecognizer *)gesture];
            gesture.enabled = NO;
        }
    }
}

static void updateCovers(UIView *field) {
    BOOL hide = SGShaderPortReplacesCover(field);
    UIView *landscapeCover = [landscapeCovers objectForKey:field];
    if (landscapeCover) {
        maskCover(landscapeCover, hide);
        return;
    }
    if (field != SGRPlayerField()) return;
    if (!hide) { restoreCarousel(); return; }
    UICollectionView *list = (id)SGRPlayerCoverList();
    // The host can't find the centered tilt view midway through paging.
    if (![list isKindOfClass:UICollectionView.class]) return;
    if (list != maskedList) {
        restoreCarousel();
        maskedList = list;
    }
    Class cellClass = NSClassFromString(@"_TtC28NowPlaying_ContentLayersImpl16CoverArtCellImpl");
    UIView *cover = SGRPlayerShowingCover();
    for (UIView *cell in list.visibleCells)
        if ([cell isKindOfClass:cellClass] || [cover isDescendantOfView:cell]) suppressCell(list, cell);
}

// Paging can lay out a new artwork cell without laying out the field.
static void layoutCover(UIView *cell, SEL cmd) {
    coverLayout(cell, cmd);
    UIView *field = SGRPlayerField();
    if (!field || !SGShaderPortReplacesCover(field)) return;
    UICollectionView *list = maskedList;
    if (list && [cell isDescendantOfView:list]) { suppressCell(list, cell); return; }
    // On the first layout the cover tilt may not yet be centered or registered.
    // We already know this is a cover cell, so use its own pager in that case.
    if (field.window && cell.window == field.window) {
        for (UIView *parent = cell.superview; parent; parent = parent.superview) {
            if (![parent isKindOfClass:UICollectionView.class]) continue;
            if (list != parent) {
                restoreCarousel();
                maskedList = (UICollectionView *)parent;
            }
            suppressCell(maskedList, cell);
            return;
        }
    }
    updateCovers(field);
}

void ShaderHostCoverChanged(UIView *field) { if (field) updateCovers(field); }

static void attachPlayer(UIView *field) {
    if (!field || field != SGRPlayerField()) return;
    SGPortShader *pick = SGShaderPortOn() && SGRPlayerLyricsOpen() ? SGShaderPortPick(SGShaderPortSpotLyrics) : nil;
    SGShaderPortAttach(field, pick && !pick.linePass ? SGShaderPortSpotLyrics : SGShaderPortSpotPlayer, YES);
    updateCovers(field);
}

static void layoutField(UIView *field, SEL cmd) {
    fieldLayout(field, cmd);
    if (fieldOwners.count || objc_getAssociatedObject(field, &fieldMasksKey)) reconcileField(field);
    attachPlayer(field);
}

static void moveOverlay(UIView *overlay, SEL cmd) {
    overlayMove(overlay, cmd);
    [SGRPlayerField() setNeedsLayout];
}

static void layoutFull(UIView *view, SEL cmd) {
    fullLayout(view, cmd);
    SGShaderPortAttach(view, SGShaderPortSpotLyrics, NO);
}

static void layoutLandscape(UIViewController *controller, SEL cmd) {
    landscapeLayout(controller, cmd);
    UIView *field = ShaderHostObject(controller, "_field");
    UIView *cover = ShaderHostObject(controller, "_cover");
    if (![field isKindOfClass:UIView.class] || ![cover isKindOfClass:UIView.class]) return;
    [landscapeCovers setObject:cover forKey:field];
    SGPortShader *pick = SGShaderPortOn() && !ShaderHostBool(controller, "_bare") ? SGShaderPortPick(SGShaderPortSpotLyrics) : nil;
    SGShaderPortAttach(field, pick && !pick.linePass ? SGShaderPortSpotLyrics : SGShaderPortSpotPlayer, YES);
    updateCovers(field);
}

// Keep this independent of SGRPaletteRequest: its struct layout differs across forks.
static void updatePalette(SGShaderPortFeed *feed, UIImage *image) {
    feed.color0 = feed.color1 = feed.color2 = nil;
    if (!image.CGImage) return;
    uint8_t pixels[16] = {0};
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx = CGBitmapContextCreate(pixels, 2, 2, 8, 8, space, (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(space);
    if (!ctx) return;
    CGContextSetInterpolationQuality(ctx, kCGInterpolationHigh);
    CGContextDrawImage(ctx, CGRectMake(0, 0, 2, 2), image.CGImage);
    CGContextRelease(ctx);
    feed.color0 = [UIColor colorWithRed:pixels[0] / 255.0 green:pixels[1] / 255.0 blue:pixels[2] / 255.0 alpha:1];
    feed.color1 = [UIColor colorWithRed:pixels[4] / 255.0 green:pixels[5] / 255.0 blue:pixels[6] / 255.0 alpha:1];
    feed.color2 = [UIColor colorWithRed:pixels[8] / 255.0 green:pixels[9] / 255.0 blue:pixels[10] / 255.0 alpha:1];
}

void ShaderHostRefreshFeed(void) {
    SGShaderPortFeed *feed = SGShaderPortCurrentFeed();
    if (!SGShaderPortOn()) {
        feed.artwork = nil;
        feed.trackURI = feed.artworkID = nil;
        feed.labels = nil;
        return;
    }
    if (UIApplication.sharedApplication.applicationState != UIApplicationStateActive) {
        // Cinema cards already have a complete background. Avoid fetching
        // album art and sampling its palette until the player is visible.
        SGPortShader *lock = SGShaderPortLockPick();
        if (!lock || lock.cinemaPoster || lock.builtInPrism || SGCloverPaused()) return;
    }
    NSInteger rgb = SGRAccentRGB();
    feed.accent = [UIColor colorWithRed:((rgb >> 16) & 255) / 255.0 green:((rgb >> 8) & 255) / 255.0
                                 blue:(rgb & 255) / 255.0 alpha:1];
    NSString *track = SGURIString(SGPlayerState().track.URI), *identity = nil;
    UIImage *image = artwork(track, &identity);
    SPTPlayerTrack *item = SGPlayerState().track;
    feed.labels = @[item.trackTitle ?: @"", item.artistName ?: @"", [item.metadata[@"album_title"] description] ?: @""];
    feed.trackURI = track;
    feed.artworkID = image ? identity : nil;
    if (feed.artwork == image) return;
    feed.artwork = image;
    updatePalette(feed, image);
    [NSNotificationCenter.defaultCenter postNotificationName:SGShaderPortPaletteReadyNotification object:track];
}

// The player observer is independent of iOS 26 Lock Screen artwork support.
@interface SGCloverTrackObserver : NSObject <SGPlayerStateObserver>
@end
@implementation SGCloverTrackObserver
- (void)playerStateDidChange:(SPTPlayerState *)state {
    NSString *uri = SGURIString(state.track.URI);
    if (SGShaderPortOn() && ![SGShaderPortCurrentFeed().trackURI isEqual:uri]) ShaderHostRefreshFeed();
}
@end

void ShaderHostInstallPlayer(void) {
    static SGCloverTrackObserver *observer;
    observer = [SGCloverTrackObserver new];
    SGAddPlayerStateObserver(observer);
    for (NSString *name in @[SGRNowPlayingArtworkDidChangeNotification, SGShaderPortDidChangeNotification,
                             UIApplicationDidBecomeActiveNotification]) {
        [NSNotificationCenter.defaultCenter addObserverForName:name object:nil queue:nil usingBlock:^(NSNotification *note) {
            dispatch_async(dispatch_get_main_queue(), ^{ ShaderHostRefreshFeed(); });
        }];
    }
    if (!SGRedesignedUI()) return;
    // On opening, the transition can start before the field's first layout.
    SGRPlayerMorphSetCoverProvider(^BOOL{
        return SGShaderPortReplacesCover(SGRPlayerField()) ||
            (SGShaderPortOn() && !SGCloverPaused() && SGShaderPortPick(SGShaderPortSpotPlayer).workshop);
    });
    overlayClass = NSClassFromString(@"SGRPlayerLyricsOverlay");
    fullscreenClass = NSClassFromString(@"_TtC32Lyrics_FullscreenElementPageImpl14FullscreenView");
    landscapeClass = NSClassFromString(@"SGRLandscapeLyricsController");
    coverMasks = [NSMapTable weakToStrongObjectsMapTable];
    disabledCells = [NSHashTable weakObjectsHashTable];
    disabledTaps = [NSHashTable weakObjectsHashTable];
    ShaderHostHook(NSClassFromString(@"_TtC28NowPlaying_ContentLayersImpl16CoverArtCellImpl"),
        @selector(layoutSubviews), (IMP)layoutCover, (IMP *)&coverLayout);
    fieldOwners = [NSMapTable weakToWeakObjectsMapTable];
    videoOwners = [NSHashTable weakObjectsHashTable];
    landscapeCovers = [NSMapTable weakToWeakObjectsMapTable];
    ShaderHostHook(SGRArtworkField.class, @selector(layoutSubviews), (IMP)layoutField, (IMP *)&fieldLayout);
    ShaderHostHook(overlayClass, @selector(didMoveToWindow), (IMP)moveOverlay, (IMP *)&overlayMove);
    ShaderHostHook(fullscreenClass, @selector(layoutSubviews), (IMP)layoutFull, (IMP *)&fullLayout);
    ShaderHostHook(landscapeClass, @selector(viewDidLayoutSubviews), (IMP)layoutLandscape, (IMP *)&landscapeLayout);
    // Spotify can reuse a field laid out while offscreen. Reconcile after the
    // visibility change even when the artwork plane keeps exactly the same size.
    for (NSString *name in @[SGRPlayerVisibilityDidChangeNotification, SGShaderPortDidChangeNotification,
                             UIApplicationDidBecomeActiveNotification]) {
        [NSNotificationCenter.defaultCenter addObserverForName:name object:nil queue:nil usingBlock:^(NSNotification *note) {
            dispatch_async(dispatch_get_main_queue(), ^{
                SGRArtworkField *field = SGRPlayerField();
                if (field.window && !field.offscreen) attachPlayer(field);
            });
        }];
    }
}
