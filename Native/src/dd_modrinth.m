#import "dd_common.h"

#import <CommonCrypto/CommonDigest.h>

static NSString *const kFabricMeta = @"https://meta.fabricmc.net/v2";
static NSString *const kModrinthAPI = @"https://api.modrinth.com/v2";
static NSString *const kDDContentDomain = @"vn.starling.droiddirect.content";

static NSError *DDContentError(NSInteger code, NSString *msg) {
    return [NSError errorWithDomain:kDDContentDomain code:code userInfo:@{ NSLocalizedDescriptionKey: msg ?: @"Lỗi nội dung" }];
}

static NSString *DDURLEncode(NSString *s) {
    NSCharacterSet *allowed = [NSCharacterSet URLQueryAllowedCharacterSet].mutableCopy;
    [(NSMutableCharacterSet *)allowed removeCharactersInString:@":/?#[]@!$&'()*+,;="];
    return [s stringByAddingPercentEncodingWithAllowedCharacters:allowed] ?: s;
}

@implementation DDFabricLoaderEntry
@end

@implementation DDModrinthProject
@end

@implementation DDModrinthFile
@end

@interface DDContentManager ()
@property (nonatomic, strong) NSURLSession *session;
@property (nonatomic, strong) NSCache<NSString *, UIImage *> *iconCache;
@end

@implementation DDContentManager

+ (instancetype)shared {
    static DDContentManager *inst = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        inst = [[DDContentManager alloc] init];
    });
    return inst;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        NSURLSessionConfiguration *cfg = [NSURLSessionConfiguration defaultSessionConfiguration];
        cfg.timeoutIntervalForRequest = 25;
        cfg.timeoutIntervalForResource = 120;
        cfg.HTTPMaximumConnectionsPerHost = 8;
        cfg.HTTPAdditionalHeaders = @{
            @"User-Agent": [NSString stringWithFormat:@"DroidDirect/%s (iOS; +https://github.com/vetcuongje-boop/DroidDirect)", DD_APP_VERSION],
            @"Accept": @"application/json",
        };
        _session = [NSURLSession sessionWithConfiguration:cfg];
        _iconCache = [[NSCache alloc] init];
        _iconCache.countLimit = 80;
    }
    return self;
}

- (void)clearIconCache {
    [self.iconCache removeAllObjects];
}

// MARK: - Fabric Loader

- (void)fetchFabricLoadersForMinecraft:(NSString *)mcVersion
                            completion:(void (^)(NSArray<DDFabricLoaderEntry *> *_Nullable, NSError *_Nullable))completion {
    NSString *base = DDExtractBaseMinecraftVersion(mcVersion);
    NSString *urlStr = [NSString stringWithFormat:@"%@/versions/loader/%@", kFabricMeta, DDURLEncode(base)];
    NSURL *url = [NSURL URLWithString:urlStr];
    [[self.session dataTaskWithURL:url completionHandler:^(NSData *data, NSURLResponse *resp, NSError *err) {
        if (err) {
            dispatch_async(dispatch_get_main_queue(), ^{ completion(nil, err); });
            return;
        }
        NSArray *arr = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
        if (![arr isKindOfClass:[NSArray class]]) {
            dispatch_async(dispatch_get_main_queue(), ^{
                completion(nil, DDContentError(1, [NSString stringWithFormat:@"Fabric chưa hỗ trợ hoặc không tìm thấy bản %@.", base]));
            });
            return;
        }
        NSMutableArray<DDFabricLoaderEntry *> *out = [NSMutableArray array];
        for (NSDictionary *item in arr) {
            NSDictionary *loader = [item isKindOfClass:[NSDictionary class]] ? item[@"loader"] : nil;
            NSString *ver = loader[@"version"];
            if (![ver isKindOfClass:[NSString class]] || !ver.length) continue;
            DDFabricLoaderEntry *e = [[DDFabricLoaderEntry alloc] init];
            e.version = ver;
            e.stable = [loader[@"stable"] boolValue];
            [out addObject:e];
            if (out.count >= 25) break;
        }
        dispatch_async(dispatch_get_main_queue(), ^{ completion(out, nil); });
    }] resume];
}

