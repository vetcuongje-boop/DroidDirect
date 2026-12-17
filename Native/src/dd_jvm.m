#import "dd_common.h"

#include <dlfcn.h>
#include <math.h>
#include <pthread.h>
#include <stdatomic.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

typedef int (*DD_JLI_Launch_t)(
    int argc, char **argv,
    int jargc, const char **jargv,
    int appclassc, const char **appclassv,
    const char *fullversion,
    const char *dotversion,
    const char *pname,
    const char *lname,
    uint8_t javaargs,
    uint8_t cpwildcard,
    uint8_t javaw,
    int32_t ergo
);

static _Atomic(void *) gSavedJLILaunch = NULL;
static int gSavedArgc = 0;
static char **gSavedArgv = NULL;
static atomic_bool gJVMRunning = false;
static atomic_bool gJVMHasLaunched = false;

static NSString *const kDDJVMDomain = @"vn.starling.droiddirect.jvm";

static NSError *DDJVMError(NSInteger code, NSString *msg) {
    return [NSError errorWithDomain:kDDJVMDomain code:code userInfo:@{ NSLocalizedDescriptionKey: msg ?: @"JVM error" }];
}

@implementation DDPreflightCheck
@end

@implementation DDPreflightReport
@end

static DDPreflightCheck *DDMakeCheck(NSString *label, BOOL passed, BOOL critical, NSString *detail) {
    DDPreflightCheck *c = [[DDPreflightCheck alloc] init];
    c.label = label;
    c.passed = passed;
    c.critical = critical;
    c.detail = detail;
    return c;
}

DDPreflightReport *DDRunPreflight(NSString *versionId, NSString *backend) {
    NSMutableArray<DDPreflightCheck *> *checks = [NSMutableArray array];
    NSFileManager *fm = NSFileManager.defaultManager;
    NSString *fw = DDResolvedFrameworksDir();
    BOOL useOpenGL = [backend isEqualToString:@"opengl"];

    BOOL jit = DDJITIsEnabled();
    [checks addObject:DDMakeCheck(@"JIT (CS_DEBUGGED)", jit, YES,
                                  jit ? @"Đã bật" : @"Chưa bật — bấm nút TrollStore JIT")];

    NSString *jli = DDResolvedLibJLIPath();
    [checks addObject:DDMakeCheck(@"Java 25 (libjli.dylib)", jli.length > 0, YES,
                                  jli.length ? jli : @"Thiếu java-runtime trong .app")];

    NSString *shims = DDShimsJarPath();
    [checks addObject:DDMakeCheck(@"DroidDirectShims.jar", shims.length > 0, YES,
                                  shims.length ? @"Sẵn sàng" : @"Thiếu shim JAR")];

    NSArray<NSString *> *coreLibs = @[
        @"libSDL3.dylib",
        @"liblwjgl.dylib",
        @"liblwjgl_opengl.dylib",
        @"liblwjgl_stb.dylib",
        @"liblwjgl_vma.dylib",
        @"libopenal.dylib",
        @"libfreetype.dylib",
    ];
    for (NSString *name in coreLibs) {
        NSString *p = fw ? [fw stringByAppendingPathComponent:name] : nil;
        BOOL ok = p && [fm fileExistsAtPath:p];
        [checks addObject:DDMakeCheck(name, ok, YES, ok ? @"OK" : @"Thiếu trong Frameworks/")];
    }

    if (useOpenGL) {
        NSString *mg = fw ? [fw stringByAppendingPathComponent:@"libmobileglues.dylib"] : nil;
        BOOL ok = mg && [fm fileExistsAtPath:mg];
        [checks addObject:DDMakeCheck(@"libmobileglues.dylib (OpenGL)", ok, YES,
                                      ok ? @"OK" : @"Thiếu — hãy chuyển sang Vulkan hoặc thêm MobileGlues")];
    } else {
        NSString *mvk = fw ? [fw stringByAppendingPathComponent:@"libMoltenVK.dylib"] : nil;
        BOOL mvkOk = mvk && [fm fileExistsAtPath:mvk];
        [checks addObject:DDMakeCheck(@"libMoltenVK.dylib (Vulkan 1.4)", mvkOk, YES,
                                      mvkOk ? @"OK" : @"Thiếu MoltenVK v1.4.2")];

        NSString *sc = fw ? [fw stringByAppendingPathComponent:@"libshaderc.dylib"] : nil;
        BOOL scOk = sc && [fm fileExistsAtPath:sc];
        [checks addObject:DDMakeCheck(@"libshaderc.dylib (v2026.4)", scOk, YES,
                                      scOk ? @"OK" : @"Thiếu — build từ GitHub Actions 'Build iOS'")];

        NSString *sp = fw ? [fw stringByAppendingPathComponent:@"libspirv-cross.dylib"] : nil;
        BOOL spOk = sp && [fm fileExistsAtPath:sp];
        [checks addObject:DDMakeCheck(@"libspirv-cross.dylib", spOk, YES,
                                      spOk ? @"OK" : @"Thiếu — build từ GitHub Actions 'Build iOS'")];
    }

    BOOL installed = DDIsVersionInstalled(versionId);
    [checks addObject:DDMakeCheck([NSString stringWithFormat:@"Minecraft %@", versionId], installed, YES,
                                  installed ? @"Đã cài đặt" : @"Chưa tải client/libraries/assets")];

    if (DDIsRuntimeOutsideBundle()) {
        [checks addObject:DDMakeCheck(@"Vị trí runtime", DDIsDopamineRootHide(), NO,
                                      @"Đang nạp từ Documents/runtime (chỉ khuyến nghị trên Dopamine RootHide)")];
    }

    NSInteger missingCrit = 0;
    for (DDPreflightCheck *c in checks) {
        if (c.critical && !c.passed) missingCrit++;
    }
    DDPreflightReport *rep = [[DDPreflightReport alloc] init];
    rep.checks = checks;
    rep.canLaunch = (missingCrit == 0);
    rep.summary = (missingCrit == 0)
        ? @"Tất cả thành phần cốt lõi đã sẵn sàng."
        : [NSString stringWithFormat:@"Còn thiếu %ld mục bắt buộc.", (long)missingCrit];
    return rep;
}

