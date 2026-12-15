// Adapted from SpyGdev/Clover for Spotifix on 2026-12-15. GPL-3.0, see README.md.
#import "SGCloverHost.h"
#import "Shared/LockScreenLyrics/SGLyricsClip.h"
#import "Shared/LockScreenLyrics/LockScreenLyrics.h"
#import "Shared/Player/NowPlayingExtras.h"
#import "Shared/ShaderPort/SGPortCards.h"
#import <CommonCrypto/CommonDigest.h>
#import <MediaPlayer/MediaPlayer.h>
#import <stdatomic.h>

static NSString *const owner = @"shaders.companion";
static NSString *const artistOwner = @"shaders.artist";
static NSString *heldArtist, *heldTitle;
static NSNumber *priorChoice;
static SGPortShader *selected;
static NSString *trackURI, *published;
static NSData *desiredCard;
// Request callbacks run outside the main queue. A new line or track retires the old request.
static atomic_uint_fast64_t artworkRevision;
static NSArray *titleLines;
static UIImage *fallbackCover;
static BOOL waitingForMovie, triedMovie, readingPoster;
static NSUInteger generation;
static NSUInteger artworkChecks;
static dispatch_source_t cue;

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

static UIImage *previewImage(UIImage *image, CGSize size) {
    if (size.width < 1 || size.height < 1 || size.width > 2048 || size.height > 2048 ||
        CGSizeEqualToSize(image.size, size)) return image;
    CGFloat scale = MAX(size.width / image.size.width, size.height / image.size.height);
    CGSize filled = CGSizeMake(image.size.width * scale, image.size.height * scale);
    CGRect rect = CGRectMake((size.width - filled.width) * .5, (size.height - filled.height) * .5, filled.width, filled.height);
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat defaultFormat];
    format.scale = 1;
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:size format:format];
    return [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) { [image drawInRect:rect]; }];
}

