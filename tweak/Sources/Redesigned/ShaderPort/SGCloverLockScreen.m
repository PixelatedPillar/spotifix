// Adapted from SpyGdev/Clover for Spotifix on 2026-12-15. GPL-3.0, see README.md.
#import "SGCloverHost.h"
#import "Shared/LockScreenLyrics/SGLyricsClip.h"
#import "Shared/LockScreenLyrics/LockScreenLyrics.h"
#import "Shared/Player/NowPlayingExtras.h"
#import "Shared/ShaderPort/SGPortCards.h"
#import "Shared/ShaderPort/SGPortNativeCard.h"
#import "Shared/ShaderPort/SGPortCardMotion.h"
#import "Shared/ShaderPort/SGPortCue.h"
#import "Core/SGFileHash.h"
#import <MediaPlayer/MediaPlayer.h>
#import <stdatomic.h>

extern NSNotificationName const SGKaraokeLookupReadyNotification;

static NSString *const owner = @"shaders.companion";
static NSString *const artistOwner = @"shaders.artist";
static NSString *heldArtist, *heldTitle;
static NSNumber *priorChoice;
static SGPortShader *selected;
static NSString *trackURI, *published;
static NSData *desiredCard;
static SGPortNativeCard *nativeCards;
static NSString *cardNamespace;
// Request callbacks run outside the main queue. A new line or track retires the old request.
static atomic_uint_fast64_t artworkRevision;
static NSArray *titleLines;
static UIImage *fallbackCover;
static BOOL hadArtworkSupport, waitingForMovie, triedMovie, readingPoster;
static NSUInteger generation;
static NSUInteger artworkChecks;
static dispatch_source_t cue;
static SGPortCueClock cueClock;

static void update(void) API_AVAILABLE(ios(26.0));

static void stopCue(void) {
    if (cue) dispatch_source_cancel(cue);
    cue = nil;
}

static void wakeAfter(NSTimeInterval seconds) API_AVAILABLE(ios(26.0)) {
    if (!cue) {
        cue = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, dispatch_get_main_queue());
        dispatch_source_set_event_handler(cue, ^{ update(); });
        dispatch_activate(cue);
    }
    dispatch_source_set_timer(cue, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(seconds * NSEC_PER_SEC)),
                              DISPATCH_TIME_FOREVER, NSEC_PER_MSEC * 25);
}

static void clearOffer(void) {
    atomic_fetch_add(&artworkRevision, 1);
    if (published) SGNowPlayingSetExtras(owner, nil, nil);
    published = nil;
    if (heldArtist) {
        SGNowPlayingSetExtras(artistOwner, nil, nil);
        // Retrine removes stale extras by key. Put back the original metadata
        // if that also removed the artist, letting its lyric hook take over.
        MPNowPlayingInfoCenter *center = MPNowPlayingInfoCenter.defaultCenter;
        NSDictionary *info = center.nowPlayingInfo;
        if ([heldTitle isEqual:info[MPMediaItemPropertyTitle]] && !info[MPMediaItemPropertyArtist] &&
            [trackURI isEqual:SGURIString(SGPlayerState().track.URI)]) {
            NSMutableDictionary *restored = info.mutableCopy;
            restored[MPMediaItemPropertyArtist] = heldArtist;
            center.nowPlayingInfo = restored;
        }
        heldArtist = heldTitle = nil;
    }
}

// Give Clover ownership only once a movie or card preview is ready. This also
// leaves native artwork available during imports, failed renders and cancellation.
static BOOL takeArtwork(void) {
    if (priorChoice) return NO;
    SGLockArtwork choice = SGLockScreenArtwork();
    priorChoice = @(choice);
    SGSetCloverArtworkActive(YES);
    return YES;
}

static void restoreArtwork(void) {
    if (!priorChoice) return;
    priorChoice = nil;
    SGSetCloverArtworkActive(NO);
}

static BOOL nativeChoiceChanged(void) {
    return priorChoice && priorChoice.integerValue != SGInt(SGKeyLockScreenArtwork, SGLockArtworkOff);
}

static void yieldArtwork(void) API_AVAILABLE(ios(26.0)) {
    restoreArtwork();
    SGShaderPortSetPick(SGShaderPortSpotLockScreen, nil);
    update();
}

