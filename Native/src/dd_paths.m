#import "dd_common.h"

#include <limits.h>
#include <stdlib.h>

NSString *DDRealPath(NSString *path) {
    if (!path.length) return @"";
    // Always use C realpath() instead of NSURL.resolvingSymlinksInPath so
    // `/private` is preserved (required for OpenJDK/LWJGL canonical paths).
    char *resolved = realpath(path.UTF8String, NULL);
    if (resolved) {
        NSString *out = [NSString stringWithUTF8String:resolved] ?: path;
        free(resolved);
        return out;
    }
    return path;
}

NSString *DDBaseDataDir(void) {
    static NSString *cached = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSFileManager *fm = NSFileManager.defaultManager;
        NSString *docs = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject;
        if (!docs.length) {
            docs = [NSHomeDirectory() stringByAppendingPathComponent:@"Documents"];
        }
        NSString *candidate;
        if (DDIsUnsandboxed()) {
            candidate = [docs stringByAppendingPathComponent:@"DroidDirect"];
        } else {
            // Preserve HorizonDroid/Native (029fcad) sandbox path in Files.app.
            candidate = [docs stringByAppendingPathComponent:@"Native"];
        }
        NSError *err = nil;
        if (![fm fileExistsAtPath:candidate]) {
            [fm createDirectoryAtPath:candidate withIntermediateDirectories:YES attributes:nil error:&err];
        }
        if (err) {
            NSString *caches = NSSearchPathForDirectoriesInDomains(NSCachesDirectory, NSUserDomainMask, YES).firstObject
                               ?: NSTemporaryDirectory();
            candidate = [caches stringByAppendingPathComponent:@"DroidDirect"];
            [fm createDirectoryAtPath:candidate withIntermediateDirectories:YES attributes:nil error:nil];
        }
        cached = DDRealPath(candidate);
    });
    return cached;
}

NSString *DDMinecraftDir(void) {
    return [DDBaseDataDir() stringByAppendingPathComponent:@".minecraft"];
}

NSString *DDVersionsDir(void) {
    return [DDMinecraftDir() stringByAppendingPathComponent:@"versions"];
}

NSString *DDLibrariesDir(void) {
    return [DDMinecraftDir() stringByAppendingPathComponent:@"libraries"];
}

NSString *DDAssetsDir(void) {
    return [DDMinecraftDir() stringByAppendingPathComponent:@"assets"];
}

NSString *DDCachesDir(void) {
    static NSString *cached = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSString *base = NSSearchPathForDirectoriesInDomains(NSCachesDirectory, NSUserDomainMask, YES).firstObject;
        if (!base.length || DDIsUnsandboxed()) {
            base = [DDBaseDataDir() stringByAppendingPathComponent:@"cache"];
        } else {
            base = [base stringByAppendingPathComponent:@"DroidDirect"];
        }
        [NSFileManager.defaultManager createDirectoryAtPath:base withIntermediateDirectories:YES attributes:nil error:nil];
        cached = DDRealPath(base);
    });
    return cached;
}

NSString *DDLogsDir(void) {
    return [DDBaseDataDir() stringByAppendingPathComponent:@"logs"];
}

NSString *DDLatestLogPath(void) {
    return [DDLogsDir() stringByAppendingPathComponent:@"latestlog.txt"];
}

NSString *DDPrevLogPath(void) {
    return [DDLogsDir() stringByAppendingPathComponent:@"latestlog.prev.txt"];
}

NSString *DDAuthFallbackPath(void) {
    return [DDBaseDataDir() stringByAppendingPathComponent:@"account_session.json"];
}

static NSString *DDFindJLIInside(NSString *javaHome) {
    if (!javaHome.length) return nil;
    NSFileManager *fm = NSFileManager.defaultManager;
    NSArray<NSString *> *rel = @[ @"lib/libjli.dylib", @"lib/jli/libjli.dylib" ];
    for (NSString *r in rel) {
        NSString *p = [javaHome stringByAppendingPathComponent:r];
        if ([fm fileExistsAtPath:p]) return DDRealPath(p);
    }
    return nil;
}

NSString *DDResolvedJavaHome(void) {
    NSString *bundled = [NSBundle.mainBundle.bundlePath stringByAppendingPathComponent:@"java-runtime"];
    if (DDFindJLIInside(bundled)) return DDRealPath(bundled);

    NSString *external = [DDBaseDataDir() stringByAppendingPathComponent:@"runtime/java-runtime"];
    if (DDFindJLIInside(external)) return DDRealPath(external);

    return nil;
}

NSString *DDResolvedLibJLIPath(void) {
    return DDFindJLIInside(DDResolvedJavaHome());
}

