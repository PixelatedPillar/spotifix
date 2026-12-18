// Adapted from SpyGdev/Clover for Spotifix on 2026-12-15. GPL-3.0, see README.md.
#import "SGCloverHost.h"
#import "Shared/ShaderPort/SGPortLyricMotion.h"
#import "Redesigned/Lyrics/SGRKaraokeInternal.h"

// Keep all private layout reads here. Both releases keep the same lyric model
// and visible rows; Retrine exposes the word views as an ivar rather than a getter.
// Match SGRKaraokeView's resting anchor and scroll-edge fade.
static const CGFloat SGRCloverAnchor = 0.28, SGRCloverEdgeFade = 0.1;

@interface ShaderHostAtlas : NSObject
@property (nonatomic, strong) SGPortLine *texture;
@property (nonatomic, strong) NSMapTable<UIView *, CALayer *> *masks;
@property (nonatomic, weak) SGKaraokeLine *line;
@property (nonatomic, copy) NSArray<SGPortWord *> *words;
@property (nonatomic) CGSize size;
@property (nonatomic) CGFloat em, scale;
@property (nonatomic) BOOL estimate;
@property (nonatomic) NSUInteger layout;
@end
@implementation ShaderHostAtlas
@end

@interface ShaderHostLyricsState : NSObject
@property (nonatomic, strong) SGPortShader *shader;
@property (nonatomic, strong) NSMapTable<UIView *, ShaderHostAtlas *> *atlases;
@property (nonatomic) NSUInteger layout;
@end
@implementation ShaderHostLyricsState
@end

static char stateKey;
static void (*originalLayout)(UIView *, SEL);
static NSOperationQueue *atlasQueue;

static void restorePrimary(ShaderHostAtlas *entry) {
    for (UIView *word in entry.masks) {
        if (word.layer.mask == [entry.masks objectForKey:word]) word.layer.mask = nil;
    }
    entry.masks = nil;
}