- (void)installFabricForMinecraft:(NSString *)mcVersion
                    loaderVersion:(NSString *)loaderVersion
                         progress:(void (^)(float, NSString *))progress
                       completion:(void (^)(NSString *_Nullable, NSError *_Nullable))completion {
    NSString *base = DDExtractBaseMinecraftVersion(mcVersion);
    if (!DDIsVersionInstalled(base)) {
        completion(nil, DDContentError(2, [NSString stringWithFormat:@"Hãy tải Minecraft %@ (bản gốc) trước khi cài Fabric.", base]));
        return;
    }
    NSString *urlStr = [NSString stringWithFormat:@"%@/versions/loader/%@/%@/profile/json",
                        kFabricMeta, DDURLEncode(base), DDURLEncode(loaderVersion)];
    dispatch_async(dispatch_get_main_queue(), ^{
        if (progress) progress(0.05f, @"Đang tải hồ sơ Fabric Loader...");
    });
    DDLogf(@"[Fabric] Fetching %@", urlStr);

    [[self.session dataTaskWithURL:[NSURL URLWithString:urlStr] completionHandler:^(NSData *data, NSURLResponse *resp, NSError *err) {
        if (err || !data.length) {
            dispatch_async(dispatch_get_main_queue(), ^{
                completion(nil, err ?: DDContentError(3, @"Không tải được Fabric profile JSON."));
            });
            return;
        }
        NSInteger status = [(NSHTTPURLResponse *)resp statusCode];
        if (status >= 400) {
            dispatch_async(dispatch_get_main_queue(), ^{
                completion(nil, DDContentError(status, [NSString stringWithFormat:@"Fabric Meta HTTP %ld", (long)status]));
            });
            return;
        }
        NSDictionary *profile = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
        NSString *vid = [profile isKindOfClass:[NSDictionary class]] ? profile[@"id"] : nil;
        if (![vid isKindOfClass:[NSString class]] || !vid.length) {
            dispatch_async(dispatch_get_main_queue(), ^{
                completion(nil, DDContentError(4, @"File Fabric profile JSON không hợp lệ."));
            });
            return;
        }

        // Write version JSON (uses inheritsFrom -> base Minecraft JAR).
        NSString *vDir = DDVersionDir(vid);
        [NSFileManager.defaultManager createDirectoryAtPath:vDir withIntermediateDirectories:YES attributes:nil error:nil];
        NSError *wErr = nil;
        if (![data writeToFile:DDVersionJsonPath(vid) options:NSDataWritingAtomic error:&wErr]) {
            dispatch_async(dispatch_get_main_queue(), ^{ completion(nil, wErr); });
            return;
        }

        // Queue Fabric Maven libraries into shared libraries/.
        NSMutableArray<DDDownloadSpec *> *specs = [NSMutableArray array];
        for (NSDictionary *lib in profile[@"libraries"]) {
            if (![lib isKindOfClass:[NSDictionary class]]) continue;
            if (!DDShouldIncludeMojangLibrary(lib)) continue;
            NSString *coord = lib[@"name"];
            NSString *rel = lib[@"downloads"][@"artifact"][@"path"] ?: DDMavenRelativePath(coord);
            if (!rel.length) continue;
            NSString *artUrl = lib[@"downloads"][@"artifact"][@"url"];
            if (!artUrl.length) {
                NSString *repo = [lib[@"url"] isKindOfClass:[NSString class]] ? lib[@"url"] : @"https://libraries.minecraft.net/";
                if (![repo hasSuffix:@"/"]) repo = [repo stringByAppendingString:@"/"];
                artUrl = [repo stringByAppendingString:rel];
            }
            DDDownloadSpec *sp = [[DDDownloadSpec alloc] init];
            sp.url = artUrl;
            sp.dest = [DDLibrariesDir() stringByAppendingPathComponent:rel];
            sp.sha1 = lib[@"sha1"] ?: lib[@"downloads"][@"artifact"][@"sha1"];
            sp.size = [lib[@"size"] ?: lib[@"downloads"][@"artifact"][@"size"] longLongValue];
            sp.label = rel.lastPathComponent;
            [specs addObject:sp];
        }

        [DDDownloader.shared downloadBatch:specs concurrency:8 progress:^(float f, NSString *s) {
            if (progress) progress(0.10f + 0.90f * f, s);
        } completion:^(NSError *dlErr) {
            if (dlErr) {
                DDLogf(@"[Fabric] Library install failed: %@", dlErr.localizedDescription);
                completion(nil, dlErr);
                return;
            }
            DDLogf(@"[Fabric] Installed %@ (%lu libraries)", vid, (unsigned long)specs.count);
            completion(vid, nil);
        }];
    }] resume];
}

