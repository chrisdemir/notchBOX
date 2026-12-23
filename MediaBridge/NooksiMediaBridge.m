// Loaded by /usr/bin/perl, never linked into nooksi itself.
//
// Since macOS 15.4 mediaremoted answers only processes with an Apple bundle
// identity. The system perl qualifies, so this library runs inside it and talks
// to nooksi over pipes: one JSON object per line on stdout, one command per line
// on stdin. It exits when stdin closes, so it can never outlive the app.
#import <Foundation/Foundation.h>
#import <dlfcn.h>

typedef void (*RegisterFn)(dispatch_queue_t);
typedef void (*GetInfoFn)(dispatch_queue_t, void (^)(CFDictionaryRef));
typedef void (*GetPlayingFn)(dispatch_queue_t, void (^)(Boolean));
typedef void (*GetClientFn)(dispatch_queue_t, void (^)(id));
typedef CFStringRef (*ClientStringFn)(id);
typedef Boolean (*SendCommandFn)(int, CFDictionaryRef);
typedef void (*SetElapsedFn)(double);

static GetInfoFn getInfo;
static GetPlayingFn getPlaying;
static GetClientFn getClient;
static ClientStringFn clientBundle;
static ClientStringFn clientParentBundle;
static SendCommandFn sendCommand;
static SetElapsedFn setElapsed;
static NSString *lastArtworkKey;
static NSString *lastLine;
static NSUInteger refreshGeneration;

static void writeLine(NSDictionary *object) {
    NSData *data = [NSJSONSerialization dataWithJSONObject:object options:NSJSONWritingSortedKeys error:nil];
    if (!data) return;
    NSString *line = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    if ([line isEqualToString:lastLine]) return;
    lastLine = line;
    fputs(line.UTF8String, stdout);
    fputc('\n', stdout);
    fflush(stdout);
}

static NSString *infoKey(NSString *suffix) {
    return [@"kMRMediaRemoteNowPlayingInfo" stringByAppendingString:suffix];
}

static void publish(NSDictionary *info, BOOL playing, NSString *bundle, NSString *parent) {
    NSString *title = info[infoKey(@"Title")];
    if (![title isKindOfClass:NSString.class] || title.length == 0) {
        lastArtworkKey = nil;
        writeLine(@{@"empty": @YES});
        return;
    }
    NSMutableDictionary *out = [NSMutableDictionary dictionary];
    out[@"title"] = title;
    NSString *artist = info[infoKey(@"Artist")];
    if ([artist isKindOfClass:NSString.class]) out[@"artist"] = artist;
    for (NSString *key in @[@"Duration", @"ElapsedTime", @"PlaybackRate"]) {
        NSNumber *value = info[infoKey(key)];
        if ([value isKindOfClass:NSNumber.class] && isfinite(value.doubleValue)) out[key] = value;
    }
    NSDate *timestamp = info[infoKey(@"Timestamp")];
    if ([timestamp isKindOfClass:NSDate.class]) out[@"timestamp"] = @(timestamp.timeIntervalSince1970);
    out[@"playing"] = @(playing);
    if (bundle) out[@"bundle"] = bundle;
    if (parent) out[@"parent"] = parent;

    NSData *artwork = info[infoKey(@"ArtworkData")];
    if ([artwork isKindOfClass:NSData.class] && artwork.length > 0 && artwork.length < 12000000) {
        // Artwork is large, so it is sent once per image and referenced by key.
        NSString *key = [NSString stringWithFormat:@"%@|%lu|%lu", title, (unsigned long)artwork.length, (unsigned long)artwork.hash];
        out[@"artworkKey"] = key;
        if (![key isEqualToString:lastArtworkKey]) {
            lastArtworkKey = key;
            out[@"artwork"] = [artwork base64EncodedStringWithOptions:0];
        }
    }
    writeLine(out);
}