NSString *DDResolvedFrameworksDir(void) {
    NSFileManager *fm = NSFileManager.defaultManager;
    NSString *bundled = [NSBundle.mainBundle.bundlePath stringByAppendingPathComponent:@"Frameworks"];
    NSString *external = [DDBaseDataDir() stringByAppendingPathComponent:@"runtime/Frameworks"];
    BOOL bundledHasSDL = [fm fileExistsAtPath:[bundled stringByAppendingPathComponent:@"libSDL3.dylib"]];
    BOOL externalHasSDL = [fm fileExistsAtPath:[external stringByAppendingPathComponent:@"libSDL3.dylib"]];
    if (bundledHasSDL) return DDRealPath(bundled);
    if (externalHasSDL) return DDRealPath(external);
    if ([fm fileExistsAtPath:bundled]) return DDRealPath(bundled);
    return nil;
}

BOOL DDIsRuntimeOutsideBundle(void) {
    NSString *bundleRoot = DDRealPath(NSBundle.mainBundle.bundlePath);
    NSString *jh = DDResolvedJavaHome();
    NSString *fw = DDResolvedFrameworksDir();
    if (jh.length && ![jh hasPrefix:bundleRoot]) return YES;
    if (fw.length && ![fw hasPrefix:bundleRoot]) return YES;
    return NO;
}

NSString *DDShimsJarPath(void) {
    NSFileManager *fm = NSFileManager.defaultManager;
    NSString *bundled = [NSBundle.mainBundle.bundlePath stringByAppendingPathComponent:@"DroidDirectShims.jar"];
    if ([fm fileExistsAtPath:bundled]) return DDRealPath(bundled);
    NSString *external = [DDBaseDataDir() stringByAppendingPathComponent:@"runtime/DroidDirectShims.jar"];
    if ([fm fileExistsAtPath:external]) return DDRealPath(external);
    return nil;
}

void DDEnsureDirectories(void) {
    NSFileManager *fm = NSFileManager.defaultManager;
    NSString *mc = DDMinecraftDir();
    NSArray<NSString *> *dirs = @[
        DDBaseDataDir(),
        mc,
        [mc stringByAppendingPathComponent:@"versions"],
        [mc stringByAppendingPathComponent:@"libraries"],
        [mc stringByAppendingPathComponent:@"assets/indexes"],
        [mc stringByAppendingPathComponent:@"assets/objects"],
        [mc stringByAppendingPathComponent:@"mods"],
        [mc stringByAppendingPathComponent:@"resourcepacks"],
        [mc stringByAppendingPathComponent:@"shaderpacks"],
        [mc stringByAppendingPathComponent:@"logs"],
        [DDBaseDataDir() stringByAppendingPathComponent:@"runtime/Frameworks"],
        DDLogsDir(),
        [DDCachesDir() stringByAppendingPathComponent:@"lwjgl"],
        [DDCachesDir() stringByAppendingPathComponent:@"jna"],
        [DDCachesDir() stringByAppendingPathComponent:@"netty"],
        [DDCachesDir() stringByAppendingPathComponent:@"tmp"],
    ];
    for (NSString *d in dirs) {
        [fm createDirectoryAtPath:d withIntermediateDirectories:YES attributes:nil error:nil];
    }
}

NSString *DDVersionDir(NSString *versionId) {
    return [DDVersionsDir() stringByAppendingPathComponent:versionId ?: @""];
}

NSString *DDVersionJsonPath(NSString *versionId) {
    NSString *v = versionId ?: @"";
    return [[DDVersionDir(v) stringByAppendingPathComponent:v] stringByAppendingPathExtension:@"json"];
}

NSString *DDVersionJarPath(NSString *versionId) {
    NSString *v = versionId ?: @"";
    return [[DDVersionDir(v) stringByAppendingPathComponent:v] stringByAppendingPathExtension:@"jar"];
}

BOOL DDIsVersionInstalled(NSString *versionId) {
    if (!versionId.length) return NO;
    NSFileManager *fm = NSFileManager.defaultManager;
    NSString *jsonPath = DDVersionJsonPath(versionId);
    NSString *jarPath = DDVersionJarPath(versionId);
    if (![fm fileExistsAtPath:jsonPath] || ![fm fileExistsAtPath:jarPath]) return NO;
    NSDictionary *attrs = [fm attributesOfItemAtPath:jarPath error:nil];
    return attrs.fileSize > 1024;
}

NSArray<NSString *> *DDInstalledVersionIds(void) {
    NSFileManager *fm = NSFileManager.defaultManager;
    NSArray<NSString *> *items = [fm contentsOfDirectoryAtPath:DDVersionsDir() error:nil];
    NSMutableArray<NSString *> *out = [NSMutableArray array];
    for (NSString *name in items) {
        if (DDIsVersionInstalled(name)) {
            [out addObject:name];
        }
    }
    return [out sortedArrayUsingComparator:^NSComparisonResult(NSString *a, NSString *b) {
        return [b compare:a options:NSNumericSearch];
    }];
}
