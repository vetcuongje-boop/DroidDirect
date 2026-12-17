#import "dd_common.h"

#include <os/lock.h>
#include <stdatomic.h>
#include <stdio.h>

static NSString *const kManifestURL = @"https://piston-meta.mojang.com/mc/game/version_manifest_v2.json";
static NSString *const kResourcesBase = @"https://resources.download.minecraft.net";
static NSString *const kDDDL = @"vn.starling.droiddirect.downloader";

static NSError *DDDLError(NSInteger code, NSString *msg) {
    return [NSError errorWithDomain:kDDDL code:code userInfo:@{ NSLocalizedDescriptionKey: msg ?: @"Download failed" }];
}

static BOOL DDIsAllowedDownloadHost(NSString *host) {
    if (!host.length) return NO;
    NSString *h = host.lowercaseString;
    NSArray<NSString *> *exact = @[
        @"piston-meta.mojang.com",
        @"piston-data.mojang.com",
        @"launchermeta.mojang.com",
        @"launcher.mojang.com",
        @"libraries.minecraft.net",
        @"resources.download.minecraft.net",
        @"maven.fabricmc.net",
        @"meta.fabricmc.net",
        @"cdn.modrinth.com",
        @"api.modrinth.com",
        @"repo1.maven.org",
    ];
    for (NSString *a in exact) {
        if ([h isEqualToString:a] || [h hasSuffix:[@"." stringByAppendingString:a]]) return YES;
    }
    return NO;
}

BOOL DDShouldIncludeMojangLibrary(NSDictionary *lib) {
    if (![lib isKindOfClass:[NSDictionary class]]) return NO;
    NSString *name = lib[@"name"] ?: @"";
    if ([name containsString:@":natives-"] || [name containsString:@"-natives-"]) return NO;
    if ([name hasPrefix:@"com.mojang:text2speech:"]) return NO;
    if ([name hasPrefix:@"ca.weblite:java-objc-bridge:"]) return NO;
    if ([name hasPrefix:@"io.netty:netty-transport-native-kqueue:"]) return NO;
    if ([name hasPrefix:@"io.netty:netty-transport-native-epoll:"]) return NO;

    NSArray *rules = lib[@"rules"];
    if (![rules isKindOfClass:[NSArray class]] || rules.count == 0) return YES;

    BOOL allowed = NO;
    for (NSDictionary *rule in rules) {
        if (![rule isKindOfClass:[NSDictionary class]]) continue;
        NSDictionary *features = rule[@"features"];
        if ([features isKindOfClass:[NSDictionary class]] && features.count > 0) continue;
        NSDictionary *os = rule[@"os"];
        if ([os isKindOfClass:[NSDictionary class]]) {
            NSString *osName = os[@"name"];
            // OpenJDK on iOS reports macOS; match Mojang's "osx" entries for LWJGL 3.4.3.
            if (osName.length && ![osName isEqualToString:@"osx"]) continue;
            NSString *arch = os[@"arch"];
            if (arch.length && ![arch isEqualToString:@"arm64"] && ![arch isEqualToString:@"aarch64"]) continue;
        }
        allowed = [rule[@"action"] isEqualToString:@"allow"];
    }
    return allowed;
}

@implementation DDVersionEntry
@end

@implementation DDDownloadSpec
@end

@interface DDAtomicCounter : NSObject
- (long long)add:(long long)delta;
- (long long)value;
@end
@implementation DDAtomicCounter {
    _Atomic long long _val;
}
- (long long)add:(long long)delta { return atomic_fetch_add(&_val, delta) + delta; }
- (long long)value { return atomic_load(&_val); }
@end

@interface DDDownloader ()
@property (nonatomic, assign, readwrite) BOOL isInstalling;
@property (nonatomic, strong) NSURLSession *session;
@property (nonatomic, strong) NSMutableArray<NSURLSessionTask *> *activeTasks;
@end

@implementation DDDownloader {
    atomic_bool _cancelled;
    os_unfair_lock _lock;
}

