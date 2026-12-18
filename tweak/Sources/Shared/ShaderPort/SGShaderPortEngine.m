// Adapted from SpyGdev/Clover for Spotifix on 2026-12-15. GPL-3.0, see README.md.
// UIKit owns the live surfaces. The same renderer, without a view or display link, writes the
// Lock Screen movie in SGShaderPortClip.m. All view and library access stays on main.
#import "SGPortHost.h"
#import "SGPortLyricAudio.h"
#import "SGPortLyricMotion.h"
#import <CoreMotion/CoreMotion.h>
#import "Core/SGCore.h"
#import "Shared/Lyrics/KaraokeTiming.h"
#import "Shared/Player/PlayerState.h"
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>

SGPortFrame SGPortSnapshot(CGSize size, CGFloat scale) {
    SPTPlayerState *state = SGPlayerState();
    NSString *uri = SGURIString(state.track.URI);
    SGPortFrame frame = {
        .size = size, .scale = scale, .position = state.position, .duration = state.duration,
        .playing = state.isPlaying && !state.isPaused, .rate = state.playbackSpeed,
        .reduceMotion = UIAccessibilityIsReduceMotionEnabled(), .focusLine = -1,
        .trackSeed = (uri.hash & 0xffffff) / 16777216.f,
    };
    return frame;
}

// The redesign's visualizer owns the audio tap; only read its latest analysis here.
enum { SGPortBands = 24 };
extern uint64_t SGRSpectrumRead(float levels[SGPortBands]);

SGShaderPortFeed *SGShaderPortCurrentFeed(void) {
    static SGShaderPortFeed *feed;
    if (!feed) feed = [SGShaderPortFeed new];
    return feed;
}

// A renderer owns mutable frame textures. Warm one per selection and transfer
// it to the first surface only; concurrent surfaces still get their own.
@interface SGPortPreparation : NSObject
@property (nonatomic, strong) SGPortShader *shader;
@property (nonatomic, strong) SGPortRenderer *renderer;
@property (nonatomic, copy) void (^deliver)(SGPortRenderer *);
@end
@implementation SGPortPreparation
@end

static SGPortPreparation *prepared[SGShaderPortSpotLockScreen + 1];

NSNotificationName const SGShaderPortRenderFailedNotification = @"SGShaderPortRenderFailed";

static void renderFailed(SGPortShader *shader, NSString *message) {
    if (shader.problem) return;
    shader.problem = message.length ? message : @"Metal failed to render this shader.";
    shader.canRetry = YES;
    SGLog(@"shader port: %@ failed: %@", shader.identifier, shader.problem);
    [NSNotificationCenter.defaultCenter postNotificationName:SGShaderPortRenderFailedNotification object:shader];
}

void SGShaderPortPrepare(SGShaderPortSpot spot, SGPortShader *shader) {
    if (spot != SGShaderPortSpotPlayer && spot != SGShaderPortSpotLyrics) return;
    if (SGCloverPaused() || UIApplication.sharedApplication.applicationState == UIApplicationStateBackground) shader = nil;
    if (prepared[spot].shader == shader) return;
    prepared[spot] = nil;
    if (!shader || shader.problem) return;
    // Only unclaimed previews live in this cache. A view owns its job
    // once attached and keeps its last drawable through system transitions.
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        for (NSString *name in @[UIApplicationDidReceiveMemoryWarningNotification, UIApplicationDidEnterBackgroundNotification,
                                 NSProcessInfoPowerStateDidChangeNotification, NSProcessInfoThermalStateDidChangeNotification,
                                 SGShaderPortDidChangeNotification]) {
            [NSNotificationCenter.defaultCenter addObserverForName:name object:nil queue:NSOperationQueue.mainQueue
                usingBlock:^(NSNotification *note) {
                    BOOL reload = [name isEqual:SGShaderPortDidChangeNotification];
                    if (!reload && !SGCloverPaused() && ![name isEqual:UIApplicationDidReceiveMemoryWarningNotification] &&
                        ![name isEqual:UIApplicationDidEnterBackgroundNotification]) return;
                    for (NSUInteger i = 0; i < sizeof(prepared) / sizeof(*prepared); ++i) {
                        if (prepared[i] && (!reload || !SGShaderPortOn() || prepared[i].shader != SGShaderPortPick(i)))
                            prepared[i] = nil;
                    }
                }];
        }
    });
    SGPortPreparation *job = [SGPortPreparation new];
    prepared[spot] = job;
    job.shader = shader;
    __weak SGPortPreparation *weak = job;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        if (!weak) return;
        SGPortRenderer *renderer = [[SGPortRenderer alloc] initWithShader:shader];
        dispatch_async(dispatch_get_main_queue(), ^{
            SGPortPreparation *result = weak;
            if (!result) return;
            if (result.deliver) result.deliver(renderer);
            else if (renderer.problem || !renderer) {
                prepared[spot] = nil;
                renderFailed(shader, renderer.problem);
            } else result.renderer = renderer;
        });
    });
}

@interface SGShaderPortView : UIView <UIGestureRecognizerDelegate, SGPlayerStateObserver>
@property (nonatomic) BOOL replacesCover;
@property (nonatomic, readonly) SGPortShader *shader;
- (instancetype)initWithShader:(SGPortShader *)shader;
- (void)updateMotion;
- (void)stop;
@end

// Main-thread only. A selection does not take over until its lyrics view can render.
static NSHashTable<UIView *> *activeLyrics;
static NSHashTable<SGShaderPortView *> *coveredPlayers;

static BOOL shaderVisible(UIView *view) {
    // Interactive dismissal sets the model alpha to its endpoint before
    // the user lets go. The player field still owns its visible layers.
    for (UIView *host = view; host; host = host.superview) {
        if (host.hidden) return NO;
        if (host.alpha < .01 && host.layer.presentationLayer.opacity < .01)
            return ShaderHostClosing(view);
    }
    return YES;
}

static BOOL lyricsCoverPlayer(UIWindow *window) {
    for (UIView *lyrics in activeLyrics) {
        UIWindow *other = lyrics.window;
        if (!other || !shaderVisible(lyrics)) continue;
        if (other == window || (other.windowScene && other.windowScene == window.windowScene &&
                                other.windowLevel > window.windowLevel)) return YES;
    }
    return NO;
}

