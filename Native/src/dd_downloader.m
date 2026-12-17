#import "dd_common.h"

#import <CommonCrypto/CommonDigest.h>
#include <os/lock.h>
#include <stdatomic.h>
#include <stdio.h>

static NSString *const kManifestURL = @"https://piston-meta.mojang.com/mc/game/version_manifest_v2.json";
static NSString *const kResourcesBase = @"https://resources.download.minecraft.net";
static NSString *const kDDDL = @"vn.starling.droiddirect.downloader";

static NSError *DDDLError(NSInteger code, NSString *msg) {
    return [NSError errorWithDomain:kDDDL code:code userInfo:@{ NSLocalizedDescriptionKey: msg ?: @"Download failed" }];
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

static BOOL DDVerifyFileSHA1(NSString *path, NSString *_Nullable expectedSha1, long long expectedSize) {
    NSFileManager *fm = NSFileManager.defaultManager;
    NSDictionary *attrs = [fm attributesOfItemAtPath:path error:nil];
    if (!attrs) return NO;
    if (expectedSize > 0 && (long long)attrs.fileSize != expectedSize) return NO;
    if (!expectedSha1.length) return attrs.fileSize > 0;

    NSInputStream *stream = [NSInputStream inputStreamWithFileAtPath:path];
    if (!stream) return NO;
    [stream open];
    CC_SHA1_CTX ctx;
    CC_SHA1_Init(&ctx);
    uint8_t buf[32768];
    while (stream.hasBytesAvailable) {
        NSInteger n = [stream read:buf maxLength:sizeof(buf)];
        if (n < 0) { [stream close]; return NO; }
        if (n == 0) break;
        CC_SHA1_Update(&ctx, buf, (CC_LONG)n);
    }
    [stream close];
    unsigned char digest[CC_SHA1_DIGEST_LENGTH];
    CC_SHA1_Final(digest, &ctx);
    char hex[CC_SHA1_DIGEST_LENGTH * 2 + 1];
    for (int i = 0; i < CC_SHA1_DIGEST_LENGTH; i++) {
        snprintf(hex + i * 2, 3, "%02x", digest[i]);
    }
    return [expectedSha1.lowercaseString isEqualToString:@(hex)];
}

@implementation DDVersionEntry
@end

@interface DDDownloadItem : NSObject
@property (nonatomic, copy) NSString *url;
@property (nonatomic, copy) NSString *dest;
@property (nonatomic, copy, nullable) NSString *sha1;
@property (nonatomic, assign) long long size;
@property (nonatomic, copy) NSString *label;
@end
@implementation DDDownloadItem
@end

@interface DDDownloader ()
@property (nonatomic, assign, readwrite) BOOL isInstalling;
@property (nonatomic, strong) NSURLSession *session;
@property (nonatomic, strong) NSOperationQueue *queue;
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
        cfg.HTTPMaximumConnectionsPerHost = 6;
        cfg.timeoutIntervalForRequest = 45;
        cfg.timeoutIntervalForResource = 300;
        cfg.requestCachePolicy = NSURLRequestReloadIgnoringLocalCacheData;
        _session = [NSURLSession sessionWithConfiguration:cfg];
        _queue = [[NSOperationQueue alloc] init];
        _queue.maxConcurrentOperationCount = 6;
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
    [self.queue cancelAllOperations];
    os_unfair_lock_lock(&_lock);
    NSArray<NSURLSessionTask *> *tasks = [self.activeTasks copy];
    [self.activeTasks removeAllObjects];
    os_unfair_lock_unlock(&_lock);
    for (NSURLSessionTask *t in tasks) {
        [t cancel];
    }
}

