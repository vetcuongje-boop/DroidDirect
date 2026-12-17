#import "dd_common.h"

#import <UIKit/UIKit.h>
#include <dlfcn.h>
#include <errno.h>
#include <mach/mach.h>
#include <mach-o/dyld.h>
#include <os/proc.h>
#include <signal.h>
#include <spawn.h>
#include <string.h>
#include <sys/sysctl.h>
#include <sys/wait.h>
#include <unistd.h>

#define DD_CS_OPS_STATUS 0u
#define DD_CS_DEBUGGED   0x10000000u
#define DD_CS_PLATFORM   0x04000000u

#define DD_PT_TRACE_ME   0
#define DD_PT_DETACH     11

extern int csops(pid_t pid, unsigned int ops, void *useraddr, size_t usersize);
extern int ptrace(int request, pid_t pid, caddr_t addr, int data);
extern char **environ;

typedef struct __DDSecTask *DDSecTaskRef;
typedef DDSecTaskRef (*dd_sectask_create_fn)(CFAllocatorRef);
typedef CFTypeRef (*dd_sectask_copy_fn)(DDSecTaskRef, CFStringRef, CFErrorRef *);

static NSString *const kDDJITChildArg = @"--dd-jit-child";

bool DDJITIsEnabled(void) {
    // Query kernel codesign flags directly. Never attempt an execute-jump probe
    // on writable memory, as that raises SIGKILL (CODESIGNING) without JIT.
    uint32_t flags = 0;
    if (csops(0, DD_CS_OPS_STATUS, &flags, sizeof(flags)) == 0) {
        return (flags & DD_CS_DEBUGGED) != 0;
    }
    return false;
}

bool DDHasEntitlement(NSString *key) {
    if (!key.length) return false;
    static dd_sectask_create_fn createFn = NULL;
    static dd_sectask_copy_fn copyFn = NULL;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        createFn = (dd_sectask_create_fn)dlsym(RTLD_DEFAULT, "SecTaskCreateFromSelf");
        copyFn = (dd_sectask_copy_fn)dlsym(RTLD_DEFAULT, "SecTaskCopyValueForEntitlement");
    });
    if (!createFn || !copyFn) return false;

    DDSecTaskRef task = createFn(kCFAllocatorDefault);
    if (!task) return false;

    CFErrorRef err = NULL;
    CFTypeRef val = copyFn(task, (__bridge CFStringRef)key, &err);
    bool result = false;
    if (val) {
        if (CFGetTypeID(val) == CFBooleanGetTypeID()) {
            result = CFBooleanGetValue((CFBooleanRef)val);
        } else if (CFGetTypeID(val) == CFStringGetTypeID()) {
            result = CFStringGetLength((CFStringRef)val) > 0;
        } else if (CFGetTypeID(val) == CFArrayGetTypeID()) {
            result = CFArrayGetCount((CFArrayRef)val) > 0;
        }
        CFRelease(val);
    }
    if (err) CFRelease(err);
    CFRelease(task);
    return result;
}

bool DDIsUnsandboxed(void) {
    if (DDHasEntitlement(@"com.apple.private.security.no-sandbox")) {
        return true;
    }
    NSString *home = NSHomeDirectory();
    return [home isEqualToString:@"/var/mobile"] || [home isEqualToString:@"/private/var/mobile"];
}

bool DDIsTrollStoreInstalled(void) {
    NSString *parent = NSBundle.mainBundle.bundlePath.stringByDeletingLastPathComponent;
    NSString *marker = [parent stringByAppendingPathComponent:@"_TrollStore"];
    if ([NSFileManager.defaultManager fileExistsAtPath:marker]) {
        return true;
    }
    size_t size = 0;
    if (sysctlbyname("jb.pmap_cs.custom_trust", NULL, &size, NULL, 0) == 0 && size > 0) {
        return true;
    }
    return false;
}