@implementation SGShaderPortView {
    SGPortPreparation *_preparation;
    SGPortRenderer *_renderer;
    CADisplayLink *_link;
    CFTimeInterval _started, _lastFrame, _frozenAt;
    float _frameRate;
    CFTimeInterval _lastLyricBackground;
    uint32_t _index;
    uint64_t _analysis;
    NSMutableData *_lyricEnvelope;
    SGPortShaderParam *_lyricVisualiser, *_lyricResponse, *_lyricBrightness;
    float _levels[3];
    float _spectrum[128], _wave[256], _keys[12], _pulse, _average, _bpm, _motion;
    NSUInteger _beats;
    CFTimeInterval _beatAt, _trackAt, _sampleAt;
    UITapGestureRecognizer *_tap;
    CGPoint _tapUV;
    CFTimeInterval _tapAt;
    NSUInteger _tapCount, _tapStreak, _newTaps;
    NSString *_track;
    CMMotionManager *_tilt;
    AVPlayerItemVideoOutput *_output;
    __weak AVPlayerItem *_item;
    AVQueuePlayer *_scenePlayer;
    AVPlayerLooper *_sceneLoop;
    BOOL _sceneChecked;
    AVURLAsset *_loadingScene;
    NSMapTable<AVPlayerItem *, AVPlayerItemVideoOutput *> *_replicaOutputs;
    CFTimeInterval _lastSceneSample;
    BOOL _retriedScene;
    CVMetalTextureCacheRef _cache;
    CVMetalTextureRef _video;
    __weak id<SGPortLyricsHost> _page;
    __weak UIView *_canvas;
    CAMetalLayer *_backdrop;
    CFTimeInterval _unavailableSince;
    BOOL _reading;
    BOOL _resigned, _interrupted;
    __weak UIScene *_deactivatingScene;
    BOOL _ownsField;
    SGKaraokeLine *_line;
    NSArray<SGKaraokeLine *> *_lyricSource;
    NSInteger _lyricFocus;
    CFTimeInterval _askLyricsAt;
}

+ (Class)layerClass { return CAMetalLayer.class; }

- (instancetype)initWithShader:(SGPortShader *)shader {
    if (!(self = [super initWithFrame:CGRectZero])) return nil;
    _shader = shader;
    if (shader.linePass && [shader.manifest[@"smoothAudio"] isEqual:@YES]) {
        _lyricEnvelope = [NSMutableData dataWithLength:sizeof(SGPortLyricAudio)];
        for (SGPortShaderParam *param in shader.params) {
            if (param.toggle && [param.identifier isEqual:@"visualiser"]) _lyricVisualiser = param;
            if ([param.identifier isEqual:@"response"]) _lyricResponse = param;
            if ([param.identifier isEqual:@"atmosphere"]) _lyricBrightness = param;
        }
    }
    SGAddPlayerStateObserver(self);
    self.userInteractionEnabled = NO;
    self.opaque = NO;
    self.backgroundColor = UIColor.clearColor;
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    if (shader.usesSceneVideo)
        [center addObserver:self selector:@selector(sceneVideoChanged:) name:SGPortSceneVideoChanged object:nil];
    for (NSString *name in @[UIApplicationDidBecomeActiveNotification, UIApplicationWillResignActiveNotification,
                             UIApplicationDidEnterBackgroundNotification, NSProcessInfoPowerStateDidChangeNotification,
                             NSProcessInfoThermalStateDidChangeNotification, UIAccessibilityReduceMotionStatusDidChangeNotification,
                             UISceneWillDeactivateNotification, UISceneDidActivateNotification, UISceneDidEnterBackgroundNotification])
        [center addObserver:self selector:@selector(stateChanged:) name:name object:nil];

    if (!shader.builtInPrism) {
        for (NSString *name in @[SGShaderPortPaletteReadyNotification, SGShaderPortArtworkReadyNotification])
            [center addObserver:self selector:@selector(feedChanged:) name:name object:nil];
    }

    return self;
}

// Defer cold compilation until the host has a window and usable bounds,
// and playback and power policy allow this surface to draw.
- (void)prepareRenderer {
    if (_preparation) return;
    SGShaderPortSpot spot = _shader.spot;
    SGShaderPortPrepare(spot, _shader);
    SGPortPreparation *job = prepared[spot];
    if (!job || job.shader != _shader) return;
    prepared[spot] = nil;
    if (job.renderer) {
        [self compiled:job.renderer];
        return;
    }
    _preparation = job;
    __weak typeof(self) weak = self;
    job.deliver = ^(SGPortRenderer *renderer) { [weak compiled:renderer]; };
}

- (void)fail:(NSString *)message {
    renderFailed(_shader, message);
    [self stop];
    [self.superview setNeedsLayout];
    [self removeFromSuperview];
}

- (void)compiled:(SGPortRenderer *)renderer {
    _preparation = nil;
    if (renderer.problem || !renderer) { [self fail:renderer.problem]; return; }
    _renderer = renderer;
    CAMetalLayer *metal = (CAMetalLayer *)self.layer;
    metal.device = renderer.device;
    metal.pixelFormat = MTLPixelFormatBGRA8Unorm;
    metal.framebufferOnly = !renderer.feedback;
    metal.opaque = NO;
    _started = CACurrentMediaTime();
    NSArray *uses = _shader.manifest[@"uses"];
    if ([uses isKindOfClass:NSArray.class] && [uses containsObject:@"tilt"]) {
        _tilt = [CMMotionManager new];
        _tilt.deviceMotionUpdateInterval = 1./60;
    }
    [self setNeedsLayout];
    [self updateMotion];
}

- (void)stateChanged:(NSNotification *)note {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ [self stateChanged:note]; });
        return;
    }
    if ([note.object isKindOfClass:UIScene.class] && note.object != self.window.windowScene) return;
    // The "will" notifications precede the state property changes. A
    // queued layout or artwork delivery must not restart the display link.
    if ([note.name isEqual:UIApplicationWillResignActiveNotification]) _resigned = YES;
    if ([note.name isEqual:UIApplicationDidBecomeActiveNotification]) _resigned = NO;
    if ([note.name isEqual:UISceneWillDeactivateNotification]) _deactivatingScene = note.object;
    if ([note.name isEqual:UISceneDidActivateNotification]) _deactivatingScene = nil;
    if ([note.name isEqual:UIApplicationDidEnterBackgroundNotification] ||
        [note.name isEqual:UISceneDidEnterBackgroundNotification]) {
        [self holdPresentation];
        [self detachVideo];
        return;
    }
    if ([note.name isEqual:UIAccessibilityReduceMotionStatusDidChangeNotification]) {
        if (UIAccessibilityIsReduceMotionEnabled()) {
            [_tilt stopDeviceMotionUpdates];
            if (_shader.usesSceneVideo) [self detachVideo];
        } else if (_reading && _tilt.deviceMotionAvailable) [_tilt startDeviceMotionUpdates];
        [self wakeFrame];
    }
    [self updateMotion];
}

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gesture shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)other {
    return YES;
}