+ (instancetype)shared {
    static DDDownloader *inst = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        inst = [[DDDownloader alloc] init];
    });
    return inst;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _lock = OS_UNFAIR_LOCK_INIT;
        NSURLSessionConfiguration *cfg = [NSURLSessionConfiguration defaultSessionConfiguration];
        // Thousands of small asset objects (1-50 KB) are round-trip bound; 16 concurrent
        // connections per host cuts fresh install times dramatically.
        cfg.HTTPMaximumConnectionsPerHost = 16;
        cfg.timeoutIntervalForRequest = 45;
        cfg.timeoutIntervalForResource = 300;
        cfg.requestCachePolicy = NSURLRequestReloadIgnoringLocalCacheData;
        cfg.HTTPAdditionalHeaders = @{
            @"User-Agent": [NSString stringWithFormat:@"DroidDirect/%s (iOS; +https://github.com/vetcuongje-boop/DroidDirect)", DD_APP_VERSION],
        };
        _session = [NSURLSession sessionWithConfiguration:cfg];
        _activeTasks = [NSMutableArray array];
    }
    return self;
}

- (void)fetchManifestWithCompletion:(void (^)(NSArray<DDVersionEntry *> *_Nullable, NSString *_Nullable, NSError *_Nullable))completion {
    NSURLRequest *req = [NSURLRequest requestWithURL:[NSURL URLWithString:kManifestURL]
                                         cachePolicy:NSURLRequestReloadIgnoringLocalCacheData
                                     timeoutInterval:25];
    [[self.session dataTaskWithRequest:req completionHandler:^(NSData *data, NSURLResponse *resp, NSError *err) {
        if (err) {
            dispatch_async(dispatch_get_main_queue(), ^{ completion(nil, nil, err); });
            return;
        }
        NSDictionary *root = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
        NSArray *raw = root[@"versions"];
        if (![raw isKindOfClass:[NSArray class]]) {
            dispatch_async(dispatch_get_main_queue(), ^{
                completion(nil, nil, DDDLError(1, @"Không đọc được version_manifest_v2.json"));
            });
            return;
        }
        NSMutableArray<DDVersionEntry *> *out = [NSMutableArray arrayWithCapacity:raw.count];
        for (NSDictionary *v in raw) {
            NSString *vid = v[@"id"];
            NSString *url = v[@"url"];
            if (!vid.length || !url.length) continue;
            DDVersionEntry *e = [[DDVersionEntry alloc] init];
            e.versionId = vid;
            e.type = v[@"type"] ?: @"release";
            e.url = url;
            e.sha1 = v[@"sha1"];
            e.releaseTime = v[@"releaseTime"] ?: @"";
            [out addObject:e];
        }
        NSString *latest = root[@"latest"][@"release"];
        dispatch_async(dispatch_get_main_queue(), ^{ completion(out, latest, nil); });
    }] resume];
}

- (void)cancelCurrentInstall {
    atomic_store(&_cancelled, true);
    os_unfair_lock_lock(&_lock);
    NSArray<NSURLSessionTask *> *tasks = [self.activeTasks copy];
    [self.activeTasks removeAllObjects];
    os_unfair_lock_unlock(&_lock);
    for (NSURLSessionTask *t in tasks) {
        [t cancel];
    }
}