// The card's image is already in UIKit coordinates. Use the same first
// frame for the still preview as for the on-demand movie.
static UIImage *previewImage(UIImage *image, CGSize size, SGLyricsCardOverlay overlay) {
    if (size.width < 1 || size.height < 1 || size.width > 2048 || size.height > 2048) size = image.size;
    if (!overlay && CGSizeEqualToSize(image.size, size)) return image;
    CGFloat scale = MAX(size.width / image.size.width, size.height / image.size.height);
    CGSize filled = CGSizeMake(image.size.width * scale, image.size.height * scale);
    CGRect rect = CGRectMake((size.width - filled.width) * .5, (size.height - filled.height) * .5, filled.width, filled.height);
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat defaultFormat];
    format.scale = 1;
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:size format:format];
    return [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
        [image drawInRect:rect];
        if (overlay) {
            CGContextTranslateCTM(context.CGContext, rect.origin.x, rect.origin.y);
            CGContextScaleCTM(context.CGContext, scale, scale);
            overlay(context.CGContext, 0);
        }
    }];
}

// A Metal movie or a previously captured web layout already has a poster.
static SGPortCardImageRequest readyImage(UIImage *image) {
    return ^(BOOL (^current)(void), void (^reply)(UIImage *)) {
        reply(current() ? image : nil);
    };
}

static void offer(NSURL *file, SGPortCardImageRequest request, NSString *identifier,
                  NSUInteger round, SGLyricsCardOverlay overlay) API_AVAILABLE(ios(26.0)) {
    if (SGCloverPaused() || !file || !request || round != generation || selected != SGShaderPortLockPick() ||
        [published isEqualToString:identifier] || ![trackURI isEqual:SGURIString(SGPlayerState().track.URI)]) return;
    NSString *title = SGPlayerState().track.trackTitle;
    if (!title.length) return;
    if (nativeChoiceChanged()) { yieldArtwork(); return; }
    if (takeArtwork()) {
        // Let observers retire native offers before adding ours.
        uint64_t revision = atomic_load(&artworkRevision);
        dispatch_async(dispatch_get_main_queue(), ^{
            if (revision == atomic_load(&artworkRevision)) offer(file, request, identifier, round, overlay);
        });
        return;
    }
    BOOL card = selected.lockStyle != nil;
    uint64_t revision = atomic_fetch_add(&artworkRevision, 1) + 1;
    BOOL (^current)(void) = ^BOOL{
        return revision == atomic_load(&artworkRevision) && !SGCloverPaused();
    };
    MPMediaItemAnimatedArtwork *art = [[MPMediaItemAnimatedArtwork alloc] initWithArtworkID:identifier
        previewImageRequestHandler:^(CGSize size, void (^done)(UIImage *)) {
            if (!current()) { done(nil); return; }
            request(current, ^(UIImage *image) {
                UIImage *preview = image && current() ? previewImage(image, size, overlay) : nil;
                done(current() ? preview : nil);
            });
        } videoAssetFileURLRequestHandler:^(CGSize size, void (^done)(NSURL *)) {
            if (!current()) { done(nil); return; }
            if (!card) { done(file); return; }
            // No encoding on a preview request. The store serializes duplicate
            // video requests, reuses completed clips and pins the active URL.
            request(current, ^(UIImage *image) {
                if (!image.CGImage || !current()) { done(nil); return; }
                SGMotionMakeCardFile(file, ^BOOL{
                    if (!current()) return NO;
                    if (overlay && SGLyricsClipWriteCardLoop(file, image.CGImage, overlay, current)) return YES;
                    // Imported cards, paused playback, Reduce Motion, or an
                    // unavailable animation encoder still get the lyric.
                    return current() && SGLyricsClipWriteWithLayout(file, image.CGImage, NULL, nil, nil, nil, nil,
                        CGSizeMake(480, 640), SGLyricsClipStill, SGLyricsClipLeft, current);
                }, ^(BOOL ready) {
                    done(ready && current() ? file : nil);
                });
            });
        }];
    // The artist-row hook is installed at launch. Toggling its preference
    // cannot stop it live; use Retrine's title-scoped metadata compositor.
    NSString *artist = SGPlayerState().track.artistName;
    if (!heldArtist && artist.length && SGFlag(SGKeyLockScreenLyrics, NO)) {
        heldArtist = artist;
        heldTitle = title;
        SGNowPlayingSetExtras(artistOwner, @{MPMediaItemPropertyArtist:artist}, title);
    }
    SGNowPlayingSetExtras(owner, @{MPNowPlayingInfoProperty3x4AnimatedArtwork: art}, title);
    published = identifier;
    selected.clipStatus = selected.lockStyle ? @"Card ready" : @"Clip ready";
}