bool DDIsDopamineRootHide(void) {
    uint32_t count = _dyld_image_count();
    for (uint32_t i = 0; i < count; i++) {
        const char *name = _dyld_get_image_name(i);
        if (!name) continue;
        if (strstr(name, "roothide") != NULL ||
            strstr(name, "systemhook.dylib") != NULL ||
            strstr(name, "jbroot-") != NULL) {
            return true;
        }
    }
    NSFileManager *fm = NSFileManager.defaultManager;
    if ([fm fileExistsAtPath:@"/var/jb/.installed_dopamine"]) return true;
    return false;
}

int DDRunJITChildIfRequested(int argc, char *argv[]) {
    if (argc == 2 && argv[1] && strcmp(argv[1], kDDJITChildArg.UTF8String) == 0) {
        if (!DDJITIsEnabled()) {
            int ret = ptrace(DD_PT_TRACE_ME, 0, NULL, 0);
            return ret == 0 ? 0 : 1;
        }
        return 0;
    }
    return -1;
}

bool DDAttemptSelfJIT(const char *argv0) {
    if (DDJITIsEnabled()) return true;
    if (!argv0 || argv0[0] == '\0') return false;
    if (!DDHasEntitlement(@"com.apple.private.security.no-sandbox")) return false;

    pid_t pid = 0;
    char *childArgv[] = { (char *)argv0, (char *)kDDJITChildArg.UTF8String, NULL };
    int rc = posix_spawnp(&pid, argv0, NULL, NULL, childArgv, environ);
    if (rc != 0) {
        DDLogf(@"[JIT] posix_spawnp failed: %d (%s)", rc, strerror(rc));
        return false;
    }

    int status = 0;
    waitpid(pid, &status, WUNTRACED);
    ptrace(DD_PT_DETACH, pid, NULL, 0);
    kill(pid, SIGTERM);
    waitpid(pid, &status, 0);

    bool enabled = DDJITIsEnabled();
    dispatch_async(dispatch_get_main_queue(), ^{
        [NSNotificationCenter.defaultCenter postNotificationName:DDJITStatusChangedNotification object:@(enabled)];
    });
    return enabled;
}

BOOL DDOpenTrollStoreJIT(void) {
    NSString *bundleId = NSBundle.mainBundle.bundleIdentifier ?: @"vn.starling.droiddirect03";
    NSString *encoded = [bundleId stringByAddingPercentEncodingWithAllowedCharacters:
                         NSCharacterSet.URLQueryAllowedCharacterSet] ?: bundleId;
    NSURL *url = [NSURL URLWithString:[NSString stringWithFormat:@"apple-magnifier://enable-jit?bundle-id=%@", encoded]];
    if (!url) return NO;
    if ([NSThread isMainThread]) {
        [UIApplication.sharedApplication openURL:url options:@{} completionHandler:^(BOOL ok) {
            DDLogf(@"[JIT] Opened %@ -> %@", url.absoluteString, ok ? @"OK" : @"FAILED");
        }];
    } else {
        dispatch_async(dispatch_get_main_queue(), ^{
            [UIApplication.sharedApplication openURL:url options:@{} completionHandler:^(BOOL ok) {
                DDLogf(@"[JIT] Opened %@ -> %@", url.absoluteString, ok ? @"OK" : @"FAILED");
            }];
        });
    }
    return YES;
}

NSInteger DDAvailableMemoryMB(void) {
    if (@available(iOS 13.0, *)) {
        size_t bytes = os_proc_available_memory();
        if (bytes > 0) {
            return (NSInteger)(bytes / (1024ULL * 1024ULL));
        }
    }
    return -1;
}

NSInteger DDPhysicalMemoryMB(void) {
    unsigned long long bytes = NSProcessInfo.processInfo.physicalMemory;
    return (NSInteger)(bytes / (1024ULL * 1024ULL));
}

NSInteger DDMemoryFootprintMB(void) {
    task_vm_info_data_t info;
    mach_msg_type_number_t count = TASK_VM_INFO_COUNT;
    if (task_info(mach_task_self(), TASK_VM_INFO, (task_info_t)&info, &count) == KERN_SUCCESS) {
        return (NSInteger)(info.phys_footprint / (1024ULL * 1024ULL));
    }
    return -1;
}