static void restoreWords(UIView *page, __unused SEL cmd) {
    ShaderHostLyricsState *state = objc_getAssociatedObject(page, &stateKey);
    for (ShaderHostAtlas *entry in state.atlases.objectEnumerator) restorePrimary(entry);
    objc_setAssociatedObject(page, &stateKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static NSArray<UIView *> *wordViews(UIView *row) {
    id words = ShaderHostObject(row, "_lyricWords");
    return [words isKindOfClass:NSArray.class] ? words : nil;
}

static CGRect wordBox(UIView *view) {
    CGSize size = view.bounds.size;
    return CGRectMake(view.center.x - size.width / 2, view.center.y - size.height / 2, size.width, size.height);
}

static BOOL matchesLayout(ShaderHostAtlas *entry, NSArray<UIView *> *views, SGKaraokeLine *line) {
    if (entry.words.count != views.count || views.count != line.words.count) return NO;
    for (NSUInteger i = 0; i < views.count; i++) {
        if (entry.masks && (![entry.masks objectForKey:views[i]] ||
                            views[i].layer.mask != [entry.masks objectForKey:views[i]])) return NO;
        if (!CGRectEqualToRect(entry.words[i].bounds, wordBox(views[i])) ||
            ![entry.words[i].text isEqual:line.words[i].text]) return NO;
    }
    return YES;
}

static void prepareAtlas(ShaderHostLyricsState *state, UIView *row, NSArray<UIView *> *views,
                         SGKaraokeLine *line, id<MTLDevice> device, CGFloat em, CGFloat scale, BOOL estimate) {
    if (CGRectIsEmpty(row.bounds) || em <= 0 || !views.count || views.count != line.words.count || views.count > 255) return;
    BOOL rtl = SGRKaraokeReadsRightToLeft(SGKaraokeLineText(line));
    BOOL timed = line.timing == SGKaraokeTimingWords || (line.timing == SGKaraokeTimingLine && estimate);
    NSMutableArray<SGPortWord *> *words = [NSMutableArray arrayWithCapacity:views.count];
    for (NSUInteger index = 0; index < views.count; index++) {
        UIView *view = views[index];
        SGKaraokeWord *source = line.words[index];
        SGPortWord *word = [SGPortWord new];
        word.text = source.text;
        word.bounds = wordBox(view);
        if (CGRectIsEmpty(word.bounds) && source.text.length) return;
        word.start = timed ? (source.start - line.start) * .001 : 0;
        word.end = timed ? (source.end - line.start) * .001 : 0;
        word.flags = (source.joined ? 1 : 0) | (line.timing == SGKaraokeTimingLine ? 2 : 0) |
                     (rtl ? 4 : 0) | (line.timing == SGKaraokeTimingNone ? 8 : 0);
        [words addObject:word];
    }
    CGSize size = row.bounds.size;
    ShaderHostAtlas *entry = [ShaderHostAtlas new];
    entry.line = line;
    entry.words = words;
    entry.size = size;
    entry.em = em;
    entry.scale = scale;
    entry.estimate = estimate;
    entry.layout = state.layout;
    [state.atlases setObject:entry forKey:row];
    NSDictionary *manifest = state.shader.manifest;
    __weak UIView *owner = row;
    __weak ShaderHostLyricsState *cache = state;
    [atlasQueue addOperationWithBlock:^{
        if (!owner || !cache) return;
        SGPortLine *atlas = [[SGPortLine alloc] initWithDevice:device words:words size:size em:em scale:scale manifest:manifest];
        dispatch_async(dispatch_get_main_queue(), ^{
            UIView *view = owner;
            // A newer layout or pick may have replaced this request in flight.
            if (!view || [cache.atlases objectForKey:view] != entry) return;
            if (atlas) entry.texture = atlas;
            else [cache.atlases removeObjectForKey:view];
        });
    }];
}

static NSArray<SGPortLine *> *shaderLines(UIView *page, SEL cmd, SGPortShader *shader, id<MTLDevice> device, SGPortFrame *frame) {
    ShaderHostLyricsState *state = objc_getAssociatedObject(page, &stateKey);
    if (state.shader != shader) {
        restoreWords(page, cmd);
        state = [ShaderHostLyricsState new];
        state.shader = shader;
        state.atlases = [NSMapTable weakToStrongObjectsMapTable];
        objc_setAssociatedObject(page, &stateKey, state, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    NSDictionary<NSNumber *, UIView *> *shown = ShaderHostObject(page, "_shown");
    NSArray<SGKaraokeLine *> *lines = ShaderHostObject(page, "_lines");
    UIScrollView *scroll = ShaderHostObject(page, "_scroll");
    if (![shown isKindOfClass:NSDictionary.class] || ![lines isKindOfClass:NSArray.class] ||
        ![scroll isKindOfClass:UIScrollView.class]) return @[];
    BOOL plain = ShaderHostBool(page, "_plain");
    BOOL browsing = ShaderHostBool(page, "_browsing");
    BOOL estimate = ShaderHostBool(page, "_sweepsEstimates");
    NSInteger ms = SGKaraokePositionMs();
    frame->lineCount = lines.count;
    frame->focusLine = ShaderHostInteger(page, "_focus", -1);
    frame->inBreak = ShaderHostInteger(page, "_openBreak", -1) >= 0;
    frame->em = ShaderHostFloat(page, "_fontSize", 32);
    frame->margin = ShaderHostFloat(page, "_margin", 24);
    CGFloat anchor = ShaderHostFloat(page, "_anchorTop", 0);
    frame->anchor = anchor > 0 ? anchor : page.bounds.size.height * SGRCloverAnchor;
    frame->timing = plain ? 0 : lines.firstObject.timing == SGKaraokeTimingWords ? 2 : 1;
    BOOL live = shader.bundledLyricVisualiser && !frame->reduceMotion;
    BOOL gliding = scroll.dragging || scroll.decelerating;
    BOOL sweeping = NO;
    if (!plain && ms >= 0) {
        double position = ms - SGKaraokeDelayMs();
        if (live) {
            position = SGPortLyricPosition(position, ShaderHostFloat(page, "_clock", position),
                ShaderHostFloat(page, "_clockTime", 0), frame->displayTarget, frame->rate,
                ShaderHostFloat(page, "_stillSince", 0) != 0, ShaderHostFloat(page, "_seekAt", 0) != 0);
        }
        frame->position = position * .001;
    }
    NSMutableArray<SGPortLine *> *result = [NSMutableArray array];
    CALayer *scrollLayer = scroll.layer.presentationLayer ?: scroll.layer;
    CGFloat height = page.bounds.size.height;
    for (NSNumber *key in [shown.allKeys sortedArrayUsingSelector:@selector(compare:)]) {
        NSUInteger index = key.unsignedIntegerValue;
        UIView *row = shown[key];
        if (index >= lines.count || ![row respondsToSelector:@selector(line)]) continue;
        SGKaraokeLine *line = [(SGRKaraokeLineView *)row line];
        CALayer *layer = row.layer.presentationLayer ?: row.layer;
        CGRect rect = CGRectOffset(layer.frame, -scrollLayer.bounds.origin.x, -scrollLayer.bounds.origin.y);
        if (!CGRectIntersectsRect(CGRectInset(page.bounds, 0, -height * .25), rect)) continue;
        ShaderHostAtlas *entry = [state.atlases objectForKey:row];
        if (entry && (entry.line != line || !CGSizeEqualToSize(entry.size, row.bounds.size) ||
                      entry.em != frame->em || entry.scale != frame->scale || entry.estimate != estimate ||
                      (entry.layout != state.layout && !matchesLayout(entry, wordViews(row), line)))) {
            restorePrimary(entry);
            [state.atlases removeObjectForKey:row];
            entry = nil;
        }
        entry.layout = state.layout;
        SGPortLine *atlas = entry.texture;
        if (!atlas) {
            if (!entry) prepareAtlas(state, row, wordViews(row), line, device, frame->em, frame->scale, estimate);
            continue;
        }
        // The atlas contains only the primary words. Leave translation, reading,
        // notes and backing vocals visible in their native sibling views.
        if (!entry.masks) {
            NSArray<UIView *> *words = wordViews(row);
            if (words.count != entry.words.count) continue;
            BOOL owned = NO;
            for (UIView *word in words) if (word.layer.mask) { owned = YES; break; }
            if (owned) continue; // Never replace another effect's mask.
            entry.masks = [NSMapTable weakToStrongObjectsMapTable];
            for (UIView *word in words) {
                CALayer *mask = [CALayer layer];
                [entry.masks setObject:mask forKey:word];
                word.layer.mask = mask;
            }
        }
        SGPortLineRecord record = atlas.record;
        record.rect = (simd_float4){rect.origin.x, rect.origin.y, rect.size.width, rect.size.height};
        record.scale = rect.size.width / MAX(1, row.bounds.size.width);
        record.index = index;
        record.distance = plain ? 0 : (NSInteger)index - frame->focusLine;
        record.singing = plain || (frame->position * 1000 >= line.start && frame->position * 1000 < line.end);
        record.opacity = plain || browsing || record.singing ? 1 : .55;
        CGFloat edge = MIN(CGRectGetMaxY(rect), height - CGRectGetMinY(rect));
        record.fade = fmax(0, fmin(1, edge / MAX(1, height * SGRCloverEdgeFade)));
        record.start = line.start * .001;
        record.end = MAX(line.end, line.start + 1) * .001;
        record.sungEnd = SGKaraokeSungEnd(line) * .001;
        record.prevEnd = index > 0 ? lines[index - 1].end * .001 : 0;
        record.nextStart = index + 1 < lines.count ? lines[index + 1].start * .001 : record.end;
        record.blur = [row respondsToSelector:@selector(blur)] ? [(SGRKaraokeLineView *)row blur] : 0;
        if (record.align != .5) record.align = [row respondsToSelector:@selector(right)] && [(SGRKaraokeLineView *)row right];
        record.side = line.align;
        record.lineTiming = line.timing == SGKaraokeTimingWords ? 2 : plain ? 0 : 1;
        record.seed = ((line.start * 2654435761u + index) & 0xffff) / 65536.f;
        if (live && !plain) {
            double age = frame->position - record.start, duration = record.end - record.start;
            gliding |= age >= -.42 && age < .72;
            sweeping |= SGPortLyricMoving(age, duration,
                line.timing == SGKaraokeTimingWords || (line.timing == SGKaraokeTimingLine && estimate));
        }
        atlas.record = record;
        [atlas updateAt:plain ? 0 : frame->position];
        [result addObject:atlas];
    }
    if (live && (gliding || sweeping)) {
        float preferred = lyricsFrameRate().preferred;
        frame->lyricHz = gliding ? preferred : MIN(preferred, 60.f);
    }
    return result;
}

static void layout(UIView *page, SEL cmd) {
    originalLayout(page, cmd);
    ShaderHostLyricsState *state = objc_getAssociatedObject(page, &stateKey);
    state.layout++;
    if (ShaderHostIsFullLyrics(page) && !ShaderHostObject(page, "_sample"))
        SGShaderPortAttach(page, SGShaderPortSpotLyrics, NO);
}

void ShaderHostInstallLyrics(void) {
    if (!SGRedesignedUI()) return;
    Class page = NSClassFromString(@"SGRKaraokeView");
    if (!page || !class_getInstanceVariable(page, "_shown") || !class_getInstanceVariable(page, "_scroll")) return;
    if (!class_addMethod(page, @selector(sg_restoreWords), (IMP)restoreWords, "v@:") ||
        !class_addMethod(page, @selector(sg_shaderLines:device:frame:), (IMP)shaderLines, "@@:@@^v")) return;
    class_addProtocol(page, @protocol(SGPortLyricsHost));
    atlasQueue = [NSOperationQueue new];
    atlasQueue.maxConcurrentOperationCount = 2;
    atlasQueue.qualityOfService = NSQualityOfServiceUserInitiated;
    ShaderHostHook(page, @selector(layoutSubviews), (IMP)layout, (IMP *)&originalLayout);
}