static void resetTrack(SGPortShader *pick, NSString *uri) {
    generation++;
    cueClock = (SGPortCueClock){0};
    stopCue();
    clearOffer();
    restoreArtwork();
    SGShaderPortCancelLockClip();
    SGPortCardsReset();
    SGKaraokeSetCloverLyricDemand(NO);
    selected.clipStatus = nil;
    selected = pick;
    trackURI = uri;
    desiredCard = nil;
    nativeCards = nil;
    cardNamespace = nil;
    artworkChecks = 0;
    titleLines = nil;
    fallbackCover = nil;
    hadArtworkSupport = triedMovie = waitingForMovie = readingPoster = NO;
}

static void updateMovie(void) API_AVAILABLE(ios(26.0)) {
    if (published || waitingForMovie || triedMovie) return;
    triedMovie = waitingForMovie = YES;
    NSUInteger round = generation;
    SGShaderPortLockClip(selected, trackURI, ^(NSURL *file) {
        if (round != generation) return;
        if (!file) {
            waitingForMovie = NO;
            restoreArtwork();
            return;
        }
        readingPoster = YES;
        selected.clipStatus = @"Preparing preview…";
        SGMotionPoster(file, ^(UIImage *image) {
            if (round != generation) return;
            readingPoster = waitingForMovie = NO;
            if (!image) {
                selected.clipStatus = @"Preview failed";
                restoreArtwork();
                return;
            }
            offer(file, readyImage(image), [@"shaders-" stringByAppendingString:file.lastPathComponent], round, nil);
        });
    });
}

static UIImage *coverFor(SPTPlayerTrack *track) {
    UIImage *cover = SGRShaderArtworkForURI(trackURI);
    if (cover) return cover;
    if (fallbackCover) return fallbackCover;
    NSDictionary *info = MPNowPlayingInfoCenter.defaultCenter.nowPlayingInfo;
    MPMediaItemArtwork *art = info[MPMediaItemPropertyArtwork];
    // An edition can share the same title and artist with the previous
    // track, and the artist row may itself be showing lyrics.
    NSString *uri = info[MPNowPlayingInfoPropertyExternalContentIdentifier];
    BOOL matches = [uri isKindOfClass:NSString.class] && [uri hasPrefix:@"spotify:"]
        ? [trackURI isEqual:uri]
        : [track.trackTitle isEqual:info[MPMediaItemPropertyTitle]] && [track.artistName isEqual:info[MPMediaItemPropertyArtist]];
    if (matches && [art isKindOfClass:MPMediaItemArtwork.class])
        fallbackCover = [art imageWithSize:CGSizeMake(480, 480)];
    return fallbackCover;
}