bool DDJVMTryContinueReentry(int argc, char *argv[]) {
    DD_JLI_Launch_t fn = (DD_JLI_Launch_t)atomic_load(&gSavedJLILaunch);
    if (!fn) return false;
    DDLogf(@"[JVM] JLI re-entry on apple_main (saved argc=%d, passed argc=%d)", gSavedArgc, argc);
    int useArgc = (gSavedArgc > 0 && gSavedArgv) ? gSavedArgc : argc;
    char **useArgv = (gSavedArgc > 0 && gSavedArgv) ? gSavedArgv : argv;
    fn(useArgc, useArgv, 0, NULL, 0, NULL, "25.0.5", "25", "java", "openjdk", 0, 1, 0, 1);
    return true;
}

BOOL DDJVMIsRunning(void) {
    return atomic_load(&gJVMRunning) ? YES : NO;
}

BOOL DDJVMHasLaunchedOnce(void) {
    return atomic_load(&gJVMHasLaunched) ? YES : NO;
}

static NSDictionary *_Nullable DDLoadMergedVersionJSON(NSString *versionId, NSError **err) {
    NSData *data = [NSData dataWithContentsOfFile:DDVersionJsonPath(versionId) options:0 error:err];
    if (!data) return nil;
    NSDictionary *ver = [NSJSONSerialization JSONObjectWithData:data options:0 error:err];
    if (![ver isKindOfClass:[NSDictionary class]]) return nil;

    NSString *parentId = ver[@"inheritsFrom"];
    if (!parentId.length) return ver;

    NSDictionary *parent = DDLoadMergedVersionJSON(parentId, err);
    if (!parent) return nil;

    NSMutableDictionary *merged = [parent mutableCopy];
    [merged addEntriesFromDictionary:ver];
    NSMutableArray *libs = [NSMutableArray array];
    if ([ver[@"libraries"] isKindOfClass:[NSArray class]]) [libs addObjectsFromArray:ver[@"libraries"]];
    if ([parent[@"libraries"] isKindOfClass:[NSArray class]]) [libs addObjectsFromArray:parent[@"libraries"]];
    merged[@"libraries"] = libs;
    if (!merged[@"jar"]) merged[@"jar"] = parent[@"jar"] ?: parentId;
    return merged;
}

static NSString *DDMavenArtifactKey(NSString *name) {
    NSArray<NSString *> *parts = [name componentsSeparatedByString:@":"];
    if (parts.count >= 2) {
        return [NSString stringWithFormat:@"%@:%@", parts[0], parts[1]];
    }
    return name;
}

static NSString *_Nullable DDMavenRelativePath(NSString *name) {
    NSArray<NSString *> *parts = [name componentsSeparatedByString:@":"];
    if (parts.count < 3) return nil;
    NSString *group = [parts[0] stringByReplacingOccurrencesOfString:@"." withString:@"/"];
    NSString *artifact = parts[1];
    NSString *version = parts[2];
    if (parts.count >= 4) {
        return [NSString stringWithFormat:@"%@/%@/%@/%@-%@-%@.jar", group, artifact, version, artifact, version, parts[3]];
    }
    return [NSString stringWithFormat:@"%@/%@/%@/%@-%@.jar", group, artifact, version, artifact, version];
}

