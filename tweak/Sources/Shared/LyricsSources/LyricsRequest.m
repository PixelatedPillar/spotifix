#import "LyricsSources.h"
#import "RetryAfter.h"
#import <os/lock.h>

@interface SGLyricsHostLimit : NSObject
@property (nonatomic) NSTimeInterval until;
@property (nonatomic) BOOL originUnavailable;
@end
@implementation SGLyricsHostLimit
@end

static os_unfair_lock sg_hostRateLimitLock = OS_UNFAIR_LOCK_INIT;
static NSMutableDictionary<NSString *, SGLyricsHostLimit *> *sg_hostRateLimits;
static const NSUInteger kMaxRateLimitedHosts = 64;

// Standalone host checks that omit Core/SGOptionalWork.m link against this fallback.
__attribute__((weak)) BOOL SGOptionalWorkPathKnownUnsatisfied(void) { return NO; }

static NSString *normalizedHost(NSString *host) {
    NSString *lower = host.lowercaseString;
    return lower.length ? lower : nil;
}

static void noteHostRateLimit(NSString *host, NSTimeInterval until, BOOL originUnavailable) {
    NSString *key = normalizedHost(host);
    if (!key || until <= 0) return;
    NSTimeInterval now = NSDate.date.timeIntervalSince1970;
    if (until <= now) return;
    os_unfair_lock_lock(&sg_hostRateLimitLock);
    if (!sg_hostRateLimits) sg_hostRateLimits = [NSMutableDictionary dictionary];
    for (NSString *existing in [sg_hostRateLimits.allKeys copy]) {
        if (sg_hostRateLimits[existing].until <= now) [sg_hostRateLimits removeObjectForKey:existing];
    }
    if (!sg_hostRateLimits[key] && sg_hostRateLimits.count >= kMaxRateLimitedHosts) {
        NSString *earliestKey = nil;
        NSTimeInterval earliest = DBL_MAX;
        for (NSString *existing in sg_hostRateLimits) {
            NSTimeInterval deadline = sg_hostRateLimits[existing].until;
            if (deadline < earliest) { earliest = deadline; earliestKey = existing; }
        }
        if (earliestKey) [sg_hostRateLimits removeObjectForKey:earliestKey];
    }
    SGLyricsHostLimit *limit = sg_hostRateLimits[key];
    if (!limit) sg_hostRateLimits[key] = limit = [SGLyricsHostLimit new];
    limit.originUnavailable = originUnavailable && (!limit.until || limit.originUnavailable);
    limit.until = MAX(limit.until, until);
    os_unfair_lock_unlock(&sg_hostRateLimitLock);
}

static NSTimeInterval hostLimit(NSString *host, BOOL *originUnavailable) {
    NSString *key = normalizedHost(host);
    if (!key) return 0;
    NSTimeInterval now = NSDate.date.timeIntervalSince1970;
    os_unfair_lock_lock(&sg_hostRateLimitLock);
    SGLyricsHostLimit *stored = sg_hostRateLimits[key];
    NSTimeInterval until = stored.until;
    if (originUnavailable) *originUnavailable = stored.originUnavailable;
    if (stored && until <= now) {
        [sg_hostRateLimits removeObjectForKey:key];
        until = 0;
    }
    os_unfair_lock_unlock(&sg_hostRateLimitLock);
    return until;
}

NSTimeInterval SGLyricsHostRateLimitUntil(NSString *host) {
    return hostLimit(host, NULL);
}

BOOL SGLyricsHostCooldownActive(NSString *host, BOOL exempt) {
    return !exempt && SGLyricsHostRateLimitUntil(host) > 0;
}

BOOL SGLyricsSkipRateLimitedHost(SGLyricsRequestContext *context, NSURL *url) {
    if (context.batch == SGLyricsBatchPixie || context.userInitiated) return NO;
    BOOL originUnavailable = NO;
    NSTimeInterval until = hostLimit(url.host, &originUnavailable);
    if (until <= 0) return NO;
    [context noteFailure:YES];
    context.originUnavailable = originUnavailable;
    context.rateLimitUntil = MAX(context.rateLimitUntil, until);
    return YES;
}

BOOL SGLyricsRemotePathBlocked(void) {
    return SGOptionalWorkPathKnownUnsatisfied();
}