NSInteger DDRecommendedMaxHeapMBForBackend(NSString *_Nullable backend) {
    NSInteger avail = DDAvailableMemoryMB();
    NSInteger phys = DDPhysicalMemoryMB();
    BOOL useOpenGL = [backend isEqualToString:@"opengl"];
    // OpenGL via MobileGlues + ANGLE Metal retains textures inside the app's
    // off-heap footprint (~1.3-1.4 GB), so reserve extra headroom over Vulkan.
    NSInteger reserve = useOpenGL ? 1250 : 850;
    NSInteger cap4GB = useOpenGL ? 1152 : 1536;
    if (avail > 0) {
        NSInteger target = avail - reserve;
        if (target < 640) target = 640;
        if (target > cap4GB && phys <= 4608) target = cap4GB;
        if (target > 3072) target = 3072;
        return (target / 64) * 64;
    }
    if (phys <= 4608) return useOpenGL ? 1024 : 1280;
    return useOpenGL ? 1536 : 1792;
}

NSInteger DDRecommendedMaxHeapMB(void) {
    NSString *bk = [NSUserDefaults.standardUserDefaults stringForKey:DDPrefBackend] ?: @"vulkan";
    return DDRecommendedMaxHeapMBForBackend(bk);
}

NSString *DDDeviceModelIdentifier(void) {
    size_t size = 0;
    sysctlbyname("hw.machine", NULL, &size, NULL, 0);
    if (size == 0) return UIDevice.currentDevice.model;
    char *buf = (char *)calloc(1, size + 1);
    if (!buf) return UIDevice.currentDevice.model;
    sysctlbyname("hw.machine", buf, &size, NULL, 0);
    NSString *res = [NSString stringWithUTF8String:buf] ?: UIDevice.currentDevice.model;
    free(buf);
    return res;
}

NSString *DDDiagnosticsSummary(void) {
    uint32_t csFlags = 0;
    csops(0, DD_CS_OPS_STATUS, &csFlags, sizeof(csFlags));
    return [NSString stringWithFormat:
            @"Device: %@ | iOS %@\n"
            @"App: DroidDirect %s (%s) | Bundle: %@\n"
            @"JIT (CS_DEBUGGED): %@ (csops=0x%08x)\n"
            @"TrollStore marker: %@ | Dopamine/RootHide: %@\n"
            @"Mode: %@ | get-task-allow: %@ | no-sandbox: %@\n"
            @"increased-memory-limit: %@ | extended-VA: %@\n"
            @"RAM: physical %ld MB | available %ld MB | footprint %ld MB | rec Xmx %ld MB\n"
            @"Data dir: %@\n"
            @"Java home: %@\n"
            @"Frameworks: %@\n"
            @"SDL3: %@",
            DDDeviceModelIdentifier(), UIDevice.currentDevice.systemVersion,
            DD_APP_VERSION, DD_APP_BUILD, NSBundle.mainBundle.bundleIdentifier ?: @"?",
            DDJITIsEnabled() ? @"YES" : @"NO", csFlags,
            DDIsTrollStoreInstalled() ? @"YES" : @"NO",
            DDIsDopamineRootHide() ? @"YES" : @"NO",
            DDIsUnsandboxed() ? @"unsandboxed" : @"sandboxed",
            DDHasEntitlement(@"get-task-allow") ? @"YES" : @"NO",
            DDHasEntitlement(@"com.apple.private.security.no-sandbox") ? @"YES" : @"NO",
            DDHasEntitlement(@"com.apple.developer.kernel.increased-memory-limit") ? @"YES" : @"NO",
            DDHasEntitlement(@"com.apple.developer.kernel.extended-virtual-addressing") ? @"YES" : @"NO",
            (long)DDPhysicalMemoryMB(), (long)DDAvailableMemoryMB(),
            (long)DDMemoryFootprintMB(), (long)DDRecommendedMaxHeapMB(),
            DDBaseDataDir(),
            DDResolvedJavaHome() ?: @"(missing)",
            DDResolvedFrameworksDir() ?: @"(missing)",
            DDSDLVersionString()];
}