static NSString *DDBuildClasspath(NSString *versionId, NSDictionary *ver, NSInteger *outMissingLibs) {
    NSMutableArray<NSString *> *entries = [NSMutableArray array];
    NSMutableSet<NSString *> *seenGA = [NSMutableSet set];
    NSFileManager *fm = NSFileManager.defaultManager;
    NSInteger missing = 0;

    // 1. Prepend unsigned iOS shims (ca.weblite.objc, com.mojang.text2speech).
    NSString *shims = DDShimsJarPath();
    if (shims.length) [entries addObject:shims];

    // 2. Libraries (first-seen wins so child/modloader JSON overrides parent).
    for (NSDictionary *lib in ver[@"libraries"]) {
        if (!DDShouldIncludeMojangLibrary(lib)) continue;
        NSString *name = lib[@"name"] ?: @"";
        NSString *ga = DDMavenArtifactKey(name);
        if ([seenGA containsObject:ga]) continue;
        NSString *rel = lib[@"downloads"][@"artifact"][@"path"];
        if (!rel.length && name.length) rel = DDMavenRelativePath(name);
        if (!rel.length) continue;
        NSString *full = [DDLibrariesDir() stringByAppendingPathComponent:rel];
        if ([fm fileExistsAtPath:full]) {
            [seenGA addObject:ga];
            [entries addObject:full];
        } else {
            missing++;
            DDLogf(@"[JVM] WARN: missing library %@", rel);
        }
    }

    // 3. Minecraft client JAR.
    NSString *jarId = ver[@"jar"] ?: versionId;
    NSString *clientJar = DDVersionJarPath(jarId);
    if ([fm fileExistsAtPath:clientJar]) {
        [entries addObject:clientJar];
    }
    if (outMissingLibs) *outMissingLibs = missing;
    return [entries componentsJoinedByString:@":"];
}

static void DDSyncOptionsTxt(NSString *mcDir, NSString *backend) {
    NSString *path = [mcDir stringByAppendingPathComponent:@"options.txt"];
    NSUserDefaults *ud = NSUserDefaults.standardUserDefaults;
    NSInteger rd = [ud integerForKey:DDPrefRenderDistance];
    if (rd < 2 || rd > 32) rd = 6;
    NSInteger guiScale = [ud integerForKey:DDPrefGuiScale];
    if (guiScale < 0 || guiScale > 6) guiScale = 0;

    BOOL existed = [NSFileManager.defaultManager fileExistsAtPath:path];
    NSMutableArray<NSString *> *order = [NSMutableArray array];
    NSMutableDictionary<NSString *, NSString *> *kv = [NSMutableDictionary dictionary];
    if (existed) {
        NSString *raw = [NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:nil];
        for (NSString *line in [raw componentsSeparatedByCharactersInSet:NSCharacterSet.newlineCharacterSet]) {
            NSRange colon = [line rangeOfString:@":"];
            if (colon.location == NSNotFound) continue;
            NSString *k = [line substringToIndex:colon.location];
            NSString *v = [line substringFromIndex:colon.location + 1];
            if (!kv[k]) [order addObject:k];
            kv[k] = v;
        }
    }
    void (^setKey)(NSString *, NSString *) = ^(NSString *k, NSString *v) {
        if (!kv[k]) [order addObject:k];
        kv[k] = v;
    };
    void (^setDefault)(NSString *, NSString *) = ^(NSString *k, NSString *v) {
        if (!kv[k]) {
            [order addObject:k];
            kv[k] = v;
        }
    };

    // Always force iOS-safe rendering/focus keys.
    setKey(@"mipmapLevels", @"0");
    setKey(@"fullscreen", @"false");
    setKey(@"pauseOnLostFocus", @"false");
    setKey(@"narrator", @"0");
    setKey(@"renderDistance", [NSString stringWithFormat:@"%ld", (long)rd]);
    setKey(@"guiScale", [NSString stringWithFormat:@"%ld", (long)guiScale]);
    if ([backend isEqualToString:@"opengl"]) {
        setKey(@"preferredGraphicsBackend", @"opengl");
        setKey(@"graphicsApiPreference", @"prefer_opengl");
    } else if ([backend isEqualToString:@"vulkan"]) {
        setKey(@"preferredGraphicsBackend", @"vulkan");
    } else {
        setKey(@"preferredGraphicsBackend", @"default");
    }

    // Friendly 4 GB XS Max defaults on first creation (user can adjust in-game later).
    setDefault(@"simulationDistance", [NSString stringWithFormat:@"%ld", (long)MIN(rd, 5)]);
    setDefault(@"maxFps", @"60");
    setDefault(@"graphicsMode", @"0");
    setDefault(@"entityShadows", @"false");
    setDefault(@"renderClouds", @"fast");
    setDefault(@"onboardAccessibility", @"false");
    setDefault(@"tutorialStep", @"none");

    NSMutableString *out = [NSMutableString string];
    for (NSString *k in order) {
        [out appendFormat:@"%@:%@\n", k, kv[k]];
    }
    [out writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:nil];
}