// Snapshot only the text used by this cue. MediaPlayer may ask for a
// preview, a video, both or neither. Do not draw until it actually asks.
static void offerNativeCard(SPTPlayerState *state, SGKaraokeLine *line, SGKaraokeLine *next,
                            NSInteger start) API_AVAILABLE(ios(26.0)) {
    SPTPlayerTrack *track = state.track;
    UIImage *cover = selected.cinemaPoster ? nil : coverFor(track);
    if (!nativeCards || nativeCards.cover != cover) {
        nativeCards = [[SGPortNativeCard alloc] initWithStyle:selected.lockStyle cover:cover];
        cardNamespace = NSUUID.UUID.UUIDString;
    }
    NSString *words = line ? SGKaraokeLineText(line) : nil;
    NSString *translation = SGLyricsShownTranslation(line);
    NSString *following = next ? SGKaraokeLineText(next) : nil;
    if (!words.length && !following.length) {
        words = track.trackTitle;
        translation = track.artistName;
    }
    // Sample the song clock only when the cue changes. Starting each clip
    // at the lyric's phase avoids restarting the same gesture every line.
    NSString *theme = nativeCards.motionTheme;
    BOOL moving = theme.length && state.isPlaying && !state.isPaused &&
                  NSProcessInfo.processInfo.thermalState == NSProcessInfoThermalStateNominal &&
                  !UIAccessibilityIsReduceMotionEnabled() && SGEnabled(SGKeyShaderPortCardMotion);
    NSInteger offset = moving ? (MAX(0, start) % SGLyricsCardLoopMs) : -1;
    // Different phases and held cards must never share a MediaPlayer ID.
    NSArray *identity = @[cardNamespace, words ?: @"", translation ?: @"", following ?: @"", @(offset)];
    NSData *key = [NSJSONSerialization dataWithJSONObject:identity options:0 error:nil];
    if (!key) return;
    NSString *identifier = [@"clover-native-" stringByAppendingString:SGDataSHA256(key)];
    if ([published isEqual:identifier]) return;
    SGPortCardImageRequest request = [nativeCards requestForIdentifier:identifier line:words
                                                          translation:translation next:following];
    SGLyricsCardOverlay overlay = nil;
    if (moving) {
        overlay = ^(CGContextRef context, CGFloat phase) {
            CGFloat t = phase + (CGFloat)offset / SGLyricsCardLoopMs;
            SGPortDrawCardMotion(context, theme.UTF8String, t - floor(t));
        };
    }
    offer(SGMotionMadeFile(identifier), request, identifier, generation, overlay);
}

static double cueRate(SPTPlayerState *state) {
    if (!state.isPlaying || state.isPaused) return 0;
    double speed = state.playbackSpeed;
    return isfinite(speed) && speed > 0 ? speed : 1;
}

static void updateCard(SPTPlayerState *state) API_AVAILABLE(ios(26.0)) {
    cueClock = (SGPortCueClock){0};
    BOOL web = SGPortUsesWebLayout(selected);
    // The shared lyric source normally stops fetching after lock. Only an
    // enabled native card following active playback needs a new track then.
    BOOL playing = state.isPlaying && !state.isPaused;
    BOOL foreground = UIApplication.sharedApplication.applicationState == UIApplicationStateActive;
    SGKaraokeSetCloverLyricDemand(!web && playing);
    // Only exact HTML layouts depend on foreground snapshots.
    if (web && !foreground && !SGPortHasCachedCards()) {
        stopCue();
        selected.clipStatus = @"Waiting for foreground";
        return;
    }
    NSString *track = SGKaraokePlayingTrack();
    NSArray<SGKaraokeLine *> *lines = track ? SGKaraokeLinesForTrack(track) : nil;
    if (track && !lines && (foreground || (!web && playing)) && !SGKaraokeLooking(track)) {
        // The lyrics source may be later in the same player notification.
        // Wait for its playback identity to advance before starting the lookup.
        NSUInteger round = generation;
        dispatch_async(dispatch_get_main_queue(), ^{
            if (round != generation || !selected || selected != SGShaderPortLockPick() || SGCloverPaused() ||
                ![track isEqual:SGKaraokePlayingTrack()] || SGKaraokeLooking(track) || SGKaraokeLinesForTrack(track)) return;
            SPTPlayerState *latest = SGPlayerState();
            if (UIApplication.sharedApplication.applicationState == UIApplicationStateActive ||
                (!SGPortUsesWebLayout(selected) && latest.isPlaying && !latest.isPaused))
                SGKaraokeRequestLyrics(track);
        });
    }
    BOOL titleOnly = !lines.count || SGKaraokeLinesTiming(lines) == SGKaraokeTimingNone;
    if (titleOnly && !web) {
        stopCue();
        offerNativeCard(state, nil, nil, 0);
        return;
    }
    if (titleOnly) {
        if (!titleLines) {
            SGKaraokeWord *word = [SGKaraokeWord new];
            SGKaraokeLine *line = [SGKaraokeLine new];
            if (!word || !line) return;
            word.text = state.track.trackTitle ?: @"";
            line.words = @[word];
            titleLines = @[line];
        }
        lines = titleLines;
    }
    if (!titleOnly) cueClock = (SGPortCueClock){SGKaraokePositionMs(), CACurrentMediaTime(), cueRate(state)};
    NSInteger position = cueClock.positionMs - SGKaraokeDelayMs();
    NSInteger index = titleOnly ? 0 : SGKaraokeLeadLine(lines, position);
    SGKaraokeLine *line = index >= 0 ? lines[index] : nil;
    SGKaraokeLine *next = index + 1 < (NSInteger)lines.count ? lines[index + 1] : nil;
    SGPortCue timing = titleOnly ? (SGPortCue){false, -1}
        : SGPortCueAt(position, line != nil, line ? SGKaraokeSungEnd(line) : 0, next != nil, next.start, SGKaraokeBreakMs);
    if (timing.delayMs > 0 && cueClock.rate > 0)
        wakeAfter(MAX(.05, (timing.delayMs + 5.) / (1000. * cueClock.rate)));
    else stopCue();
    if (!web) {
        // SGKaraokeLeadLine lets any earlier vocal keep the lead until it ends.
        NSInteger previousEnd = 0;
        for (NSInteger i = 0; i < index; i++) {
            NSInteger end = SGKaraokeSungEnd(lines[i]);
            previousEnd = MAX(previousEnd, end);
        }
        NSInteger start = SGPortCueStart(line != nil, timing.resting, line.start, previousEnd,
                                         line ? SGKaraokeSungEnd(line) : 0, SGKaraokeBreakMs);
        offerNativeCard(state, timing.resting ? nil : line, next, start);
        return;
    }
    NSData *jpeg = SGPortCardFor(selected, lines, coverFor(state.track), index, timing.resting, ^{ update(); });
    if (!jpeg || (published && desiredCard == jpeg)) return;
    desiredCard = jpeg;
    NSString *identifier = [@"shaders-still-v1-" stringByAppendingString:SGDataSHA256(jpeg)];
    if ([published isEqual:identifier]) return;
    UIImage *image = [UIImage imageWithData:jpeg];
    if (image.CGImage) offer(SGMotionMadeFile(identifier), readyImage(image), identifier, generation, nil);
}