// MARK: - Modrinth API v2

- (void)searchModrinth:(NSString *)query
           projectType:(NSString *)projectType
      minecraftVersion:(NSString *)mcVersion
                loader:(NSString *_Nullable)loader
            completion:(void (^)(NSArray<DDModrinthProject *> *_Nullable, NSError *_Nullable))completion {
    NSString *base = DDExtractBaseMinecraftVersion(mcVersion);
    NSMutableArray<NSArray<NSString *> *> *facets = [NSMutableArray array];
    if (projectType.length) [facets addObject:@[ [NSString stringWithFormat:@"project_type:%@", projectType] ]];
    if (base.length) [facets addObject:@[ [NSString stringWithFormat:@"versions:%@", base] ]];
    if (loader.length) [facets addObject:@[ [NSString stringWithFormat:@"categories:%@", loader] ]];

    NSData *fData = [NSJSONSerialization dataWithJSONObject:facets options:0 error:nil];
    NSString *fStr = [[NSString alloc] initWithData:fData encoding:NSUTF8StringEncoding] ?: @"[]";
    NSString *q = [query stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] ?: @"";
    NSString *urlStr = [NSString stringWithFormat:@"%@/search?query=%@&limit=25&index=downloads&facets=%@",
                        kModrinthAPI, DDURLEncode(q), DDURLEncode(fStr)];

    [[self.session dataTaskWithURL:[NSURL URLWithString:urlStr] completionHandler:^(NSData *data, NSURLResponse *resp, NSError *err) {
        if (err) {
            dispatch_async(dispatch_get_main_queue(), ^{ completion(nil, err); });
            return;
        }
        NSDictionary *root = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
        NSArray *hits = [root isKindOfClass:[NSDictionary class]] ? root[@"hits"] : nil;
        if (![hits isKindOfClass:[NSArray class]]) {
            dispatch_async(dispatch_get_main_queue(), ^{
                completion(nil, DDContentError(5, @"Không đọc được kết quả tìm kiếm Modrinth."));
            });
            return;
        }
        NSMutableArray<DDModrinthProject *> *out = [NSMutableArray arrayWithCapacity:hits.count];
        for (NSDictionary *h in hits) {
            if (![h isKindOfClass:[NSDictionary class]]) continue;
            DDModrinthProject *p = [[DDModrinthProject alloc] init];
            p.projectId = h[@"project_id"] ?: @"";
            p.slug = h[@"slug"] ?: @"";
            p.title = h[@"title"] ?: p.slug;
            p.summary = h[@"description"] ?: @"";
            p.projectType = h[@"project_type"] ?: projectType;
            p.iconURL = [h[@"icon_url"] isKindOfClass:[NSString class]] ? h[@"icon_url"] : nil;
            p.downloads = [h[@"downloads"] longLongValue];
            [out addObject:p];
        }
        dispatch_async(dispatch_get_main_queue(), ^{ completion(out, nil); });
    }] resume];
}