static NSArray<NSString *> *DDSplitCustomJvmArgs(NSString *raw) {
    if (!raw.length) return @[];
    NSMutableArray<NSString *> *tokens = [NSMutableArray array];
    NSMutableString *cur = [NSMutableString string];
    BOOL inQuote = NO;
    for (NSUInteger i = 0; i < raw.length; i++) {
        unichar ch = [raw characterAtIndex:i];
        if (ch == '"') {
            inQuote = !inQuote;
        } else if (!inQuote && [NSCharacterSet.whitespaceAndNewlineCharacterSet characterIsMember:ch]) {
            if (cur.length) {
                [tokens addObject:[cur copy]];
                [cur setString:@""];
            }
        } else {
            [cur appendFormat:@"%C", ch];
        }
    }
    if (cur.length) [tokens addObject:[cur copy]];
    return tokens;
}

static void DDStartMemoryWatcher(void) {
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        NSInteger ticks = 0;
        while (atomic_load(&gJVMRunning)) {
            NSInteger avail = DDAvailableMemoryMB();
            NSInteger used = DDMemoryFootprintMB();
            if (avail > 0 && avail < 300) {
                DDLogf(@"[Mem] LOW MEMORY warning: footprint=%ld MB, available=%ld MB", (long)used, (long)avail);
            } else if (ticks % 6 == 0) {
                DDLogf(@"[Mem] footprint=%ld MB, available=%ld MB", (long)used, (long)avail);
            }
            ticks++;
            sleep(10);
        }
    });
}

static void *DDJVMThreadMain(void *ctx) {
    NSString *jliPath = (__bridge_transfer NSString *)ctx;
    @autoreleasepool {
        DDRestoreJVMSignals();
        DDLogf(@"[JVM] dlopen(%@)", jliPath);
        void *handle = dlopen(jliPath.UTF8String, RTLD_GLOBAL | RTLD_NOW);
        if (!handle) {
            DDLogf(@"[JVM] FATAL: dlopen(libjli.dylib) failed: %s", dlerror() ?: "unknown");
            atomic_store(&gJVMRunning, false);
            dispatch_async(dispatch_get_main_queue(), ^{
                [NSNotificationCenter.defaultCenter postNotificationName:DDGameDidExitNotification object:@(-1)];
            });
            return NULL;
        }
        DD_JLI_Launch_t fn = (DD_JLI_Launch_t)dlsym(handle, "JLI_Launch");
        if (!fn) {
            DDLogf(@"[JVM] FATAL: dlsym(JLI_Launch) failed: %s", dlerror() ?: "unknown");
            atomic_store(&gJVMRunning, false);
            dispatch_async(dispatch_get_main_queue(), ^{
                [NSNotificationCenter.defaultCenter postNotificationName:DDGameDidExitNotification object:@(-2)];
            });
            return NULL;
        }
        atomic_store(&gSavedJLILaunch, (void *)fn);
        DDStartMemoryWatcher();
        DDLogf(@"[JVM] Invoking JLI_Launch (argc=%d)...", gSavedArgc);
        int rc = fn(gSavedArgc, gSavedArgv, 0, NULL, 0, NULL, "25.0.5", "25", "java", "openjdk", 0, 1, 0, 1);
        DDLogf(@"[JVM] JLI_Launch returned %d", rc);
        atomic_store(&gJVMRunning, false);
        dispatch_async(dispatch_get_main_queue(), ^{
            [NSNotificationCenter.defaultCenter postNotificationName:DDGameDidExitNotification object:@(rc)];
        });
    }
    return NULL;
}