- (void)downloadOne:(DDDownloadSpec *)item
            attempt:(int)attempt
         completion:(void (^)(NSError *_Nullable err, long long downloadedBytes))completion {
    if (atomic_load(&_cancelled)) {
        completion(DDDLError(NSUserCancelledError, @"Đã hủy tải."), 0);
        return;
    }
    if (DDVerifyFileSHA1(item.dest, item.sha1, item.size)) {
        completion(nil, 0);
        return;
    }
    NSURL *url = [NSURL URLWithString:item.url];
    if (!url || ![url.scheme.lowercaseString isEqualToString:@"https"] || !DDIsAllowedDownloadHost(url.host)) {
        completion(DDDLError(2, [NSString stringWithFormat:@"URL/domain không được phép: %@", item.url]), 0);
        return;
    }
    NSString *dir = item.dest.stringByDeletingLastPathComponent;
    [NSFileManager.defaultManager createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];

    __block NSURLSessionDownloadTask *task = nil;
    task = [self.session downloadTaskWithURL:url completionHandler:^(NSURL *location, NSURLResponse *resp, NSError *err) {
        os_unfair_lock_lock(&self->_lock);
        if (task) [self.activeTasks removeObject:task];
        os_unfair_lock_unlock(&self->_lock);

        if (atomic_load(&self->_cancelled)) {
            completion(DDDLError(NSUserCancelledError, @"Đã hủy tải."), 0);
            return;
        }
        NSInteger status = [(NSHTTPURLResponse *)resp statusCode];
        NSError *fail = err;
        if (!fail && status >= 400) {
            fail = DDDLError(status, [NSString stringWithFormat:@"HTTP %ld khi tải %@", (long)status, item.label]);
        }
        if (!fail && location) {
            NSString *part = [item.dest stringByAppendingString:@".part"];
            NSFileManager *fm = NSFileManager.defaultManager;
            [fm removeItemAtPath:part error:nil];
            NSError *mvErr = nil;
            if ([fm moveItemAtPath:location.path toPath:part error:&mvErr]) {
                if (DDVerifyFileSHA1(part, item.sha1, item.size)) {
                    long long bytes = (long long)[fm attributesOfItemAtPath:part error:nil].fileSize;
                    [fm removeItemAtPath:item.dest error:nil];
                    if ([fm moveItemAtPath:part toPath:item.dest error:&mvErr]) {
                        completion(nil, bytes);
                        return;
                    }
                    fail = mvErr;
                } else {
                    [fm removeItemAtPath:part error:nil];
                    fail = DDDLError(3, [NSString stringWithFormat:@"Sai SHA-1: %@", item.label]);
                }
            } else {
                fail = mvErr;
            }
        }
        if (attempt < 3 && !atomic_load(&self->_cancelled)) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(attempt * 700 * NSEC_PER_MSEC)),
                           dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
                [self downloadOne:item attempt:attempt + 1 completion:completion];
            });
            return;
        }
        completion(fail ?: DDDLError(4, [NSString stringWithFormat:@"Tải thất bại: %@", item.label]), 0);
    }];
    os_unfair_lock_lock(&_lock);
    [self.activeTasks addObject:task];
    os_unfair_lock_unlock(&_lock);
    [task resume];
}

- (void)runStage:(NSArray<DDDownloadSpec *> *)items
     concurrency:(NSInteger)concurrency
        baseFrac:(float)baseFrac
        spanFrac:(float)spanFrac
          prefix:(NSString *)prefix
      startClock:(double)startClock
      bytesAccum:(DDAtomicCounter *)bytesAccum
        progress:(void (^)(float, NSString *))progress
      completion:(void (^)(NSError *_Nullable))completion {
    NSInteger total = (NSInteger)items.count;
    if (total == 0) { completion(nil); return; }
    NSInteger workers = MAX(1, MIN(16, concurrency));

    DDAtomicCounter *done = [[DDAtomicCounter alloc] init];
    __block NSError *firstErr = nil;
    __block double lastEmit = 0;
    dispatch_group_t group = dispatch_group_create();
    dispatch_semaphore_t sem = dispatch_semaphore_create(workers);

    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        for (DDDownloadSpec *it in items) {
            if (atomic_load(&self->_cancelled)) break;
            dispatch_semaphore_wait(sem, DISPATCH_TIME_FOREVER);
            if (atomic_load(&self->_cancelled)) {
                dispatch_semaphore_signal(sem);
                break;
            }
            dispatch_group_enter(group);
            [self downloadOne:it attempt:1 completion:^(NSError *dErr, long long gotBytes) {
                if (dErr) {
                    os_unfair_lock_lock(&self->_lock);
                    if (!firstErr) firstErr = dErr;
                    os_unfair_lock_unlock(&self->_lock);
                    atomic_store(&self->_cancelled, true);
                } else {
                    if (gotBytes > 0) [bytesAccum add:gotBytes];
                    long long cur = [done add:1];
                    double now = CFAbsoluteTimeGetCurrent();
                    BOOL shouldEmit = NO;
                    os_unfair_lock_lock(&self->_lock);
                    if (cur == total || now - lastEmit > 0.14) {
                        lastEmit = now;
                        shouldEmit = YES;
                    }
                    os_unfair_lock_unlock(&self->_lock);
                    if (shouldEmit) {
                        float frac = baseFrac + spanFrac * ((float)cur / (float)total);
                        long long totalB = [bytesAccum value];
                        double elapsed = MAX(0.25, now - startClock);
                        double mbps = (totalB / (1024.0 * 1024.0)) / elapsed;
                        NSString *speed = (totalB > 0) ? [NSString stringWithFormat:@" · %.1f MB/s", mbps] : @"";
                        if (progress) {
                            progress(frac, [NSString stringWithFormat:@"%@ %lld/%ld%@ · %@",
                                            prefix, cur, (long)total, speed, it.label]);
                        }
                    }
                }
                dispatch_semaphore_signal(sem);
                dispatch_group_leave(group);
            }];
        }
        dispatch_group_wait(group, DISPATCH_TIME_FOREVER);
        if (firstErr) completion(firstErr);
        else if (atomic_load(&self->_cancelled)) completion(DDDLError(NSUserCancelledError, @"Đã hủy tải."));
        else completion(nil);
    });
}