static void update(void) {
    SGPortShader *pick = SGShaderPortLockPick();
    SPTPlayerState *state = SGPlayerState();
    NSString *uri = SGURIString(state.track.URI);
    if (!pick || SGCloverPaused() || !uri.length || !state.track.trackTitle.length) {
        if (selected) resetTrack(nil, nil);
        restoreArtwork();
        return;
    }
    if (pick != selected || ![uri isEqual:trackURI]) resetTrack(pick, uri);
    if (nativeChoiceChanged()) { yieldArtwork(); return; }
    if (![MPNowPlayingInfoCenter.supportedAnimatedArtworkKeys containsObject:MPNowPlayingInfoProperty3x4AnimatedArtwork]) {
        // iOS can briefly withdraw 3:4 support during system transitions.
        // Keep this track's published offer until support returns. An actual
        // track, setting or power change still retires it above.
        if (hadArtworkSupport && !published) resetTrack(pick, uri);
        pick.clipStatus = @"Waiting for 3:4 artwork support";
        if (UIApplication.sharedApplication.applicationState == UIApplicationStateActive && artworkChecks++ < 6) wakeAfter(1);
        else stopCue();
        return;
    }
    hadArtworkSupport = YES;
    artworkChecks = 0;
    if (published) pick.clipStatus = pick.lockStyle ? @"Card ready" : @"Clip ready";
    if (pick.lockStyle) updateCard(state);
    else {
        stopCue();
        if (!state.isPlaying || state.isPaused) {
            if (waitingForMovie && !readingPoster) {
                SGShaderPortCancelLockClip();
                waitingForMovie = triedMovie = NO;
            }
            if (!published && !waitingForMovie) pick.clipStatus = @"Waiting for playback";
            return;
        }
        updateMovie();
    }
}