static void refreshNow(void) {
    if (!getInfo) return;
    getInfo(dispatch_get_main_queue(), ^(CFDictionaryRef raw) {
        NSDictionary *info = raw ? [(__bridge NSDictionary *)raw copy] : @{};
        void (^withPlaying)(Boolean) = ^(Boolean playing) {
            if (!getClient) { publish(info, playing, nil, nil); return; }
            getClient(dispatch_get_main_queue(), ^(id client) {
                NSString *bundle = client && clientBundle ? (__bridge NSString *)clientBundle(client) : nil;
                NSString *parent = client && clientParentBundle ? (__bridge NSString *)clientParentBundle(client) : nil;
                publish(info, playing, bundle, parent);
            });
        };
        if (getPlaying) getPlaying(dispatch_get_main_queue(), withPlaying);
        else withPlaying([info[infoKey(@"PlaybackRate")] doubleValue] > 0);
    });
}

// Players post several notifications per change; coalesce them.
static void scheduleRefresh(void) {
    NSUInteger generation = ++refreshGeneration;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 40 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
        if (generation == refreshGeneration) refreshNow();
    });
}

static void handleCommand(NSString *line) {
    NSArray<NSString *> *parts = [line componentsSeparatedByString:@" "];
    NSString *name = parts.firstObject;
    if ([name isEqualToString:@"refresh"]) { lastLine = nil; refreshNow(); return; }
    if ([name isEqualToString:@"seek"] && parts.count == 2 && setElapsed) {
        setElapsed(MAX(0, parts[1].doubleValue));
    } else {
        NSNumber *code = @{@"play": @0, @"pause": @1, @"toggle": @2, @"next": @4, @"previous": @5}[name];
        if (!code || !sendCommand) return;
        sendCommand(code.intValue, NULL);
    }
    scheduleRefresh();
}

__attribute__((visibility("default"))) void nooksi_media_bridge_run(void) {
    @autoreleasepool {
        void *handle = dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_LAZY);
        if (!handle) { writeLine(@{@"error": @"unavailable"}); return; }
        RegisterFn registerFn = (RegisterFn)dlsym(handle, "MRMediaRemoteRegisterForNowPlayingNotifications");
        getInfo = (GetInfoFn)dlsym(handle, "MRMediaRemoteGetNowPlayingInfo");
        getPlaying = (GetPlayingFn)dlsym(handle, "MRMediaRemoteGetNowPlayingApplicationIsPlaying");
        getClient = (GetClientFn)dlsym(handle, "MRMediaRemoteGetNowPlayingClient");
        clientBundle = (ClientStringFn)dlsym(handle, "MRNowPlayingClientGetBundleIdentifier");
        clientParentBundle = (ClientStringFn)dlsym(handle, "MRNowPlayingClientGetParentAppBundleIdentifier");
        sendCommand = (SendCommandFn)dlsym(handle, "MRMediaRemoteSendCommand");
        setElapsed = (SetElapsedFn)dlsym(handle, "MRMediaRemoteSetElapsedTime");
        if (!getInfo) { writeLine(@{@"error": @"unavailable"}); return; }
        if (registerFn) registerFn(dispatch_get_main_queue());

        for (NSString *name in @[@"kMRMediaRemoteNowPlayingInfoDidChangeNotification",
                                 @"kMRMediaRemoteNowPlayingApplicationDidChangeNotification",
                                 @"kMRMediaRemoteNowPlayingApplicationIsPlayingDidChangeNotification"]) {
            [NSNotificationCenter.defaultCenter addObserverForName:name object:nil queue:nil usingBlock:^(NSNotification *note) {
                dispatch_async(dispatch_get_main_queue(), ^{ scheduleRefresh(); });
            }];
        }

        dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
            char buffer[256];
            while (fgets(buffer, sizeof buffer, stdin)) {
                NSString *line = [[NSString stringWithUTF8String:buffer]
                    stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
                if (line.length) dispatch_async(dispatch_get_main_queue(), ^{ handleCommand(line); });
            }
            exit(0);
        });
        refreshNow();
        CFRunLoopRun();
    }
}