- (void)recordTap:(UITapGestureRecognizer *)gesture {
    CGPoint p = [gesture locationInView:self];
    if (!_reading || !CGRectContainsPoint(self.bounds,p)) return;
    CFTimeInterval now = CACurrentMediaTime();
    _tapStreak = now-_tapAt < .35 ? _tapStreak+1 : 1;
    _tapAt = now;
    _tapUV = CGPointMake(p.x/self.bounds.size.width,1-p.y/self.bounds.size.height);
    _tapCount++;
    _newTaps++;
}

- (void)readInputs:(BOOL)active {
    if (active == _reading) return;
    _reading = active;
    SGRShaderAudio(active, _renderer.wantsDetailedAudio);
    if (active && _shader.spot == SGShaderPortSpotPlayer &&
        [_shader.manifest[@"uses"] isKindOfClass:NSArray.class] && [_shader.manifest[@"uses"] containsObject:@"touch"]) {
        _tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(recordTap:)];
        _tap.delegate = self;
        _tap.cancelsTouchesInView = NO;
        _tap.delaysTouchesEnded = NO;
        [self.window addGestureRecognizer:_tap];
    } else {
        [_tap.view removeGestureRecognizer:_tap];
        _tap = nil;
    }
    if (active) {
        if (_tilt.deviceMotionAvailable && !UIAccessibilityIsReduceMotionEnabled()) [_tilt startDeviceMotionUpdates];
        if (_scenePlayer && !UIAccessibilityIsReduceMotionEnabled()) {
            _lastSceneSample = CACurrentMediaTime();
            [_scenePlayer play];
        }
    } else {
        [_tilt stopDeviceMotionUpdates];
        // A playback pause freezes the movie at the same frame as the shader.
        // The view still owns the queue until it leaves the screen.
        if (_scenePlayer) [_scenePlayer pause];
        else [self detachVideo];
    }
}

- (void)releaseLyricsCover {
    if (![activeLyrics containsObject:self]) return;
    [activeLyrics removeObject:self];
    for (SGShaderPortView *player in coveredPlayers.allObjects) {
        if (lyricsCoverPlayer(player.window)) continue;
        [coveredPlayers removeObject:player];
        [player wakeFrame]; // Also redraw a paused track once after closing lyrics.
    }
}

- (void)stop {
    _preparation = nil;
    // A tap may have revealed the sleeve immediately before dismissal. Don't
    // carry that GPU state into the next presentation of this player.
    if (_replacesCover) {
        // A CAMetalLayer retains the last presented drawable. Keep it out
        // of the next presentation until the new scene has drawn.
        self.alpha = 0;
        [_renderer resetScene];
        _newTaps = _tapStreak = _tapCount = 0;
        _tapAt = _trackAt = 0;
        _index = 0;
    }
    ShaderHostOwnField(self, nil, NO);
    _ownsField = NO;
    self.hidden = YES;
    if (_shader.spot == SGShaderPortSpotLyrics) [self releaseLyricsCover];
    [_backdrop removeFromSuperlayer];
    _canvas = nil;
    self.replacesCover = NO;
    [self readInputs:NO];
    [coveredPlayers removeObject:self];
    if (_shader.usesSceneVideo) [self detachVideo];
    _retriedScene = NO;
    [_link invalidate];
    _link = nil;
    _frozenAt = 0;
    _interrupted = NO;
    _unavailableSince = 0;
    [_page sg_restoreWords];
    _page = nil;
    _renderer.lines = nil;
}

- (void)setReplacesCover:(BOOL)active {
    if (_replacesCover == active) return;
    _replacesCover = active;
    ShaderHostCoverChanged(self.superview);
    [self.superview setNeedsLayout];
    [self.superview.superview setNeedsLayout];
}

- (BOOL)presentationActive {
    UIScene *scene = self.window.windowScene;
    return !_resigned && UIApplication.sharedApplication.applicationState == UIApplicationStateActive &&
        (!scene || (scene != _deactivatingScene && scene.activationState == UISceneActivationStateForegroundActive));
}

// System sheets, Control Center and the app switcher can all leave the
// player visible. Keep its drawable, backdrop and cover/word masks together.
- (void)holdPresentation {
    _interrupted = YES;
    if (_link && !_link.paused) [self freeze];
}

// Keep the last drawable when paused. Only explicit changes (a skip, newly
// decoded artwork or a resize) need a fresh still before the next play event.
- (void)wakeFrame {
    if (!_link.paused || _interrupted || ![self presentationActive] || [coveredPlayers containsObject:self]) return;
    CFTimeInterval now = CACurrentMediaTime();
    CFTimeInterval held = now - _frozenAt;
    _started += held;
    if (_tapAt) _tapAt += held;
    if (_trackAt) _trackAt += held;
    _lastFrame = now - 1. / _frameRate;
    _frozenAt = 0;
    _link.paused = NO;
}

- (void)freeze {
    [self readInputs:NO];
    _frozenAt = CACurrentMediaTime();
    _link.paused = YES;
}

- (void)feedChanged:(NSNotification *)note {
    dispatch_async(dispatch_get_main_queue(), ^{
        // Keep the last video sample on a paused track.
        if (!self->_renderer.wantsClip || !self->_ownsField) [self wakeFrame];
    });
}

- (void)playerStateDidChange:(SPTPlayerState *)state {
    if (!self.window) return;
    [self updateMotion];
    if (!_link) return;
    if ((!state.isPlaying || state.isPaused) && _ownsField && [_track isEqual:SGURIString(state.track.URI)]) {
        if (!_link.paused) [self freeze];
        return;
    }
    [self wakeFrame];
}