API_AVAILABLE(ios(26.0))
@interface ShaderHostLockObserver : NSObject <SGPlayerStateObserver>
@end
@implementation ShaderHostLockObserver
- (void)playerStateDidReport:(SPTPlayerState *)state {
    // Track, pause and rate changes get their own callback after this report.
    // Only re-arm a timed card if the playhead left its predicted timeline.
    if (!cueClock.sampledAt || ![trackURI isEqual:SGURIString(state.track.URI)] ||
        cueClock.rate != cueRate(state)) return;
    if (SGPortCueMoved(cueClock, CACurrentMediaTime(), SGKaraokePositionMs())) update();
}
- (void)playerStateDidChange:(SPTPlayerState *)state {
    if (selected || SGShaderPortOn()) {
        update();
    }
}
@end

void ShaderHostInstallLockScreen(void) {
    if (@available(iOS 26.0, *)) {
        static ShaderHostLockObserver *observer;
        observer = [ShaderHostLockObserver new];
        SGAddPlayerStateObserver(observer);
        NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
        [center addObserverForName:UIApplicationWillResignActiveNotification object:nil queue:nil usingBlock:^(NSNotification *note) {
            if (!waitingForMovie || readingPoster) return;
            SGShaderPortCancelLockClip();
            waitingForMovie = NO;
            selected.clipStatus = @"Waiting for foreground";
            restoreArtwork();
        }];
        // A title-only fallback has no timer to retry once the lyric source
        // is ready. Restrict lyric wakeups to the card for the current track.
        for (NSString *name in @[SGKaraokeLookupReadyNotification, SGKaraokeLinesKeptNotification,
                                 SGLyricsOffsetsDidChangeNotification]) {
            [center addObserverForName:name object:nil queue:nil usingBlock:^(NSNotification *note) {
                dispatch_async(dispatch_get_main_queue(), ^{
                    if (selected.lockStyle && (!note.object || [note.object isEqual:SGKaraokePlayingTrack()])) update();
                });
            }];
        }
        for (NSString *name in @[SGShaderPortDidChangeNotification, SGShaderPortPaletteReadyNotification,
                                 SGShaderPortRenderFailedNotification, UIApplicationDidBecomeActiveNotification,
                                 UIAccessibilityReduceMotionStatusDidChangeNotification,
                                 NSProcessInfoPowerStateDidChangeNotification, NSProcessInfoThermalStateDidChangeNotification]) {
            [center addObserverForName:name object:nil queue:nil usingBlock:^(NSNotification *note) {
                dispatch_async(dispatch_get_main_queue(), ^{
                    if ([name isEqual:SGShaderPortDidChangeNotification] && selected &&
                        [note.object isEqual:@(SGShaderPortSpotLockScreen)]) resetTrack(nil, nil);
                    if ([name isEqual:UIApplicationDidBecomeActiveNotification] ||
                        ([name isEqual:SGShaderPortDidChangeNotification] &&
                         [note.object isEqual:@(SGShaderPortSpotLockScreen)])) {
                        artworkChecks = 0;
                        if (!waitingForMovie) triedMovie = NO;
                    }
                    if ([name isEqual:SGShaderPortPaletteReadyNotification] || [name isEqual:UIApplicationDidBecomeActiveNotification] ||
                        [name isEqual:NSProcessInfoPowerStateDidChangeNotification] ||
                        [name isEqual:NSProcessInfoThermalStateDidChangeNotification]) triedMovie = NO;
                    update();
                });
            }];
        }
        [center addObserverForName:NSUserDefaultsDidChangeNotification object:nil queue:nil usingBlock:^(NSNotification *note) {
            dispatch_async(dispatch_get_main_queue(), ^{
                if (nativeChoiceChanged()) yieldArtwork();
            });
        }];
        [center addObserverForName:SGNowPlayingInfoDidChangeNotification object:nil queue:nil usingBlock:^(NSNotification *note) {
            dispatch_async(dispatch_get_main_queue(), ^{
                if (waitingForMovie || !SGShaderPortLockPick()) return;
                if (!published) { update(); return; }
                // A title-only fallback has no cue timer. Replace it once when
                // matching artwork arrives, ignoring our own metadata writes.
                if (nativeCards && !nativeCards.cover && !selected.cinemaPoster &&
                    [trackURI isEqual:SGURIString(SGPlayerState().track.URI)] && coverFor(SGPlayerState().track)) update();
            });
        }];
        update();
    }
}