void SGLyricsResetHostRateLimits(void) {
    os_unfair_lock_lock(&sg_hostRateLimitLock);
    [sg_hostRateLimits removeAllObjects];
    os_unfair_lock_unlock(&sg_hostRateLimitLock);
}

BOOL SGLyricsReplyFailed(NSURLResponse *response, NSError *error) {
    NSInteger status = [response isKindOfClass:NSHTTPURLResponse.class] ? ((NSHTTPURLResponse *)response).statusCode : 0;
    return error || (status && (status < 200 || status >= 300) && status != 404);
}

@implementation SGLyricsRequestContext {
    BOOL _failed;
    BOOL _nameSearchFailed;
    SGLyricsAsk _emptyNameSearch;
    NSMutableArray<NSURLSessionTask *> *_tasks;
    BOOL _cancelled;
    BOOL _finished;
    NSMutableArray<dispatch_block_t> *_cancellations;
}
+ (SGLyricsRequestContext *)childOf:(SGLyricsRequestContext *)parent {
    SGLyricsRequestContext *child = [SGLyricsRequestContext new];
    child.batch = parent.batch;
    child.userInitiated = parent.userInitiated;
    return child;
}
- (BOOL)failed { @synchronized (self) { return _failed; } }
- (BOOL)cancelled { @synchronized (self) { return _cancelled; } }
- (SGLyricsAsk)emptyNameSearch { @synchronized (self) { return _nameSearchFailed ? nil : _emptyNameSearch; } }
- (void)setEmptyNameSearch:(SGLyricsAsk)search { @synchronized (self) { _emptyNameSearch = [search copy]; } }
- (void)noteFailure:(BOOL)failed { if (failed) @synchronized (self) { _failed = YES; } }
- (BOOL)trackTask:(NSURLSessionTask *)task {
    BOOL cancelled;
    @synchronized (self) {
        cancelled = _cancelled || _finished;
        if (!cancelled) {
            if (!_tasks) _tasks = [NSMutableArray array];
            [_tasks addObject:task];
        }
    }
    if (cancelled) [task cancel];
    return !cancelled;
}
- (void)cancelRequests {
    NSArray *tasks;
    NSArray<dispatch_block_t> *actions;
    @synchronized (self) {
        if (_cancelled || _finished) return;
        _cancelled = YES;
        _failed = YES;
        tasks = [_tasks copy];
        _tasks = nil;
        actions = [_cancellations copy];
        _cancellations = nil;
    }
    for (NSURLSessionTask *task in tasks) [task cancel];
    for (dispatch_block_t action in actions) action();
}
- (void)onCancel:(dispatch_block_t)action {
    BOOL cancelled;
    @synchronized (self) {
        cancelled = _cancelled;
        if (!cancelled && !_finished) {
            if (!_cancellations) _cancellations = [NSMutableArray array];
            [_cancellations addObject:[action copy]];
        }
    }
    if (cancelled) action();
}
- (void)finishRequests {
    @synchronized (self) {
        _finished = YES;
        _tasks = nil;
        _cancellations = nil;
    }
}
- (void)noteResponse:(NSURLResponse *)response error:(NSError *)error {
    [self noteFailure:SGLyricsReplyFailed(response, error)];
    NSInteger status = [response isKindOfClass:NSHTTPURLResponse.class] ? ((NSHTTPURLResponse *)response).statusCode : 0;
    if (error || (status && (status < 200 || status >= 300) && status != 404))
        @synchronized (self) { _nameSearchFailed = YES; }
    BOOL pixie = self.batch == SGLyricsBatchPixie;
    self.originUnavailable = !error && status == 530 && ![(NSHTTPURLResponse *)response valueForHTTPHeaderField:@"Retry-After"].length;
    if (!error && (status == 429 || (!pixie && status >= 500 && status < 600))) {
        NSTimeInterval seconds = SGRetryAfterSeconds((NSHTTPURLResponse *)response, 60);
        NSTimeInterval until = NSDate.date.timeIntervalSince1970 + MAX(1, seconds);
        self.rateLimitUntil = MAX(self.rateLimitUntil, until);
        if (!pixie) noteHostRateLimit(response.URL.host, until, self.originUnavailable);
    }
}
@end

@implementation SGLyricsLease {
    BOOL _retired;
}
- (void)invalidate { @synchronized (self) { _retired = YES; } }
- (BOOL)isCurrent { @synchronized (self) { return !_retired; } }
@end