- (void)fetchBestVersionForProject:(NSString *)projectIdOrSlug
                  minecraftVersion:(NSString *)mcVersion
                            loader:(NSString *_Nullable)loader
                        completion:(void (^)(DDModrinthFile *_Nullable, NSError *_Nullable))completion {
    NSString *base = DDExtractBaseMinecraftVersion(mcVersion);
    NSMutableString *urlStr = [NSMutableString stringWithFormat:@"%@/project/%@/version?",
                               kModrinthAPI, DDURLEncode(projectIdOrSlug)];
    if (base.length) {
        NSString *gv = [NSString stringWithFormat:@"[\"%@\"]", base];
        [urlStr appendFormat:@"game_versions=%@&", DDURLEncode(gv)];
    }
    if (loader.length) {
        NSString *ld = [NSString stringWithFormat:@"[\"%@\"]", loader];
        [urlStr appendFormat:@"loaders=%@&", DDURLEncode(ld)];
    }

    [[self.session dataTaskWithURL:[NSURL URLWithString:urlStr] completionHandler:^(NSData *data, NSURLResponse *resp, NSError *err) {
        if (err) {
            dispatch_async(dispatch_get_main_queue(), ^{ completion(nil, err); });
            return;
        }
        NSArray *vers = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
        if (![vers isKindOfClass:[NSArray class]] || vers.count == 0) {
            dispatch_async(dispatch_get_main_queue(), ^{
                completion(nil, DDContentError(6, [NSString stringWithFormat:@"Không có bản tương thích cho Minecraft %@.", base]));
            });
            return;
        }
        // Prefer release > beta > alpha.
        NSDictionary *chosen = nil;
        for (NSString *vtype in @[ @"release", @"beta", @"alpha" ]) {
            for (NSDictionary *v in vers) {
                if ([v[@"version_type"] isEqualToString:vtype]) { chosen = v; break; }
            }
            if (chosen) break;
        }
        if (!chosen) chosen = vers.firstObject;

        NSArray *files = chosen[@"files"];
        NSDictionary *primary = nil;
        for (NSDictionary *f in files) {
            if ([f[@"primary"] boolValue]) { primary = f; break; }
        }
        if (!primary && [files isKindOfClass:[NSArray class]]) primary = files.firstObject;
        if (![primary isKindOfClass:[NSDictionary class]] || ![primary[@"url"] length]) {
            dispatch_async(dispatch_get_main_queue(), ^{
                completion(nil, DDContentError(7, @"Phiên bản Modrinth không có tệp tải về."));
            });
            return;
        }

        DDModrinthFile *mf = [[DDModrinthFile alloc] init];
        mf.filename = primary[@"filename"] ?: @"download.jar";
        mf.url = primary[@"url"];
        mf.sha1 = [primary[@"hashes"] isKindOfClass:[NSDictionary class]] ? primary[@"hashes"][@"sha1"] : nil;
        mf.size = [primary[@"size"] longLongValue];
        mf.versionNumber = chosen[@"version_number"] ?: @"";

        NSMutableArray<NSString *> *deps = [NSMutableArray array];
        for (NSDictionary *d in chosen[@"dependencies"]) {
            if ([d[@"dependency_type"] isEqualToString:@"required"] && [d[@"project_id"] isKindOfClass:[NSString class]]) {
                [deps addObject:d[@"project_id"]];
            }
        }
        mf.requiredDependencyIds = deps;
        dispatch_async(dispatch_get_main_queue(), ^{ completion(mf, nil); });
    }] resume];
}

- (NSString *)subdirForProjectType:(NSString *)projectType {
    if ([projectType isEqualToString:@"shader"]) return @"shaderpacks";
    if ([projectType isEqualToString:@"resourcepack"]) return @"resourcepacks";
    return @"mods";
}