static void offer(NSURL *file, UIImage *image, NSString *identifier, NSUInteger round) API_AVAILABLE(ios(26.0)) {
    if (SGCloverPaused() || !file || !image || round != generation || selected != SGShaderPortLockPick() ||
        [published isEqualToString:identifier] || ![trackURI isEqual:SGURIString(SGPlayerState().track.URI)]) return;
    NSString *title = SGPlayerState().track.trackTitle;
    if (!title.length) return;
    if (nativeChoiceChanged()) { yieldArtwork(); return; }
    if (takeArtwork()) {
        // Let observers retire native offers before adding ours.
        uint64_t revision = atomic_load(&artworkRevision);
        dispatch_async(dispatch_get_main_queue(), ^{
            if (revision == atomic_load(&artworkRevision)) offer(file, image, identifier, round);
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
            done(current() ? previewImage(image, size) : nil);
        } videoAssetFileURLRequestHandler:^(CGSize size, void (^done)(NSURL *)) {
            if (!current()) { done(nil); return; }
            if (!card) { done(file); return; }
            // A lyric card is a still. Only make a held frame when iOS asks for
            // video. The store serializes repeated requests and pins the result.
            SGMotionMakeFile(file, ^BOOL{
                return current() && SGLyricsClipWriteWithLayout(file, image.CGImage, NULL, nil, nil, nil, nil,
                    CGSizeMake(480, 640), SGLyricsClipStill, SGLyricsClipLeft, current);
            }, ^(BOOL ready) {
                done(ready && current() ? file : nil);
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
    stopCue();
    clearOffer();
    restoreArtwork();
    SGShaderPortCancelLockClip();
    SGPortCardsReset();
    selected.clipStatus = nil;
    selected = pick;
    trackURI = uri;
    desiredCard = nil;
    artworkChecks = 0;
    titleLines = nil;
    fallbackCover = nil;
    triedMovie = waitingForMovie = readingPoster = NO;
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
            offer(file, image, [@"shaders-" stringByAppendingString:file.lastPathComponent], round);
        });
    });
}

static UIImage *coverFor(SPTPlayerTrack *track) {
    UIImage *cover = SGRShaderArtworkForURI(trackURI);
    if (cover) return cover;
    if (fallbackCover) return fallbackCover;
    NSDictionary *info = MPNowPlayingInfoCenter.defaultCenter.nowPlayingInfo;
    MPMediaItemArtwork *art = info[MPMediaItemPropertyArtwork];
    if ([track.trackTitle isEqual:info[MPMediaItemPropertyTitle]] &&
        [track.artistName isEqual:info[MPMediaItemPropertyArtist]] && [art isKindOfClass:MPMediaItemArtwork.class])
        fallbackCover = [art imageWithSize:CGSizeMake(480, 480)];
    return fallbackCover;
}

static void updateCard(SPTPlayerState *state) API_AVAILABLE(ios(26.0)) {
    // A track reached while locked has no WebKit snapshots. Wait for
    // foreground instead of asking for lyrics and waking on every line.
    if (!SGPortHasCachedCards() && UIApplication.sharedApplication.applicationState != UIApplicationStateActive) {
        stopCue();
        selected.clipStatus = @"Waiting for foreground";
        return;
    }
    NSString *track = SGKaraokePlayingTrack();
    NSArray<SGKaraokeLine *> *lines = track ? SGKaraokeLinesForTrack(track) : nil;
    if (track && !lines && !SGKaraokeLooking(track)) SGKaraokeRequestLyrics(track);
    BOOL titleOnly = !lines.count || SGKaraokeLinesTiming(lines) == SGKaraokeTimingNone;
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
    NSInteger position = SGKaraokePositionMs() - SGKaraokeDelayMs();
    NSInteger index = titleOnly ? 0 : SGKaraokeLeadLine(lines, position);
    BOOL far = index + 1 >= (NSInteger)lines.count || lines[index + 1].start - position > SGKaraokeBreakMs;
    BOOL resting = !titleOnly && (index < 0 || (far && position > SGKaraokeSungEnd(lines[index]) + SGKaraokeBreakMs));
    if (!titleOnly && state.isPlaying && !state.isPaused) {
        NSInteger next = SGKaraokeMsToChange(lines, position, -1);
        if (next > 0) wakeAfter(MAX(.05, (next + 5) / (1000. * MAX(.5, state.playbackSpeed))));
        else stopCue();
    } else stopCue();
    NSData *jpeg = SGPortCardFor(selected, lines, coverFor(state.track), index, resting, ^{ update(); });
    if (!jpeg || (published && desiredCard == jpeg)) return;
    desiredCard = jpeg;
    uint8_t digest[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256(jpeg.bytes, (CC_LONG)jpeg.length, digest);
    NSMutableString *identifier = [NSMutableString stringWithString:@"shaders-still-v1-"];
    for (NSUInteger i = 0; i < sizeof(digest); i++) [identifier appendFormat:@"%02x", digest[i]];
    if ([published isEqual:identifier]) return;
    UIImage *image = [UIImage imageWithData:jpeg];
    if (image.CGImage) offer(SGMotionMadeFile(identifier), image, identifier, generation);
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
    if (![MPNowPlayingInfoCenter.supportedAnimatedArtworkKeys containsObject:MPNowPlayingInfoProperty3x4AnimatedArtwork]) {
        if (published) resetTrack(pick, uri);
        pick.clipStatus = @"Waiting for 3:4 artwork support";
        if (UIApplication.sharedApplication.applicationState == UIApplicationStateActive && artworkChecks++ < 6) wakeAfter(1);
        else stopCue();
        return;
    }
    if (nativeChoiceChanged()) { yieldArtwork(); return; }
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
@implementation ShaderHostLockObserver {
    NSString *_track;
    NSTimeInterval _position, _reported;
}
- (void)playerStateDidReport:(SPTPlayerState *)state {
    if (!selected.lockStyle) return;
    NSString *uri = SGURIString(state.track.URI);
    NSTimeInterval now = CACurrentMediaTime();
    NSTimeInterval position = state.position;
    BOOL seek = [uri isEqual:_track] && fabs(position - _position) > (now - _reported) * MAX(1, state.playbackSpeed) + .5;
    _track = uri;
    _position = position;
    _reported = now;
    if (seek) update();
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
        for (NSString *name in @[SGShaderPortDidChangeNotification, SGShaderPortPaletteReadyNotification,
                                 SGKaraokeLinesKeptNotification, UIApplicationDidBecomeActiveNotification,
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
                if (!published && !waitingForMovie && SGShaderPortLockPick()) update();
            });
        }];
        update();
    }
}