- (void)requestFrameRateForLyrics:(float)lyricHz {
    float rate = MIN(MAX(lyricHz, ceil(_shader.fps ?: 60)), self.window.screen.maximumFramesPerSecond);
    if (NSProcessInfo.processInfo.thermalState >= NSProcessInfoThermalStateFair) rate = MIN(rate, 20.f);
    if (_frameRate != rate) {
        _frameRate = MAX(1.f, rate);
        _link.preferredFrameRateRange = CAFrameRateRangeMake(MIN(lyricHz > 30 ? 30.f : 15.f, _frameRate), _frameRate, _frameRate);
        _tilt.deviceMotionUpdateInterval = 1. / MIN(60.f, _frameRate);
    }
}

- (void)updateMotion {
    SPTPlayerState *state = SGPlayerState();
    if (_shader.problem || !self.window || CGRectIsEmpty(self.bounds) ||
        ShaderHostOffscreen(self.superview) || SGCloverPaused()) {
        [self stop];
        return;
    }
    if (![self presentationActive]) { [self holdPresentation]; return; }
    BOOL resume = _interrupted;
    _interrupted = NO;
    // A frozen lyrics bitmap would cover the user's scrolling or scrubbing.
    if (_shader.spot == SGShaderPortSpotLyrics && (!state.isPlaying || state.isPaused)) {
        [self stop];
        return;
    }
    // Reserve the cover slot before compilation and the first drawable. Keep
    // the usual background until the GPU succeeds. stop also undoes this
    // reservation on failure, offscreen, power changes and deselection.
    if (_shader.workshop && _shader.spot == SGShaderPortSpotPlayer) self.replacesCover = YES;
    if (!_renderer) { [self prepareRenderer]; return; }
    BOOL fresh = !_link;
    if (fresh) {
        self.hidden = NO;
        _lastFrame = CACurrentMediaTime();
        _link = [CADisplayLink displayLinkWithTarget:self selector:@selector(step:)];
        _frameRate = 0;
        _lastLyricBackground = 0;
    }
    [self requestFrameRateForLyrics:_shader.bundledLyricVisualiser ? _frameRate : 0];
    if (fresh) [_link addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
    else if (resume || (_link.paused && !_ownsField && shaderVisible(self.superview))) [self wakeFrame];
}

- (void)didMoveToWindow {
    [super didMoveToWindow];
    if (_shader.backgroundPass && self.window) [self.superview setNeedsLayout];
    [self setNeedsLayout];
    [self updateMotion];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CAMetalLayer *metal = (CAMetalLayer *)self.layer;
    CGFloat scale = (self.window.screen.scale ?: self.contentScaleFactor) * (_shader.scale ?: 1);
    metal.contentsScale = scale;
    CGSize size = self.bounds.size;
    CGSize pixels = CGSizeMake(MAX(1, round(size.width * scale)), MAX(1, round(size.height * scale)));
    if (!CGSizeEqualToSize(metal.drawableSize, pixels)) {
        metal.drawableSize = pixels;
        [self wakeFrame];
    }
    [self updateMotion];
}

- (void)detachOutput {
    if (_output && [_item.outputs containsObject:_output]) [_item removeOutput:_output];
    _output = nil;
    _item = nil;
}

- (void)detachVideo {
    [_loadingScene cancelLoading];
    _loadingScene = nil;
    [_scenePlayer pause];
    for (AVPlayerItem *replica in _replicaOutputs.keyEnumerator) {
        AVPlayerItemVideoOutput *output = [_replicaOutputs objectForKey:replica];
        if ([replica.outputs containsObject:output]) [replica removeOutput:output];
    }
    _replicaOutputs = nil;
    _lastSceneSample = 0;
    [self detachOutput];
    [_sceneLoop disableLooping];
    _sceneLoop = nil;
    _scenePlayer = nil;
    _sceneChecked = NO;
    _renderer.clip = nil;
    if (_video) { CFRelease(_video); _video = NULL; }
    if (_cache) { CFRelease(_cache); _cache = NULL; }
}

- (void)sceneVideoChanged:(NSNotification *)note {
    // A library rescan during export may have replaced the shader instance.
    SGPortShader *changed = note.object;
    if (![changed.identifier isEqual:_shader.identifier]) return;
    _retriedScene = NO;
    [self detachVideo];
    [self wakeFrame];
}

// The stage is between the title and scrubber. Its background belongs behind
// both, so use a separate drawable without moving the interactive lyrics view.
- (id<CAMetalDrawable>)backdropFor:(SGPortFrame *)frame {
    if (!_shader.backgroundPass) return nil;
    UIView *page = self.superview;
    if (!_canvas || _canvas.window != self.window) {
        if (_ownsField) ShaderHostOwnField(self, nil, NO);
        _ownsField = NO;
        [_backdrop removeFromSuperlayer];
        _canvas = SGRShaderLyricsCanvas(page);
    }
    UIView *canvas = _canvas;
    if (!canvas || canvas.window != self.window) return nil;
    if (!_backdrop) {
        _backdrop = [CAMetalLayer layer];
        _backdrop.device = _renderer.device;
        _backdrop.pixelFormat = MTLPixelFormatBGRA8Unorm;
        _backdrop.framebufferOnly = !_renderer.feedback;
        _backdrop.opaque = NO;
    }
    CGRect full = [canvas convertRect:self.window.bounds fromView:self.window];
    if (CGRectIsEmpty(full)) return nil;
    CGSize pixels = CGSizeMake(MAX(1,round(full.size.width*frame->scale)),MAX(1,round(full.size.height*frame->scale)));
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    if (_backdrop.superlayer != canvas.layer) {
        if ([page isDescendantOfView:canvas])
            [canvas.layer insertSublayer:_backdrop atIndex:0];
        else {
            _backdrop.zPosition = 2;
            [canvas.layer addSublayer:_backdrop];
        }
    }
    if (!CGRectEqualToRect(_backdrop.frame,full)) _backdrop.frame = full;
    if (!CGSizeEqualToSize(_backdrop.drawableSize,pixels)) _backdrop.drawableSize = pixels;
    if (_backdrop.hidden) _backdrop.hidden = NO;
    [CATransaction commit];
    id<CAMetalDrawable> drawable = [_backdrop nextDrawable];
    if (!drawable) return nil;
    return drawable;
}

- (void)placeLinesInWindow:(SGPortFrame *)frame {
    UIView *page = self.superview;
    CGPoint offset = CGPointMake(-self.frame.origin.x,-self.frame.origin.y);
    _renderer.stagePixels = CGRectMake(offset.x*frame->scale,offset.y*frame->scale,
                                       page.bounds.size.width*frame->scale,page.bounds.size.height*frame->scale);
    frame->anchor += offset.y;
    UIEdgeInsets safe = self.window.safeAreaInsets;
    frame->safeArea = (simd_float4){safe.top,safe.right,safe.bottom,safe.left};
    for (SGPortLine *item in _renderer.lines) {
        SGPortLineRecord r = item.record;
        r.rect.x += offset.x;
        r.rect.y += offset.y;
        item.record = r;
    }
}

static AVPlayerItemVideoOutput *newVideoOutput(AVPlayerItem *item) {
    AVPlayerItemVideoOutput *output = [[AVPlayerItemVideoOutput alloc] initWithPixelBufferAttributes:@{
        (id)kCVPixelBufferPixelFormatTypeKey:@(kCVPixelFormatType_32BGRA), (id)kCVPixelBufferMetalCompatibilityKey:@YES}];
    [item addOutput:output];
    return output;
}

// AVPlayerLooper queues copies, each of which needs its own output. Prepare
// the upcoming copies before the first frame and again at item changes.
- (void)prepareReplicas {
    for (AVPlayerItem *replica in _sceneLoop.loopingPlayerItems) {
        if (![_replicaOutputs objectForKey:replica])
            [_replicaOutputs setObject:newVideoOutput(replica) forKey:replica];
    }
}

- (void)loadScene:(NSURL *)url {
    AVURLAsset *asset = [AVURLAsset URLAssetWithURL:url options:nil];
    _loadingScene = asset;
    __weak typeof(self) weak = self;
    NSArray *keys = @[@"duration", @"playable", @"tracks"];
    [asset loadValuesAsynchronouslyForKeys:keys completionHandler:^{
        BOOL ready = YES;
        for (NSString *key in keys)
            if ([asset statusOfValueForKey:key error:nil] != AVKeyValueStatusLoaded) ready = NO;
        ready = ready && asset.playable && CMTIME_IS_NUMERIC(asset.duration) &&
            CMTimeGetSeconds(asset.duration) > 0 && [asset tracksWithMediaType:AVMediaTypeVideo].count;
        dispatch_async(dispatch_get_main_queue(), ^{
            SGShaderPortView *view = weak;
            if (!view || view->_loadingScene != asset) return;
            view->_loadingScene = nil;
            if (!ready || !view.window || SGCloverPaused() || UIAccessibilityIsReduceMotionEnabled()) return;
            AVQueuePlayer *player = [AVQueuePlayer new];
            player.muted = YES;
            player.preventsDisplaySleepDuringVideoPlayback = NO;
            player.allowsExternalPlayback = NO;
            view->_scenePlayer = player;
            view->_replicaOutputs = [NSMapTable weakToStrongObjectsMapTable];
            view->_sceneLoop = [AVPlayerLooper playerLooperWithPlayer:player templateItem:[AVPlayerItem playerItemWithAsset:asset]];
            [view prepareReplicas];
            view->_lastSceneSample = CACurrentMediaTime();
            if (view->_reading) [player play];
        });
    }];
}

- (AVPlayerItem *)sceneItem {
    if (!_sceneChecked) {
        _sceneChecked = YES;
        NSURL *url = SGPortSceneVideoURL(_shader);
        if (url) [self loadScene:url];
    }
    if (!_scenePlayer) return nil;
    AVPlayerItem *item = _scenePlayer.currentItem;
    if (_sceneLoop.status == AVPlayerLooperStatusFailed || _scenePlayer.status == AVPlayerStatusFailed ||
        item.status == AVPlayerItemStatusFailed || CACurrentMediaTime() - _lastSceneSample > 3.0) {
        // Recover once from a stalled decoder, then keep the built-in scene.
        // A normal Spotify pause resets the sample clock on resume.
        [self detachVideo];
        _sceneChecked = _retriedScene;
        _retriedScene = YES;
        return nil;
    }
    return item;
}

- (void)videoAt:(CFTimeInterval)time {
    BOOL local = _shader.usesSceneVideo;
    AVPlayerItem *item = local ? [self sceneItem] : SGRShaderMotionItem();
    if (local && !item) return;
    if (_item != item || (!item && _output)) {
        if (!local) [self detachVideo];
        if (!item) return;
        if (!_cache && CVMetalTextureCacheCreate(NULL,NULL,_renderer.device,NULL,&_cache) != kCVReturnSuccess) {
            [self detachVideo];
            _sceneChecked = local;
            return;
        }
        _item = item;
        if (local) {
            [self prepareReplicas];
            _output = [_replicaOutputs objectForKey:item];
            if (!_output) {
                _output = newVideoOutput(item);
                [_replicaOutputs setObject:_output forKey:item];
            }
        } else _output = newVideoOutput(item);
    }
    if (!_output) return;
    CMTime when = [_output itemTimeForHostTime:time];
    if (!CMTIME_IS_NUMERIC(when) || ![_output hasNewPixelBufferForItemTime:when]) return;
    CVPixelBufferRef pixels = [_output copyPixelBufferForItemTime:when itemTimeForDisplay:NULL];
    if (!pixels) return;
    CVMetalTextureRef next = NULL;
    if (CVMetalTextureCacheCreateTextureFromImage(NULL,_cache,pixels,NULL,MTLPixelFormatBGRA8Unorm,
        CVPixelBufferGetWidth(pixels),CVPixelBufferGetHeight(pixels),0,&next) == kCVReturnSuccess) {
        if (_video) CFRelease(_video);
        if (local) _lastSceneSample = CACurrentMediaTime();
        _video = next;
        _renderer.clip = CVMetalTextureGetTexture(next);
    }
    CVPixelBufferRelease(pixels);
}

- (void)audio:(SGPortFrame *)frame at:(CFTimeInterval)now {
    float bands[SGPortBands];
    uint64_t analysis = SGRSpectrumRead(bands);
    if (_shader.builtInPrism) {
        if (analysis != _analysis && frame->playing) {
            _analysis = analysis;
            _sampleAt = now;
            _levels[0] = 0;
            for (int i=0; i<8; i++) _levels[0] += fmaxf(0,(bands[i]+60)/60)/8;
        } else if (!frame->playing || now-_sampleAt > .1) {
            _levels[0] *= .88f;
        }
        frame->bass = MIN(1,_levels[0]);
        return;
    }
    if (analysis != _analysis && frame->playing) {
        _analysis = analysis;
        _sampleAt = now;
        if (_renderer.wantsDetailedAudio) SGRSpectrumShaderRead(_spectrum,_wave,_keys);
        memset(_levels,0,sizeof(_levels));
        for (int i=0; i<SGPortBands; i++) _levels[i/8] += fmaxf(0,(bands[i]+60)/60)/8;
        float kick = _levels[0];
        if (kick > .12 && kick > _average*1.25 && now-_beatAt > .27) {
            double interval = now-_beatAt;
            if (interval < 1.1) _bpm = _bpm ? _bpm*.8+12/interval : 60/interval;
            _beatAt = now;
            _pulse = 1;
            _beats++;
        }
        _average += (kick-_average)*.12f;
    } else if (!frame->playing || now-_sampleAt > .1) {
        for (int i=0; i<3; i++) _levels[i] *= .88f;
        if (_renderer.wantsDetailedAudio) {
            for (int i=0; i<128; i++) _spectrum[i] *= .88f;
            memset(_wave,0,sizeof(_wave));
            memset(_keys,0,sizeof(_keys));
        }
    }
    frame->bass = MIN(1,_levels[0]);
    frame->mid = MIN(1,_levels[1]);
    frame->treble = MIN(1,_levels[2]);
    frame->bpm = _bpm;
    frame->beat = _pulse;
    frame->beatCount = _beats;
    frame->beatPhase = fmin(1,(now-_beatAt)*_bpm/60);
    frame->beatConfidence = _bpm && frame->playing ? fmax(0,1-fmax(0,now-_beatAt-60/_bpm)) : 0;
    _pulse *= expf(-frame->delta*6);
    if (_renderer.wantsDetailedAudio) {
        memcpy(frame->keys,_keys,sizeof(_keys));
        if (_lyricEnvelope) {
            SGPortLyricAudio *light = _lyricEnvelope.mutableBytes;
            if (!frame->index) memset(light, 0, sizeof(*light));
            SGPortSmoothLyrics(light, frame->delta, frame->bass, frame->mid, _spectrum, _wave);
            frame->bass = light->bass;
            frame->mid = light->mid;
            [_renderer takeSound:light->spectrum wave:light->wave];
        } else {
            [_renderer takeSound:_spectrum wave:_wave];
        }
    }
}

- (void)updateLyrics:(SGPortFrame *)frame at:(CFTimeInterval)now {
    NSString *track = SGKaraokePlayingTrack();
    NSArray<SGKaraokeLine *> *lines = track ? SGKaraokeLinesForTrack(track) : nil;
    if (_renderer.wantsLyrics && frame->playing && track && !lines && now >= _askLyricsAt) {
        _askLyricsAt = now+5;
        if (!SGKaraokeLooking(track)) SGKaraokeRequestLyrics(track);
        lines = SGKaraokeLinesForTrack(track);
    }
    // Sample once so uniforms and the text texture agree across a handoff.
    // The shared clock invalidates on seeks, overlaps and sheet replacement.
    SGKaraokeTiming timing = SGKaraokePublishedTiming(lines);
    NSInteger ms = SGKaraokePositionMs();
    frame->lineCount = lines.count;
    if (ms >= 0) {
        ms -= SGKaraokeDelayMs();
        if (_renderer.wantsLyrics) frame->position = MAX(0, ms) * .001;
        if (timing != SGKaraokeTimingNone) {
            NSInteger until;
            NSInteger index = SGKaraokePublishedLead(lines, ms, &until);
            frame->focusLine = index;
            if (index >= 0) frame->sinceLine = MAX(0, ms - lines[index].start) * .001;
            if (index + 1 < frame->lineCount) frame->nextLineIn = MAX(0, lines[index + 1].start - ms) * .001;
        }
    }
    // A paused skip can still replace or clear the previous track's texture.
    if (!_renderer.wantsLyrics) return;
    NSInteger focus = frame->focusLine;
    if (!_renderer.wantsWordAtlas) {
        SGKaraokeLine *line = (NSUInteger)focus < lines.count ? lines[focus] : nil;
        if (line != _line) {
            _line = line;
            [_renderer takeLyrics:line ? SGKaraokeLineText(line) : nil];
        }
        return;
    }
    if (_lyricSource == lines && _lyricFocus == focus) return;
    _lyricSource = lines;
    _lyricFocus = focus;
    if (!lines.count || timing == SGKaraokeTimingNone) {
        [_renderer takeLyricRows:nil timing:0];
        return;
    }
    NSMutableArray *rows = [NSMutableArray array];
    for (NSInteger i=focus-1; i<=focus+2; i++) {
        NSMutableArray *row = [NSMutableArray array];
        [rows addObject:row];
        if ((NSUInteger)i >= lines.count) continue;
        SGKaraokeLine *line = lines[i];
        for (SGKaraokeWord *word in line.words) {
            SGPortWord *w = [SGPortWord new];
            w.text = word.text;
            w.flags = word.joined;
            w.start = word.start*.001;
            w.end = MAX(word.start+1,word.end)*.001;
            [row addObject:w];
        }
    }
    [_renderer takeLyricRows:rows timing:timing == SGKaraokeTimingWords ? 2 : 1];
}

- (void)step:(CADisplayLink *)link {
    if (link != _link) return;
    if (!self.window || CGRectIsEmpty(self.bounds) || _shader.problem || ShaderHostOffscreen(self.superview)) {
        [self stop];
        return;
    }
    if (_interrupted || ![self presentationActive]) { [self holdPresentation]; return; }
    SPTPlayerState *state = SGPlayerState();
    BOOL playing = state.isPlaying && !state.isPaused;
    if (!playing) {
        // Allow one draw for this change, even when opened on a paused track.
        // Park before any early return so hidden surfaces cannot keep polling.
        [self freeze];
    }
    if (!shaderVisible(self.superview)) {
        if (_ownsField) ShaderHostOwnField(self, nil, NO);
        _ownsField = NO;
        // The player may be transparent for the opening transition. Keep
        // its cover masked until the host actually moves offscreen.
        if (_shader.spot == SGShaderPortSpotLyrics) [self releaseLyricsCover];
        if (_backdrop && !_backdrop.hidden) _backdrop.hidden = YES;
        [self readInputs:NO];
        return;
    }
    CFTimeInterval now = CACurrentMediaTime();
    if (_shader.spot == SGShaderPortSpotPlayer) {
        BOOL pausedForLyrics = lyricsCoverPlayer(self.window);
        if (self.hidden != pausedForLyrics) self.hidden = pausedForLyrics;
        if (pausedForLyrics) {
            if (!coveredPlayers) coveredPlayers = [NSHashTable weakObjectsHashTable];
            [coveredPlayers addObject:self];
            [self freeze];
            return;
        }
    }
    // The system already paces lyric frames. A second wall-clock filter
    // drops a full frame whenever the preceding callback arrived late.
    BOOL lyricPlanes = _shader.bundledLyricVisualiser && _shader.backgroundPass;
    if (!lyricPlanes && playing && now - _lastFrame < .92 / _frameRate) return;
    CAMetalLayer *metal = (CAMetalLayer *)self.layer;
    SGPortFrame frame = SGPortSnapshot(self.bounds.size, metal.contentsScale);
    // A static colour wash still follows the vocal clock without owning an audio tap.
    BOOL needsAudio = !_lyricVisualiser || _lyricVisualiser.value > .5f;
    if (_shader.bundledLyricVisualiser && _lyricVisualiser && _lyricResponse && _lyricBrightness)
        needsAudio = SGPortLyricNeedsAudio(frame.reduceMotion, _lyricVisualiser.value,
                                           _lyricResponse.value, _lyricBrightness.value);
    [self readInputs:playing && needsAudio];
    frame.delta = MIN(.1, now - _lastFrame);
    frame.time = now - _started;
    frame.index = _index;
    _lastFrame = now;
    SGShaderPortFeed *feed = SGShaderPortCurrentFeed();
    SPTPlayerTrack *track = SGPlayerState().track;
    NSString *uri = SGURIString(track.URI);
    if (!_trackAt || (uri != _track && ![uri isEqual:_track])) {
        _track = uri;
        _askLyricsAt = 0;
        _lyricSource = nil;
        _lyricFocus = NSIntegerMin;
        _trackAt = now;
        _beatAt = _average = _bpm = _pulse = _beats = 0;
        _index = frame.index = 0;
        // Artwork and text must move to the same track, including on quick skips.
        if (!_shader.builtInPrism) ShaderHostRefreshFeed();
    }
    frame.sinceTrackChange = now-_trackAt;
    frame.tapX = _tapUV.x;
    frame.tapY = _tapUV.y;
    frame.tapAge = now-_tapAt;
    frame.tapStreak = _tapStreak;
    frame.tapCount = _tapCount;
    frame.newTaps = _newTaps;
    _newTaps = 0;
    if (frame.playing) _motion += frame.delta*(1+_pulse*.5f);
    frame.motion = _motion;
    UIEdgeInsets safe = self.safeAreaInsets;
    frame.safeArea = (simd_float4){safe.top,safe.right,safe.bottom,safe.left};
    if (!_shader.builtInPrism && _shader.spot == SGShaderPortSpotPlayer) {
        CGRect cover = SGRShaderCover(self);
        if (!CGRectIsNull(cover) && !CGRectIsEmpty(cover)) {
            frame.focusX = CGRectGetMidX(cover)/frame.size.width;
            frame.focusY = 1-CGRectGetMidY(cover)/frame.size.height;
            frame.focusRadius = cover.size.width/MIN(frame.size.width,frame.size.height);
        }
    }
    CMDeviceMotion *motion = _tilt.deviceMotion;
    if (motion && !frame.reduceMotion) {
        frame.tiltX = motion.gravity.x;
        frame.tiltY = motion.gravity.y;
        CMRotationRate rate = motion.rotationRate;
        frame.gyro = (simd_float4){rate.x,rate.y,rate.z,0};
    }
    if (!_shader.builtInPrism) [_renderer takeFeed:feed];
    if (playing && _renderer.wantsClip) {
        if (_shader.usesSceneVideo && frame.reduceMotion) {
            if (_scenePlayer || _loadingScene) [self detachVideo];
        } else [self videoAt:link.targetTimestamp];
    }
    // The three built-in visualisers already receive the page's live focus,
    // word clocks and scroll positions in sg_shaderLines:device:frame:.
    if (_renderer.wantsLyrics || (_shader.spot == SGShaderPortSpotLyrics && !_shader.bundledLyricVisualiser))
        [self updateLyrics:&frame at:now];
    frame.displayTarget = link.targetTimestamp;
    // Keep the previous background drawable on screen between its normal
    // ticks. The text can glide at the page rate without another audio
    // read, full-screen upscale or background presentation.
    frame.lyricTextOnly = lyricPlanes && _ownsField && _index && !_backdrop.hidden &&
        _backdrop.superlayer && _canvas.window == self.window &&
        CGSizeEqualToSize(_backdrop.drawableSize, metal.drawableSize) &&
        SGPortReuseLyricBackground(_lastLyricBackground, frame.displayTarget, _shader.fps);
    if (needsAudio && !frame.lyricTextOnly) {
        if (lyricPlanes && _lastLyricBackground > 0 && frame.displayTarget > _lastLyricBackground)
            frame.delta = MIN(.1, frame.displayTarget - _lastLyricBackground);
        [self audio:&frame at:now];
    }
    id<CAMetalDrawable> drawable = [metal nextDrawable];
    if (!drawable) {
        // A transient shortage during presentation can clear on the next
        // frame. Don't poll an unavailable surface for the entire song.
        if (!_unavailableSince) _unavailableSince = now;
        if (now - _unavailableSince > 2) [self fail:@"Metal could not display the effect."];
        else if (!playing) [self wakeFrame];
        return;
    }
    _unavailableSince = 0;
    id<CAMetalDrawable> background = frame.lyricTextOnly ? nil : [self backdropFor:&frame];
    // The full-size opaque pass must never land in front of the player controls,
    // even during presentation when the background field has not attached yet.
    if (_shader.backgroundPass && !background && !frame.lyricTextOnly) {
        if (!_backdrop.superlayer) {
            [_page sg_restoreWords];
            _page = nil;
        }
        return;
    }
    if (_shader.linePass) {
        _page = (id)self.superview;
        _renderer.lines = [_page sg_shaderLines:_shader device:_renderer.device frame:&frame];
        if (background || frame.lyricTextOnly) [self placeLinesInWindow:&frame];
        if (lyricPlanes) [self requestFrameRateForLyrics:frame.lyricHz];
    }
    _renderer.backdrop = background.texture;
    id<MTLCommandBuffer> command = [_renderer draw:frame into:drawable.texture opaque:NO];
    _renderer.backdrop = nil;
    if (!command) { [self fail:@"Could not encode the Metal frame."]; return; }
    if (_shader.spot == SGShaderPortSpotLyrics) {
        if (!activeLyrics) activeLyrics = [NSHashTable weakObjectsHashTable];
        [activeLyrics addObject:self];
    }
    __weak SGShaderPortView *weak = self;
    __weak CADisplayLink *session = link;
    BOOL first = _index++ == 0;
    BOOL takeField = !_ownsField && (!_shader.linePass || background);
    CVMetalTextureRef held = _video ? (CVMetalTextureRef)CFRetain(_video) : NULL;
    [command addCompletedHandler:^(id<MTLCommandBuffer> result) {
        if (held) CFRelease(held);
        if (result.status == MTLCommandBufferStatusError) {
            NSString *error = result.error.localizedDescription;
            dispatch_async(dispatch_get_main_queue(), ^{
                SGShaderPortView *view = weak;
                if (view && view->_link && view->_link == session) [view fail:error];
            });
        } else if (first || takeField) {
            dispatch_async(dispatch_get_main_queue(), ^{
                SGShaderPortView *view = weak;
                if (!view || !view->_link || view->_link != session) return;
                if (takeField && view.window && !view.hidden && shaderVisible(view.superview) && !ShaderHostOffscreen(view.superview)) {
                    if (view.replacesCover) view.alpha = 1;
                    ShaderHostOwnField(view, view.shader.backgroundPass ? view->_canvas : view.superview,
                        view->_renderer.wantsClip && !view.shader.usesSceneVideo);
                    view->_ownsField = YES;
                }
                if (first) SGLog(@"shader port: first frame %@ on %@", weak.shader.identifier, NSStringFromClass(weak.superview.class));
            });
        }
    }];
    if (background) {
        [command presentDrawable:background];
        if (lyricPlanes) _lastLyricBackground = frame.displayTarget;
    }
    [command presentDrawable:drawable];
    [command commit];
}

- (void)dealloc {
    [self detachVideo];
    [_tap.view removeGestureRecognizer:_tap];
    [_backdrop removeFromSuperlayer];
    [NSNotificationCenter.defaultCenter removeObserver:self];
    [_link invalidate];
}
@end

// A field, the fullscreen page and a landscape window can coexist. Never reparent the same
// CAMetalLayer among them. Remember even the hosts with no pick so enabling applies immediately.
static char kViewKey, kSpotKey, kTopKey;
BOOL SGShaderPortReplacesCover(UIView *host) {
    SGShaderPortView *view = objc_getAssociatedObject(host, &kViewKey);
    return view.replacesCover;
}
static NSHashTable<UIView *> *hosts;

void SGShaderPortAttach(UIView *host, SGShaderPortSpot spot, BOOL onTop) {
    if (!host) return;
    if (!hosts) {
        hosts = [NSHashTable weakObjectsHashTable];
        [NSNotificationCenter.defaultCenter addObserverForName:SGShaderPortDidChangeNotification object:nil queue:nil
            usingBlock:^(NSNotification *note) {
                dispatch_block_t refresh = ^{
                    NSNumber *changed = note.object;
                    [UIView performWithoutAnimation:^{
                        for (UIView *view in hosts.allObjects) {
                            NSNumber *spot = objc_getAssociatedObject(view, &kSpotKey);
                            BOOL field = [objc_getAssociatedObject(view, &kTopKey) boolValue];
                            if (changed && ![spot isEqual:changed] && !(field &&
                                (changed.integerValue == SGShaderPortSpotPlayer || changed.integerValue == SGShaderPortSpotLyrics))) continue;
                            // A detached landscape controller may not lay out again.
                            // Release masks and audio immediately while its host still exists.
                            SGShaderPortView *effect = objc_getAssociatedObject(view, &kViewKey);
                            if (effect && (!SGShaderPortOn() || effect.shader != SGShaderPortPick(effect.shader.spot))) {
                                [effect stop];
                                [effect removeFromSuperview];
                                objc_setAssociatedObject(view, &kViewKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                            }
                            [view setNeedsLayout];
                            if (field) [view.superview setNeedsLayout];
                            if (view.window) {
                                if (field) [view.superview layoutIfNeeded];
                                [view layoutIfNeeded];
                            }
                        }
                    }];
                };
                if (NSThread.isMainThread) refresh();
                else dispatch_async(dispatch_get_main_queue(), refresh);
            }];
    }
    if (![objc_getAssociatedObject(host, &kSpotKey) isEqual:@(spot)]) {
        [hosts addObject:host];
        objc_setAssociatedObject(host, &kSpotKey, @(spot), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(host, &kTopKey, @(onTop), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    SGPortShader *pick = SGShaderPortOn() ? SGShaderPortPick(spot) : nil;
    if (pick.linePass != [host conformsToProtocol:@protocol(SGPortLyricsHost)]) pick = nil;
    SGShaderPortView *view = objc_getAssociatedObject(host, &kViewKey);
    if (view.shader != pick || (view && view.superview != host)) {
        [view stop];
        [view removeFromSuperview];
        view = pick ? [[SGShaderPortView alloc] initWithShader:pick] : nil;
        if (pick.problem) view = nil;
        objc_setAssociatedObject(host, &kViewKey, view, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        if (view) {
            SGLog(@"shader port: attaching %@ to %@", pick.identifier, NSStringFromClass(host.class));
            // The visualizer can bring itself to the front every layout. Avoid a reorder loop.
            if (onTop) view.layer.zPosition = 1;
            if (onTop) [host addSubview:view];
            else [host insertSubview:view atIndex:0];
        }
    }
    if (!view) return;
    CGRect frame = host.bounds;
    if (pick.backgroundPass && host.window) {
        frame = [host convertRect:host.window.bounds fromView:host.window];
    } else if (onTop && host.window) frame.size.height = host.window.bounds.size.height;
    if (!CGRectEqualToRect(view.frame, frame)) view.frame = frame;
    [view updateMotion];
    if (!onTop && host.subviews.firstObject != view) [host sendSubviewToBack:view];
}