- (void)downloadBatch:(NSArray<DDDownloadSpec *> *)specs
          concurrency:(NSInteger)concurrency
             progress:(void (^)(float, NSString *))progress
           completion:(void (^)(NSError *_Nullable))completion {
    if (self.isInstalling) {
        if (completion) completion(DDDLError(1, @"Đang có tiến trình tải khác."));
        return;
    }
    atomic_store(&_cancelled, false);
    dispatch_async(dispatch_get_main_queue(), ^{ self.isInstalling = YES; });
    double t0 = CFAbsoluteTimeGetCurrent();
    DDAtomicCounter *bytes = [[DDAtomicCounter alloc] init];

    [self runStage:specs concurrency:concurrency baseFrac:0.0f spanFrac:1.0f prefix:@"Đang tải"
        startClock:t0 bytesAccum:bytes progress:^(float f, NSString *s) {
        dispatch_async(dispatch_get_main_queue(), ^{ if (progress) progress(f, s); });
    } completion:^(NSError *err) {
        dispatch_async(dispatch_get_main_queue(), ^{
            self.isInstalling = NO;
            if (completion) completion(err);
        });
    }];
}

- (void)installVersion:(DDVersionEntry *)entry
              progress:(void (^)(float, NSString *))progress
            completion:(void (^)(NSError *_Nullable))completion {
    if (self.isInstalling) {
        completion(DDDLError(1, @"Đang có tiến trình tải khác."));
        return;
    }
    DDEnsureDirectories();
    atomic_store(&_cancelled, false);
    dispatch_async(dispatch_get_main_queue(), ^{ self.isInstalling = YES; });

    void (^report)(float, NSString *) = ^(float f, NSString *s) {
        dispatch_async(dispatch_get_main_queue(), ^{ if (progress) progress(f, s); });
    };
    void (^finish)(NSError *) = ^(NSError *e) {
        dispatch_async(dispatch_get_main_queue(), ^{
            self.isInstalling = NO;
            if (completion) completion(e);
        });
    };

    DDLogf(@"[DL] Installing Minecraft %@ (8 lib / 16 asset workers)...", entry.versionId);
    report(0.01f, [NSString stringWithFormat:@"Đang tải metadata %@...", entry.versionId]);

    DDDownloadSpec *metaItem = [[DDDownloadSpec alloc] init];
    metaItem.url = entry.url;
    metaItem.dest = DDVersionJsonPath(entry.versionId);
    metaItem.sha1 = entry.sha1;
    metaItem.size = 0;
    metaItem.label = [entry.versionId stringByAppendingString:@".json"];

    double startClock = CFAbsoluteTimeGetCurrent();
    DDAtomicCounter *bytesAccum = [[DDAtomicCounter alloc] init];

    [self downloadOne:metaItem attempt:1 completion:^(NSError *metaErr, long long b1) {
        [bytesAccum add:b1];
        if (metaErr) { finish(metaErr); return; }
        NSData *jData = [NSData dataWithContentsOfFile:metaItem.dest];
        NSDictionary *ver = jData ? [NSJSONSerialization JSONObjectWithData:jData options:0 error:nil] : nil;
        if (![ver isKindOfClass:[NSDictionary class]]) {
            finish(DDDLError(5, @"File version JSON không hợp lệ."));
            return;
        }
        NSDictionary *assetIdx = ver[@"assetIndex"];
        NSString *idxId = assetIdx[@"id"];
        NSString *idxUrl = assetIdx[@"url"];
        NSString *idxPath = [DDAssetsDir() stringByAppendingPathComponent:
                             [NSString stringWithFormat:@"indexes/%@.json", idxId ?: @"default"]];

        DDDownloadSpec *idxItem = [[DDDownloadSpec alloc] init];
        idxItem.url = idxUrl;
        idxItem.dest = idxPath;
        idxItem.sha1 = assetIdx[@"sha1"];
        idxItem.size = [assetIdx[@"size"] longLongValue];
        idxItem.label = [NSString stringWithFormat:@"assets/%@.json", idxId];

        report(0.03f, @"Đang tải danh sách tài nguyên (assetIndex)...");
        [self downloadOne:idxItem attempt:1 completion:^(NSError *idxErr, long long b2) {
            [bytesAccum add:b2];
            if (idxErr) { finish(idxErr); return; }

            NSMutableArray<DDDownloadSpec *> *libItems = [NSMutableArray array];
            NSMutableArray<DDDownloadSpec *> *assetItems = [NSMutableArray array];

            NSDictionary *client = ver[@"downloads"][@"client"];
            if (client[@"url"]) {
                DDDownloadSpec *c = [[DDDownloadSpec alloc] init];
                c.url = client[@"url"];
                c.dest = DDVersionJarPath(entry.versionId);
                c.sha1 = client[@"sha1"];
                c.size = [client[@"size"] longLongValue];
                c.label = [entry.versionId stringByAppendingString:@".jar"];
                [libItems addObject:c];
            }

            for (NSDictionary *lib in ver[@"libraries"]) {
                if (!DDShouldIncludeMojangLibrary(lib)) continue;
                NSDictionary *art = lib[@"downloads"][@"artifact"];
                if (![art isKindOfClass:[NSDictionary class]]) continue;
                NSString *url = art[@"url"];
                NSString *rel = art[@"path"];
                if (!url.length || !rel.length) continue;
                DDDownloadSpec *li = [[DDDownloadSpec alloc] init];
                li.url = url;
                li.dest = [DDLibrariesDir() stringByAppendingPathComponent:rel];
                li.sha1 = art[@"sha1"];
                li.size = [art[@"size"] longLongValue];
                li.label = rel.lastPathComponent;
                [libItems addObject:li];
            }

            NSData *aData = [NSData dataWithContentsOfFile:idxPath];
            NSDictionary *aJson = aData ? [NSJSONSerialization JSONObjectWithData:aData options:0 error:nil] : nil;
            NSDictionary *objects = aJson[@"objects"];
            NSMutableSet<NSString *> *seen = [NSMutableSet set];
            if ([objects isKindOfClass:[NSDictionary class]]) {
                for (NSString *key in objects) {
                    NSDictionary *obj = objects[key];
                    NSString *hash = obj[@"hash"];
                    if (hash.length < 4 || [seen containsObject:hash]) continue;
                    [seen addObject:hash];
                    NSString *prefix = [hash substringToIndex:2];
                    DDDownloadSpec *ai = [[DDDownloadSpec alloc] init];
                    ai.url = [NSString stringWithFormat:@"%@/%@/%@", kResourcesBase, prefix, hash];
                    ai.dest = [DDAssetsDir() stringByAppendingPathComponent:
                               [NSString stringWithFormat:@"objects/%@/%@", prefix, hash]];
                    ai.sha1 = hash;
                    ai.size = [obj[@"size"] longLongValue];
                    ai.label = key.lastPathComponent;
                    [assetItems addObject:ai];
                }
            }

            DDLogf(@"[DL] Queued %lu libs/client + %lu shared assets",
                   (unsigned long)libItems.count, (unsigned long)assetItems.count);

            [self runStage:libItems concurrency:8 baseFrac:0.04f spanFrac:0.28f prefix:@"Thư viện"
                startClock:startClock bytesAccum:bytesAccum progress:report completion:^(NSError *libErr) {
                if (libErr) {
                    DDLogf(@"[DL] Library stage failed: %@", libErr.localizedDescription);
                    finish(libErr);
                    return;
                }
                [self runStage:assetItems concurrency:16 baseFrac:0.32f spanFrac:0.68f prefix:@"Tài nguyên"
                    startClock:startClock bytesAccum:bytesAccum progress:report completion:^(NSError *assetErr) {
                    if (assetErr) {
                        DDLogf(@"[DL] Asset stage failed: %@", assetErr.localizedDescription);
                        finish(assetErr);
                        return;
                    }
                    double elapsed = CFAbsoluteTimeGetCurrent() - startClock;
                    double mb = [bytesAccum value] / (1024.0 * 1024.0);
                    DDLogf(@"[DL] Installed Minecraft %@ (%.1f MB downloaded in %.1fs)", entry.versionId, mb, elapsed);
                    report(1.0f, [NSString stringWithFormat:@"Đã cài xong Minecraft %@ (%.1fs)", entry.versionId, elapsed]);
                    finish(nil);
                }];
            }];
        }];
    }];
}

@end