- (void)installModrinthProject:(DDModrinthProject *)project
              minecraftVersion:(NSString *)mcVersion
                   intoGameDir:(NSString *)gameDir
                      progress:(void (^)(NSString *))progress
                    completion:(void (^)(NSString *_Nullable, NSError *_Nullable))completion {
    NSString *loader = [project.projectType isEqualToString:@"mod"] ? @"fabric" : nil;
    NSString *destDir = [gameDir stringByAppendingPathComponent:[self subdirForProjectType:project.projectType]];
    [NSFileManager.defaultManager createDirectoryAtPath:destDir withIntermediateDirectories:YES attributes:nil error:nil];

    if (progress) progress([NSString stringWithFormat:@"Đang tìm bản %@ cho %@...", project.title, DDExtractBaseMinecraftVersion(mcVersion)]);

    [self fetchBestVersionForProject:(project.projectId.length ? project.projectId : project.slug)
                    minecraftVersion:mcVersion
                              loader:loader
                          completion:^(DDModrinthFile *file, NSError *err) {
        if (err || !file) {
            if (completion) completion(nil, err ?: DDContentError(8, @"Không tìm thấy bản tải."));
            return;
        }
        NSMutableArray<DDDownloadSpec *> *specs = [NSMutableArray array];
        DDDownloadSpec *mainSpec = [[DDDownloadSpec alloc] init];
        mainSpec.url = file.url;
        mainSpec.dest = [destDir stringByAppendingPathComponent:file.filename];
        mainSpec.sha1 = file.sha1;
        mainSpec.size = file.size;
        mainSpec.label = file.filename;
        [specs addObject:mainSpec];

        // Resolve direct required dependencies for mods (depth 1).
        NSArray<NSString *> *deps = ([project.projectType isEqualToString:@"mod"]) ? file.requiredDependencyIds : @[];
        dispatch_group_t grp = dispatch_group_create();
        NSMutableArray<DDDownloadSpec *> *depSpecs = [NSMutableArray array];
        for (NSString *depId in deps) {
            dispatch_group_enter(grp);
            [self fetchBestVersionForProject:depId minecraftVersion:mcVersion loader:@"fabric" completion:^(DDModrinthFile *df, NSError *de) {
                if (df && df.url.length) {
                    DDDownloadSpec *ds = [[DDDownloadSpec alloc] init];
                    ds.url = df.url;
                    ds.dest = [destDir stringByAppendingPathComponent:df.filename];
                    ds.sha1 = df.sha1;
                    ds.size = df.size;
                    ds.label = df.filename;
                    @synchronized (depSpecs) { [depSpecs addObject:ds]; }
                }
                dispatch_group_leave(grp);
            }];
        }

        dispatch_group_notify(grp, dispatch_get_main_queue(), ^{
            [specs addObjectsFromArray:depSpecs];
            if (progress) {
                progress(depSpecs.count > 0
                         ? [NSString stringWithFormat:@"Đang tải %@ (+%lu phụ thuộc)...", file.filename, (unsigned long)depSpecs.count]
                         : [NSString stringWithFormat:@"Đang tải %@...", file.filename]);
            }
            [DDDownloader.shared downloadBatch:specs concurrency:4 progress:^(float f, NSString *s) {
                if (progress) progress(s);
            } completion:^(NSError *dlErr) {
                if (dlErr) {
                    if (completion) completion(nil, dlErr);
                    return;
                }
                DDLogf(@"[Modrinth] Installed %@ -> %@ (+%lu deps)", project.title, mainSpec.dest, (unsigned long)depSpecs.count);
                if (completion) completion(file.filename, nil);
            }];
        });
    }];
}

- (void)loadIconForURL:(NSString *)urlString completion:(void (^)(UIImage *_Nullable))completion {
    if (!urlString.length) { completion(nil); return; }
    UIImage *cached = [self.iconCache objectForKey:urlString];
    if (cached) { completion(cached); return; }
    NSURL *url = [NSURL URLWithString:urlString];
    if (!url) { completion(nil); return; }
    [[self.session dataTaskWithURL:url completionHandler:^(NSData *data, NSURLResponse *resp, NSError *err) {
        UIImage *img = (data.length && !err) ? [UIImage imageWithData:data] : nil;
        if (img) [self.iconCache setObject:img forKey:urlString];
        dispatch_async(dispatch_get_main_queue(), ^{ completion(img); });
    }] resume];
}

- (NSArray<NSDictionary<NSString *, NSString *> *> *)recommendedPerformancePacks {
    return @[
        @{ @"slug": @"fabric-api",       @"title": @"Fabric API",      @"type": @"mod",    @"desc": @"Thư viện nền tảng bắt buộc cho hầu hết mod Fabric" },
        @{ @"slug": @"sodium",           @"title": @"Sodium",          @"type": @"mod",    @"desc": @"Tăng FPS vượt trội (tốt nhất với OpenGL/MobileGlues)" },
        @{ @"slug": @"lithium",          @"title": @"Lithium",         @"type": @"mod",    @"desc": @"Tối ưu logic game, AI mob & vật lý — giảm lag CPU" },
        @{ @"slug": @"ferrite-core",     @"title": @"FerriteCore",     @"type": @"mod",    @"desc": @"Giảm 30-45% RAM tiêu thụ — cực hữu ích trên XS Max 4 GB" },
        @{ @"slug": @"entityculling",    @"title": @"Entity Culling",  @"type": @"mod",    @"desc": @"Không vẽ thực thể/rương bị che khuất sau tường" },
        @{ @"slug": @"immediatelyfast",  @"title": @"ImmediatelyFast", @"type": @"mod",    @"desc": @"Tăng tốc vẽ HUD, chữ, biển báo, thực thể" },
        @{ @"slug": @"iris",             @"title": @"Iris Shaders",    @"type": @"mod",    @"desc": @"Chạy shader pack cùng Sodium (chọn backend OpenGL)" },
        @{ @"slug": @"modmenu",          @"title": @"Mod Menu",        @"type": @"mod",    @"desc": @"Xem và chỉnh cấu hình các mod ngay trong game" },
    ];
}

@end
