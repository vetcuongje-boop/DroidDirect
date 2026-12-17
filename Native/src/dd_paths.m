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

NSString *DDInstancesDir(void) {
    return [DDBaseDataDir() stringByAppendingPathComponent:@"instances"];
}

NSString *DDActiveGameDir(void) {
    DDProfile *p = DDProfileManager.shared.activeProfile;
    if (p && p.gameDir.length) return p.gameDir;
    return DDMinecraftDir();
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

NSString *DDMobileGluesDir(void) {
    NSString *dir = [DDCachesDir() stringByAppendingPathComponent:@"mobileglues"];
    [NSFileManager.defaultManager createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];
    return DDRealPath(dir);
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

BOOL DDHasMobileGluesSupport(void) {
    NSString *fw = DDResolvedFrameworksDir();
    if (!fw.length) return NO;
    NSFileManager *fm = NSFileManager.defaultManager;
    return [fm fileExistsAtPath:[fw stringByAppendingPathComponent:@"libmobileglues.dylib"]]
        && [fm fileExistsAtPath:[fw stringByAppendingPathComponent:@"libEGL.framework/libEGL"]]
        && [fm fileExistsAtPath:[fw stringByAppendingPathComponent:@"libGLESv2.framework/libGLESv2"]];
}

NSString *DDShimsJarPath(void) {
    NSFileManager *fm = NSFileManager.defaultManager;
    NSString *bundled = [NSBundle.mainBundle.bundlePath stringByAppendingPathComponent:@"DroidDirectShims.jar"];
    if ([fm fileExistsAtPath:bundled]) return DDRealPath(bundled);
    NSString *external = [DDBaseDataDir() stringByAppendingPathComponent:@"runtime/DroidDirectShims.jar"];
    if ([fm fileExistsAtPath:external]) return DDRealPath(external);
    return nil;
}

void DDEnsureGameDirLayout(NSString *gameDir) {
    if (!gameDir.length) return;
    NSFileManager *fm = NSFileManager.defaultManager;
    NSArray<NSString *> *subs = @[ @"mods", @"resourcepacks", @"shaderpacks", @"saves", @"config", @"screenshots", @"logs" ];
    [fm createDirectoryAtPath:gameDir withIntermediateDirectories:YES attributes:nil error:nil];
    for (NSString *sub in subs) {
        [fm createDirectoryAtPath:[gameDir stringByAppendingPathComponent:sub]
      withIntermediateDirectories:YES attributes:nil error:nil];
    }
}

void DDEnsureDirectories(void) {
    NSFileManager *fm = NSFileManager.defaultManager;
    NSString *mc = DDMinecraftDir();
    NSArray<NSString *> *dirs = @[
        DDBaseDataDir(),
        mc,
        DDInstancesDir(),
        [mc stringByAppendingPathComponent:@"versions"],
        [mc stringByAppendingPathComponent:@"libraries"],
        [mc stringByAppendingPathComponent:@"assets/indexes"],
        [mc stringByAppendingPathComponent:@"assets/objects"],
        [DDBaseDataDir() stringByAppendingPathComponent:@"runtime/Frameworks"],
        DDLogsDir(),
        [DDCachesDir() stringByAppendingPathComponent:@"lwjgl"],
        [DDCachesDir() stringByAppendingPathComponent:@"jna"],
        [DDCachesDir() stringByAppendingPathComponent:@"netty"],
        [DDCachesDir() stringByAppendingPathComponent:@"tmp"],
        [DDCachesDir() stringByAppendingPathComponent:@"mobileglues"],
        [DDCachesDir() stringByAppendingPathComponent:@"icons"],
    ];
    for (NSString *d in dirs) {
        [fm createDirectoryAtPath:d withIntermediateDirectories:YES attributes:nil error:nil];
    }
    DDEnsureGameDirLayout(mc);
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

static BOOL DDIsVersionInstalledDepth(NSString *versionId, int depth) {
    if (!versionId.length || depth > 4) return NO;
    NSFileManager *fm = NSFileManager.defaultManager;
    NSString *jsonPath = DDVersionJsonPath(versionId);
    if (![fm fileExistsAtPath:jsonPath]) return NO;

    NSData *data = [NSData dataWithContentsOfFile:jsonPath];
    NSDictionary *obj = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
    if ([obj isKindOfClass:[NSDictionary class]]) {
        NSString *parent = obj[@"inheritsFrom"];
        if ([parent isKindOfClass:[NSString class]] && parent.length > 0) {
            return DDIsVersionInstalledDepth(parent, depth + 1);
        }
    }

    NSString *jarPath = DDVersionJarPath(versionId);
    if (![fm fileExistsAtPath:jarPath]) return NO;
    NSDictionary *attrs = [fm attributesOfItemAtPath:jarPath error:nil];
    return attrs.fileSize > 1024;
}

BOOL DDIsVersionInstalled(NSString *versionId) {
    return DDIsVersionInstalledDepth(versionId, 0);
}

NSArray<NSString *> *DDInstalledVersionIds(void) {
    NSFileManager *fm = NSFileManager.defaultManager;
    NSArray<NSString *> *items = [fm contentsOfDirectoryAtPath:DDVersionsDir() error:nil];
    NSMutableArray<NSString *> *out = [NSMutableArray array];
    for (NSString *name in items) {
        if ([name hasPrefix:@"."]) continue;
        if (DDIsVersionInstalled(name)) {
            [out addObject:name];
        }
    }
    return [out sortedArrayUsingComparator:^NSComparisonResult(NSString *a, NSString *b) {
        BOOL aMod = [a hasPrefix:@"fabric-loader-"];
        BOOL bMod = [b hasPrefix:@"fabric-loader-"];
        if (aMod != bMod) return aMod ? NSOrderedAscending : NSOrderedDescending;
        return [b compare:a options:NSNumericSearch];
    }];
}

NSString *DDExtractBaseMinecraftVersion(NSString *versionId) {
    if (!versionId.length) return @DD_DEFAULT_MC;
    NSString *jsonPath = DDVersionJsonPath(versionId);
    NSData *data = [NSData dataWithContentsOfFile:jsonPath];
    NSDictionary *obj = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
    if ([obj isKindOfClass:[NSDictionary class]]) {
        NSString *parent = obj[@"inheritsFrom"];
        if ([parent isKindOfClass:[NSString class]] && parent.length) {
            return DDExtractBaseMinecraftVersion(parent);
        }
    }
    // Fallback parse for "fabric-loader-<loader>-<mc>"
    if ([versionId hasPrefix:@"fabric-loader-"]) {
        NSString *rest = [versionId substringFromIndex:@"fabric-loader-".length];
        NSRange dash = [rest rangeOfString:@"-" options:NSBackwardsSearch];
        if (dash.location != NSNotFound && dash.location + 1 < rest.length) {
            return [rest substringFromIndex:dash.location + 1];
        }
    }
    return versionId;
}

NSString *_Nullable DDMavenRelativePath(NSString *coordinate) {
    if (!coordinate.length) return nil;
    NSString *ext = @"jar";
    NSString *core = coordinate;
    NSRange at = [coordinate rangeOfString:@"@"];
    if (at.location != NSNotFound) {
        ext = [coordinate substringFromIndex:at.location + 1];
        core = [coordinate substringToIndex:at.location];
    }
    NSArray<NSString *> *parts = [core componentsSeparatedByString:@":"];
    if (parts.count < 3) return nil;
    NSString *group = [parts[0] stringByReplacingOccurrencesOfString:@"." withString:@"/"];
    NSString *artifact = parts[1];
    NSString *version = parts[2];
    if (parts.count >= 4 && parts[3].length) {
        return [NSString stringWithFormat:@"%@/%@/%@/%@-%@-%@.%@", group, artifact, version, artifact, version, parts[3], ext];
    }
    return [NSString stringWithFormat:@"%@/%@/%@/%@-%@.%@", group, artifact, version, artifact, version, ext];
}

unsigned long long DDDirectorySizeBytes(NSString *dirPath) {
    if (!dirPath.length) return 0;
    NSFileManager *fm = NSFileManager.defaultManager;
    BOOL isDir = NO;
    if (![fm fileExistsAtPath:dirPath isDirectory:&isDir]) return 0;
    if (!isDir) {
        return [fm attributesOfItemAtPath:dirPath error:nil].fileSize;
    }
    unsigned long long total = 0;
    NSDirectoryEnumerator<NSString *> *en = [fm enumeratorAtPath:dirPath];
    NSString *rel = nil;
    while ((rel = [en nextObject])) {
        NSDictionary *attrs = en.fileAttributes;
        if ([attrs.fileType isEqualToString:NSFileTypeRegular]) {
            total += attrs.fileSize;
        }
    }
    return total;
}