- (void)downloadOne:(DDDownloadItem *)item
            attempt:(int)attempt
         completion:(void (^)(NSError *_Nullable))completion {
    if (atomic_load(&_cancelled)) {
        completion(DDDLError(NSUserCancelledError, @"Đã hủy tải."));
        return;
    }
    if (DDVerifyFileSHA1(item.dest, item.sha1, item.size)) {
        completion(nil);
        return;
    }
    NSURL *url = [NSURL URLWithString:item.url];
    if (!url) {
        completion(DDDLError(2, [NSString stringWithFormat:@"URL không hợp lệ: %@", item.url]));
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
            completion(DDDLError(NSUserCancelledError, @"Đã hủy tải."));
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
                    [fm removeItemAtPath:item.dest error:nil];
                    if ([fm moveItemAtPath:part toPath:item.dest error:&mvErr]) {
                        completion(nil);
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
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(attempt * 800 * NSEC_PER_MSEC)),
                           dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
                [self downloadOne:item attempt:attempt + 1 completion:completion];
            });
            return;
        }
        completion(fail ?: DDDLError(4, [NSString stringWithFormat:@"Tải thất bại: %@", item.label]));
    }];
    os_unfair_lock_lock(&_lock);
    [self.activeTasks addObject:task];
    os_unfair_lock_unlock(&_lock);
    [task resume];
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
        dispatch_async(dispatch_get_main_queue(), ^{
            if (progress) progress(f, s);
        });
    };
    void (^finish)(NSError *) = ^(NSError *e) {
        dispatch_async(dispatch_get_main_queue(), ^{
            self.isInstalling = NO;
            if (completion) completion(e);
        });
    };

    DDLogf(@"[DL] Installing Minecraft %@...", entry.versionId);
    report(0.01f, [NSString stringWithFormat:@"Đang tải metadata %@...", entry.versionId]);

    DDDownloadItem *metaItem = [[DDDownloadItem alloc] init];
    metaItem.url = entry.url;
    metaItem.dest = DDVersionJsonPath(entry.versionId);
    metaItem.sha1 = entry.sha1;
    metaItem.size = 0;
    metaItem.label = [entry.versionId stringByAppendingString:@".json"];

    [self downloadOne:metaItem attempt:1 completion:^(NSError *metaErr) {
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

        DDDownloadItem *idxItem = [[DDDownloadItem alloc] init];
        idxItem.url = idxUrl;
        idxItem.dest = idxPath;
        idxItem.sha1 = assetIdx[@"sha1"];
        idxItem.size = [assetIdx[@"size"] longLongValue];
        idxItem.label = [NSString stringWithFormat:@"assets/%@.json", idxId];

        report(0.03f, @"Đang tải danh sách tài nguyên (assetIndex)...");
        [self downloadOne:idxItem attempt:1 completion:^(NSError *idxErr) {
            if (idxErr) { finish(idxErr); return; }

            NSMutableArray<DDDownloadItem *> *items = [NSMutableArray array];

            // Client JAR
            NSDictionary *client = ver[@"downloads"][@"client"];
            if (client[@"url"]) {
                DDDownloadItem *c = [[DDDownloadItem alloc] init];
                c.url = client[@"url"];
                c.dest = DDVersionJarPath(entry.versionId);
                c.sha1 = client[@"sha1"];
                c.size = [client[@"size"] longLongValue];
                c.label = [entry.versionId stringByAppendingString:@".jar"];
                [items addObject:c];
            }

            // Libraries (filtered for iOS + no native classifiers / text2speech / java-objc-bridge)
            for (NSDictionary *lib in ver[@"libraries"]) {
                if (!DDShouldIncludeMojangLibrary(lib)) continue;
                NSDictionary *art = lib[@"downloads"][@"artifact"];
                if (![art isKindOfClass:[NSDictionary class]]) continue;
                NSString *url = art[@"url"];
                NSString *rel = art[@"path"];
                if (!url.length || !rel.length) continue;
                DDDownloadItem *li = [[DDDownloadItem alloc] init];
                li.url = url;
                li.dest = [DDLibrariesDir() stringByAppendingPathComponent:rel];
                li.sha1 = art[@"sha1"];
                li.size = [art[@"size"] longLongValue];
                li.label = rel.lastPathComponent;
                [items addObject:li];
            }

            // Assets (deduplicated by SHA-1)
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
                    DDDownloadItem *ai = [[DDDownloadItem alloc] init];
                    ai.url = [NSString stringWithFormat:@"%@/%@/%@", kResourcesBase, prefix, hash];
                    ai.dest = [DDAssetsDir() stringByAppendingPathComponent:
                               [NSString stringWithFormat:@"objects/%@/%@", prefix, hash]];
                    ai.sha1 = hash;
                    ai.size = [obj[@"size"] longLongValue];
                    ai.label = key.lastPathComponent;
                    [items addObject:ai];
                }
            }

            NSInteger total = (NSInteger)items.count;
            DDLogf(@"[DL] Queued %ld files (client + libraries + assets)", (long)total);
            if (total == 0) { finish(nil); return; }

            __block atomic_int done = 0;
            __block NSError *firstErr = nil;
            __block double lastEmit = 0;
            dispatch_group_t group = dispatch_group_create();
            dispatch_semaphore_t sem = dispatch_semaphore_create(6);

            dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
                for (DDDownloadItem *it in items) {
                    if (atomic_load(&self->_cancelled)) break;
                    dispatch_semaphore_wait(sem, DISPATCH_TIME_FOREVER);
                    if (atomic_load(&self->_cancelled)) {
                        dispatch_semaphore_signal(sem);
                        break;
                    }
                    dispatch_group_enter(group);
                    [self downloadOne:it attempt:1 completion:^(NSError *dErr) {
                        if (dErr) {
                            os_unfair_lock_lock(&self->_lock);
                            if (!firstErr) firstErr = dErr;
                            os_unfair_lock_unlock(&self->_lock);
                            atomic_store(&self->_cancelled, true);
                        } else {
                            int cur = atomic_fetch_add(&done, 1) + 1;
                            double now = CFAbsoluteTimeGetCurrent();
                            if (cur == total || now - lastEmit > 0.12) {
                                lastEmit = now;
                                float frac = 0.04f + 0.96f * ((float)cur / (float)total);
                                report(frac, [NSString stringWithFormat:@"Đang tải %d/%ld · %@", cur, (long)total, it.label]);
                            }
                        }
                        dispatch_semaphore_signal(sem);
                        dispatch_group_leave(group);
                    }];
                }
                dispatch_group_wait(group, DISPATCH_TIME_FOREVER);
                if (firstErr) {
                    DDLogf(@"[DL] Install aborted: %@", firstErr.localizedDescription);
                    finish(firstErr);
                } else if (atomic_load(&self->_cancelled)) {
                    DDLogf(@"[DL] Install cancelled by user");
                    finish(DDDLError(NSUserCancelledError, @"Đã hủy tải."));
                } else {
                    DDLogf(@"[DL] Installed Minecraft %@ (%ld files verified)", entry.versionId, (long)total);
                    report(1.0f, [NSString stringWithFormat:@"Đã cài xong Minecraft %@", entry.versionId]);
                    finish(nil);
                }
            });
        }];
    }];
}

@end