BOOL DDLaunchMinecraft(NSString *versionId,
                       DDAccount *account,
                       NSString *backend,
                       NSError **outError) {
    if (atomic_load(&gJVMRunning)) {
        if (outError) *outError = DDJVMError(1, @"JVM đang chạy.");
        return NO;
    }
    if (atomic_load(&gJVMHasLaunched)) {
        if (outError) *outError = DDJVMError(2, @"OpenJDK chỉ khởi động được một lần mỗi tiến trình iOS. Hãy đóng hẳn ứng dụng và mở lại để chạy phiên mới.");
        return NO;
    }
    DDEnsureDirectories();
    NSString *javaHome = DDResolvedJavaHome();
    NSString *jliPath = DDResolvedLibJLIPath();
    NSString *fw = DDResolvedFrameworksDir();
    if (!javaHome.length || !jliPath.length) {
        if (outError) *outError = DDJVMError(3, @"Thiếu Java 25 runtime (java-runtime/lib/libjli.dylib).");
        return NO;
    }
    if (!fw.length) {
        if (outError) *outError = DDJVMError(4, @"Thiếu thư mục Frameworks/.");
        return NO;
    }
    if (!DDJITIsEnabled()) {
        if (outError) *outError = DDJVMError(5, @"Chưa bật JIT (CS_DEBUGGED). Hãy bật JIT trước khi chạy game.");
        return NO;
    }

    NSError *jsonErr = nil;
    NSDictionary *ver = DDLoadMergedVersionJSON(versionId, &jsonErr);
    if (!ver) {
        if (outError) *outError = jsonErr ?: DDJVMError(6, @"Không đọc được file version JSON.");
        return NO;
    }
    NSInteger missingLibs = 0;
    NSString *classpath = DDBuildClasspath(versionId, ver, &missingLibs);
    if (missingLibs > 0) {
        DDLogf(@"[JVM] Warning: %ld library jar(s) missing; consider re-verifying version", (long)missingLibs);
    }

    // Bootstrap SDL3 on the main thread before spawning JVM so UIKit_VideoInit
    // and SDL_SetMainReady run safely on the main thread.
    if (!DDSDLBootstrap(YES)) {
        if (outError) *outError = DDJVMError(7, @"Không thể nạp/khởi tạo libSDL3.dylib. Xem tab Nhật ký để biết chi tiết.");
        return NO;
    }

    NSString *mcDir = DDRealPath(DDMinecraftDir());
    NSString *assetsDir = DDRealPath(DDAssetsDir());
    NSString *cacheDir = DDRealPath(DDCachesDir());
    NSString *lwjglCache = [cacheDir stringByAppendingPathComponent:@"lwjgl"];
    NSString *jnaCache = [cacheDir stringByAppendingPathComponent:@"jna"];
    NSString *nettyCache = [cacheDir stringByAppendingPathComponent:@"netty"];
    NSString *tmpCache = [cacheDir stringByAppendingPathComponent:@"tmp"];

    NSFileManager *fm = NSFileManager.defaultManager;
    for (NSString *d in @[ lwjglCache, jnaCache, nettyCache, tmpCache ]) {
        [fm createDirectoryAtPath:d withIntermediateDirectories:YES attributes:nil error:nil];
    }

    BOOL useOpenGL = [backend isEqualToString:@"opengl"];
    NSString *mgPath = [fw stringByAppendingPathComponent:@"libmobileglues.dylib"];
    if (useOpenGL && ![fm fileExistsAtPath:mgPath]) {
        if (outError) *outError = DDJVMError(8, @"Đã chọn OpenGL nhưng thiếu libmobileglues.dylib trong Frameworks/.");
        return NO;
    }

    DDSyncOptionsTxt(mcDir, backend ?: @"vulkan");

    // Heap clamping based on live os_proc_available_memory().
    NSUserDefaults *ud = NSUserDefaults.standardUserDefaults;
    NSInteger reqMB = [ud integerForKey:DDPrefRamMB];
    if (reqMB <= 0) reqMB = DDRecommendedMaxHeapMB();
    NSInteger availMB = DDAvailableMemoryMB();
    NSInteger xmx = reqMB;
    if (availMB > 0 && xmx > availMB - 450) {
        xmx = MAX(512, availMB - 450);
        DDLogf(@"[JVM] Clamped -Xmx from %ldM to %ldM (available=%ldM)", (long)reqMB, (long)xmx, (long)availMB);
    }
    NSInteger xms = MIN(512, xmx);
    NSInteger maxFps = UIScreen.mainScreen.maximumFramesPerSecond;
    if (maxFps < 30 || maxFps > 240) maxFps = 60;

    // Environment variables
    BOOL verboseVk = [ud boolForKey:DDPrefVerboseVulkan];
    setenv("JAVA_HOME", javaHome.UTF8String, 1);
    setenv("HOME", DDBaseDataDir().UTF8String, 1);
    setenv("TMPDIR", tmpCache.UTF8String, 1);
    setenv("POJAV_NATIVEDIR", fw.UTF8String, 1);
    setenv("HACK_IGNORE_START_ON_FIRST_THREAD", "1", 1);
    setenv("LD_LIBRARY_PATH", "", 1);
    setenv("SDL_ORIENTATIONS", "LandscapeLeft LandscapeRight", 1);
    setenv("SDL_ENABLE_SCREEN_KEYBOARD", "0", 1);
    setenv("MVK_CONFIG_FAST_MATH_ENABLED", "0", 1);
    setenv("MVK_CONFIG_RESUME_LOST_DEVICE", "1", 1);
    setenv("MVK_CONFIG_LOG_LEVEL", verboseVk ? "2" : "1", 1);
    setenv("VK_LAYER_PATH", "", 1);
    if (useOpenGL) {
        setenv("SDL_OPENGL_LIBRARY", mgPath.UTF8String, 1);
        setenv("SDL_VIDEO_GL_DRIVER", mgPath.UTF8String, 1);
    } else {
        unsetenv("SDL_OPENGL_LIBRARY");
        unsetenv("SDL_VIDEO_GL_DRIVER");
    }

    if (chdir(mcDir.UTF8String) != 0) {
        DDLogf(@"[JVM] WARN: chdir(%@) failed", mcDir);
    }

    NSMutableArray<NSString *> *args = [NSMutableArray array];
    [args addObject:[javaHome stringByAppendingPathComponent:@"bin/java"]];
    [args addObject:@"-XstartOnFirstThread"];
    [args addObject:[NSString stringWithFormat:@"-Xms%ldM", (long)xms]];
    [args addObject:[NSString stringWithFormat:@"-Xmx%ldM", (long)xmx]];
    [args addObject:@"-XX:MaxMetaspaceSize=384M"];
    [args addObject:@"-XX:ReservedCodeCacheSize=160M"];
    [args addObject:@"-XX:StackShadowPages=32"];
    [args addObject:@"-XX:+UnlockExperimentalVMOptions"];
    [args addObject:@"-XX:+DisablePrimordialThreadGuardPages"];
    [args addObject:@"-XX:+UseG1GC"];
    [args addObject:@"-XX:MaxGCPauseMillis=100"];
    [args addObject:@"-XX:G1NewSizePercent=5"];
    [args addObject:@"-XX:G1ReservePercent=10"];
    [args addObject:@"-XX:MinHeapFreeRatio=5"];
    [args addObject:@"-XX:MaxHeapFreeRatio=15"];
    [args addObject:@"-XX:G1PeriodicGCInterval=15000"];
    [args addObject:@"-XX:+G1PeriodicGCInvokesConcurrent"];
    if (!DDHasEntitlement(@"com.apple.developer.kernel.extended-virtual-addressing")) {
        [args addObject:@"-XX:-UseCompressedClassPointers"];
    }
    [args addObject:@"--enable-native-access=ALL-UNNAMED"];
    [args addObject:@"--add-exports"];
    [args addObject:@"java.base/jdk.internal.misc=ALL-UNNAMED"];

    [args addObject:[NSString stringWithFormat:@"-Duser.dir=%@", mcDir]];
    [args addObject:[NSString stringWithFormat:@"-Djava.io.tmpdir=%@", tmpCache]];
    [args addObject:[NSString stringWithFormat:@"-Djna.tmpdir=%@", jnaCache]];
    [args addObject:[NSString stringWithFormat:@"-Dio.netty.native.workdir=%@", nettyCache]];
    [args addObject:@"-Dio.netty.transport.noNative=true"];
    [args addObject:@"-Dorg.lwjgl.system.allocator=system"];
    [args addObject:@"-Djna.nosys=true"];
    [args addObject:@"-Doshi.os=ios"];
    [args addObject:@"-Dlog4j2.formatMsgNoLookups=true"];
    [args addObject:@"-Djava.prefs.PreferencesFactory=java.util.prefs.FileSystemPreferencesFactory"];
    [args addObject:@"-Djava.awt.headless=true"];
    [args addObject:@"-Djava.net.preferIPv4Stack=true"];
    [args addObject:@"-Dorg.lwjgl.util.Debug=true"];
    [args addObject:[NSString stringWithFormat:@"-DUIScreen.maximumFramesPerSecond=%ld", (long)maxFps]];

    // Writable extract paths for MC 26.2+ NativeLibrariesBootstrap + bundle search paths.
    [args addObject:[NSString stringWithFormat:@"-Dorg.lwjgl.system.SharedLibraryExtractPath=%@", lwjglCache]];
    [args addObject:[NSString stringWithFormat:@"-Dorg.lwjgl.system.SharedLibraryExtractDirectory=%@", lwjglCache]];
    [args addObject:[NSString stringWithFormat:@"-Djava.library.path=%@", fw]];
    [args addObject:[NSString stringWithFormat:@"-Dorg.lwjgl.librarypath=%@", fw]];

    // Absolute native overrides so NativeLibrariesBootstrap never resolves an empty dir.
    [args addObject:[NSString stringWithFormat:@"-Dorg.lwjgl.sdl.libname=%@/libSDL3.dylib", fw]];
    [args addObject:[NSString stringWithFormat:@"-Dorg.lwjgl.spvc.libname=%@/libspirv-cross.dylib", fw]];
    [args addObject:[NSString stringWithFormat:@"-Dorg.lwjgl.shaderc.libname=%@/libshaderc.dylib", fw]];
    [args addObject:[NSString stringWithFormat:@"-Dorg.lwjgl.vulkan.libname=%@/libMoltenVK.dylib", fw]];
    [args addObject:[NSString stringWithFormat:@"-Dorg.lwjgl.openal.libname=%@/libopenal.dylib", fw]];
    [args addObject:[NSString stringWithFormat:@"-Dorg.lwjgl.freetype.libname=%@/libfreetype.dylib", fw]];
    if (useOpenGL) {
        [args addObject:[NSString stringWithFormat:@"-Dorg.lwjgl.opengl.libname=%@", mgPath]];
        [args addObject:[NSString stringWithFormat:@"-Dorg.lwjgl.opengles.libname=%@", mgPath]];
    }

    // User custom JVM args (filter known fatal flags on iOS 16.3 / JDK 25).
    NSString *customRaw = [ud stringForKey:DDPrefJvmArgs];
    for (NSString *tok in DDSplitCustomJvmArgs(customRaw)) {
        if ([tok isEqualToString:@"-XX:+AlwaysPreTouch"] ||
            [tok isEqualToString:@"-XX:+MirrorMappedCodeCache"] ||
            [tok isEqualToString:@"-Djava.security.manager=allow"]) {
            DDLogf(@"[JVM] Ignored unsafe flag for iOS 16.3 / JDK 25: %@", tok);
            continue;
        }
        [args addObject:tok];
    }

    [args addObject:@"-cp"];
    [args addObject:classpath];
    NSString *mainClass = ver[@"mainClass"] ?: @"net.minecraft.client.main.Main";
    [args addObject:mainClass];

    // Game arguments
    DDAccount *acct = account ?: [DDAccount demoAccount];
    NSString *assetIndexId = ver[@"assetIndex"][@"id"] ?: ver[@"assets"] ?: @"default";
    CGSize screenPts = UIScreen.mainScreen.bounds.size;
    CGFloat scale = UIScreen.mainScreen.scale;
    NSInteger gw = (NSInteger)llround(MAX(screenPts.width, screenPts.height) * scale);
    NSInteger gh = (NSInteger)llround(MIN(screenPts.width, screenPts.height) * scale);

    [args addObjectsFromArray:@[
        @"--username", acct.username ?: @"Player",
        @"--version", versionId,
        @"--gameDir", mcDir,
        @"--assetsDir", assetsDir,
        @"--assetIndex", assetIndexId,
        @"--uuid", acct.uuid ?: @"00000000000030008000000000000001",
        @"--accessToken", acct.accessToken ?: @"0",
        @"--clientId", @"0",
        @"--xuid", @"0",
        @"--userType", @"msa",
        @"--versionType", [NSString stringWithFormat:@"DroidDirect/%@", ver[@"type"] ?: @"release"],
        @"--width", [NSString stringWithFormat:@"%ld", (long)gw],
        @"--height", [NSString stringWithFormat:@"%ld", (long)gh],
    ]];
    if (acct.isDemo) {
        [args addObject:@"--demo"];
    }

    DDLogf(@"=== Launching Minecraft %@ (%@) ===", versionId, backend ?: @"vulkan");
    DDLogf(@"%@", DDDiagnosticsSummary());
    DDLogf(@"[JVM] mainClass=%@ heap=%ldM/%ldM screen=%ldx%ld demo=%@ user=%@",
           mainClass, (long)xms, (long)xmx, (long)gw, (long)gh,
           acct.isDemo ? @"YES" : @"NO", acct.username);

    // Deep-copy argv for JLI and apple_main re-entry (kept alive for JVM lifetime).
    int argc = (int)args.count;
    char **argv = (char **)calloc((size_t)argc + 1, sizeof(char *));
    if (!argv) {
        if (outError) *outError = DDJVMError(9, @"Không đủ bộ nhớ cấp phát argv.");
        return NO;
    }
    for (int i = 0; i < argc; i++) {
        argv[i] = strdup(args[i].UTF8String ?: "");
    }
    gSavedArgc = argc;
    gSavedArgv = argv;
    atomic_store(&gJVMHasLaunched, true);
    atomic_store(&gJVMRunning, true);

    pthread_attr_t attr;
    pthread_attr_init(&attr);
    pthread_attr_setstacksize(&attr, 4 * 1024 * 1024);
    pthread_attr_setdetachstate(&attr, PTHREAD_CREATE_DETACHED);
    pthread_t tid;
    int rc = pthread_create(&tid, &attr, DDJVMThreadMain, (__bridge_retained void *)[jliPath copy]);
    pthread_attr_destroy(&attr);
    if (rc != 0) {
        atomic_store(&gJVMRunning, false);
        if (outError) *outError = DDJVMError(10, [NSString stringWithFormat:@"pthread_create failed (%d)", rc]);
        return NO;
    }
    return YES;
}

