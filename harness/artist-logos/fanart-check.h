// Exercise the real lookup with isolated Keychain and network fixtures.
static NSString *personal;
static NSUInteger requests;
static NSString *const mbid = @"00000000-0000-0000-0000-000000000001";

NSString *SGFanartKey(void) { HARNESS_CHECK(!NSThread.isMainThread); return personal; }
BOOL SGFanartSaveKey(NSString *key) {
    personal = key;
    [NSNotificationCenter.defaultCenter postNotificationName:SGFanartKeyDidChange object:nil];
    return YES;
}
BOOL SGFlag(NSString *name, BOOL fallback) { return fallback; }

@interface LogoProtocol : NSURLProtocol
@end
@implementation NSURLSessionConfiguration (FanartFixture)
+ (instancetype)fixtureFanartSession {
    NSURLSessionConfiguration *config = self.ephemeralSessionConfiguration;
    config.protocolClasses = @[LogoProtocol.class];
    return config;
}
@end

@implementation LogoProtocol
+ (BOOL)canInitWithRequest:(NSURLRequest *)request { return YES; }
+ (NSURLRequest *)canonicalRequestForRequest:(NSURLRequest *)request { return request; }
- (void)stopLoading {}
- (void)startLoading {
    requests++;
    NSURL *url = self.request.URL;
    HARNESS_CHECK([url.scheme isEqual:@"https"] && personal && ![url.absoluteString containsString:personal]);
    NSString *key = [self.request valueForHTTPHeaderField:@"client-key"];
    NSData *data = nil;
    if ([url.host isEqual:@"musicbrainz.org"]) {
        HARNESS_CHECK(!key && [url.path isEqual:@"/ws/2/url"]);
        NSMutableDictionary *params = [NSMutableDictionary dictionary];
        for (NSURLQueryItem *item in [NSURLComponents componentsWithURL:url resolvingAgainstBaseURL:NO].queryItems)
            params[item.name] = item.value;
        NSString *resource = params[@"resource"];
        HARNESS_CHECK([params[@"inc"] isEqual:@"artist-rels"] && [params[@"fmt"] isEqual:@"json"]);
        HARNESS_CHECK([resource hasPrefix:@"https://open.spotify.com/artist/000000000000000000000"]);
        NSDictionary *link = @{@"target-type":@"artist", @"artist":@{@"id":mbid}};
        NSDictionary *other = @{@"target-type":@"artist", @"artist":@{@"id":NSUUID.UUID.UUIDString}};
        NSArray *relations = [resource hasSuffix:@"1"] ? @[link] : @[link,other];
        data = [NSJSONSerialization dataWithJSONObject:@{@"resource":resource, @"relations":relations} options:0 error:nil];
    } else if ([url.host isEqual:@"webservice.fanart.tv"]) {
        HARNESS_CHECK([key isEqual:personal] && [url.path isEqual:[@"/v3.2/music/" stringByAppendingString:mbid]]);
        NSArray *hd = @[@{@"url":@"https://example.org/wrong.png", @"likes":@900},
                        @{@"url":@"https://assets.fanart.tv/fanart/music/low.png", @"likes":@2},
                        @{@"url":@"https://assets.fanart.tv/fanart/music/right.png", @"likes":@"15"}];
        NSDictionary *record = @{@"mbid_id":mbid, @"hdmusiclogo":hd, @"musiclogo":@[hd[1]]};
        data = [NSJSONSerialization dataWithJSONObject:record options:0 error:nil];
    } else {
        HARNESS_CHECK(!key && [url.absoluteString isEqual:@"https://assets.fanart.tv/fanart/music/right.png"]);
        data = [NSData dataWithContentsOfURL:file(@"mark.png")];
    }
    NSHTTPURLResponse *response = [[NSHTTPURLResponse alloc] initWithURL:url statusCode:200 HTTPVersion:nil headerFields:nil];
    [self.client URLProtocol:self didReceiveResponse:response cacheStoragePolicy:NSURLCacheStorageNotAllowed];
    [self.client URLProtocol:self didLoadData:data];
    [self.client URLProtocolDidFinishLoading:self];
}
@end

static void fanart(void) {
    __block BOOL complete = NO;
    SGFanartLogo(a, ^(UIImage *image, BOOL definitive) {
        HARNESS_CHECK(!image && definitive); complete = YES;
    });
    HARNESS_AWAIT(complete);
    HARNESS_CHECK(!requests);
    SGFanartSaveKey(NSUUID.UUID.UUIDString);
    appleOn = YES; lookups = [NSMutableArray array];
    LogoDisplay *display = [LogoDisplay new];
    SGRArtistLogoBinding *binding = [[SGRArtistLogoBinding alloc] initWithInfo:(id)display
        current:^BOOL(NSString *uri, NSString *name){ return YES; }
        choose:^(NSString *uri, NSString *name, SGArtistLogoEdit *edit, BOOL (^current)(void)){}];
    [binding bindURI:a name:@"Echo"];
    HARNESS_AWAIT(lookups.count == 1);
    UIImage *apple = [UIImage imageWithContentsOfFile:file(@"blue.png").path];
    ((LogoAnswer)lookups.lastObject)(apple, YES);
    HARNESS_CHECK(display.image == apple && !requests);
    [binding detach]; [binding bindURI:a name:@"Echo"];
    HARNESS_AWAIT(lookups.count == 2);
    ((LogoAnswer)lookups.lastObject)(nil, YES);
    __block UIImage *mirror;
    SGFanartLogo(a, ^(UIImage *image, BOOL definitive) { HARNESS_CHECK(definitive); mirror = image; });
    HARNESS_AWAIT(mirror && display.image == mirror);
    HARNESS_CHECK(requests == 3 && CGImageGetWidth(mirror.CGImage) == 4 && CGImageGetHeight(mirror.CGImage) == 1);
    complete = NO;
    SGFanartLogo(b, ^(UIImage *image, BOOL definitive) { HARNESS_CHECK(!image && definitive); complete = YES; });
    HARNESS_AWAIT(complete);
    HARNESS_CHECK(requests == 4);
    SGFanartSaveKey(nil);
    HARNESS_CHECK(!display.image);
    complete = NO;
    SGFanartLogo(a, ^(UIImage *image, BOOL definitive) { HARNESS_CHECK(!image); complete = YES; });
    HARNESS_AWAIT(complete);
    HARNESS_CHECK(requests == 4);
    [binding retire];
}