void DDRunJavaVersionProbe(void (^completion)(BOOL ok, NSString *summary)) {
    // Non-destructive dyld/dlsym probe: verifies Mach-O loading and required
    // symbols without consuming the single in-process JLI_Launch slot.
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSMutableString *rep = [NSMutableString stringWithString:@"=== Dylib & Runtime Probe ===\n"];
        BOOL allOk = YES;

        NSString *jh = DDResolvedJavaHome();
        if (jh.length) {
            NSString *rel = [NSString stringWithContentsOfFile:[jh stringByAppendingPathComponent:@"release"]
                                                      encoding:NSUTF8StringEncoding error:nil];
            for (NSString *line in [rel componentsSeparatedByCharactersInSet:NSCharacterSet.newlineCharacterSet]) {
                if ([line hasPrefix:@"JAVA_VERSION="] || [line hasPrefix:@"OS_ARCH="] || [line hasPrefix:@"OS_NAME="]) {
                    [rep appendFormat:@"  %@\n", line];
                }
            }
        }

        BOOL (^probeLib)(NSString *, NSString *, NSString *_Nullable) = ^BOOL(NSString *label, NSString *path, NSString *sym) {
            if (!path.length || ![NSFileManager.defaultManager fileExistsAtPath:path]) {
                [rep appendFormat:@"[MISS] %@\n", label];
                return NO;
            }
            void *h = dlopen(path.UTF8String, RTLD_LAZY | RTLD_LOCAL);
            if (!h) {
                [rep appendFormat:@"[FAIL] %@: %s\n", label, dlerror() ?: "dlopen failed"];
                return NO;
            }
            if (sym.length && !dlsym(h, sym.UTF8String)) {
                [rep appendFormat:@"[FAIL] %@ missing symbol %@\n", label, sym];
                return NO;
            }
            [rep appendFormat:@"[ OK ] %@%@\n", label, sym.length ? [NSString stringWithFormat:@" (%@)", sym] : @""];
            return YES;
        };

        allOk &= probeLib(@"libjli.dylib", DDResolvedLibJLIPath(), @"JLI_Launch");
        NSString *fw = DDResolvedFrameworksDir();
        NSArray<NSArray<NSString *> *> *targets = @[
            @[ @"libSDL3.dylib", @"SDL_SetMainReady" ],
            @[ @"liblwjgl.dylib", @"JNI_OnLoad" ],
            @[ @"liblwjgl_stb.dylib", @"" ],
            @[ @"liblwjgl_opengl.dylib", @"" ],
            @[ @"liblwjgl_vma.dylib", @"" ],
            @[ @"libMoltenVK.dylib", @"vkCreateInstance" ],
            @[ @"libshaderc.dylib", @"shaderc_compile_options_set_max_id_bound" ],
            @[ @"libspirv-cross.dylib", @"spvc_context_create" ],
            @[ @"libopenal.dylib", @"alcOpenDevice" ],
            @[ @"libfreetype.dylib", @"FT_Init_FreeType" ],
        ];
        for (NSArray<NSString *> *t in targets) {
            NSString *p = fw ? [fw stringByAppendingPathComponent:t[0]] : nil;
            allOk &= probeLib(t[0], p, t[1].length ? t[1] : nil);
        }
        NSString *mg = fw ? [fw stringByAppendingPathComponent:@"libmobileglues.dylib"] : nil;
        if (mg && [NSFileManager.defaultManager fileExistsAtPath:mg]) {
            probeLib(@"libmobileglues.dylib (optional)", mg, @"glGetString");
        } else {
            [rep appendString:@"[INFO] libmobileglues.dylib not bundled (optional OpenGL fallback)\n"];
        }
        DDLogf(@"%@", rep);
        dispatch_async(dispatch_get_main_queue(), ^{
            if (completion) completion(allOk, rep);
        });
    });
}
