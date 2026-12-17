#import <UIKit/UIKit.h>
#import "dd_common.h"

#include <libgen.h>
#include <stdlib.h>
#include <string.h>

// Keep `_main` explicitly exported so Darwin OpenJDK JLI's `dlsym(RTLD_DEFAULT, "main")`
// succeeds even when release binaries are stripped with `strip -x` / non-global.
__attribute__((visibility("default")))
int main(int argc, char *argv[]) {
    @autoreleasepool {
        // 1. Darwin OpenJDK JLI spawns `apple_main` and re-invokes `main` via
        //    dlsym(RTLD_DEFAULT, "main"). Hand control straight back to JLI
        //    before touching UIKit or UIApplicationMain.
        if (DDJVMTryContinueReentry(argc, argv)) {
            return 0;
        }

        // 2. Self-JIT helper child path (only reached when unsandboxed parent
        //    spawns itself with `--dd-jit-child` to request PT_TRACE_ME).
        int childResult = DDRunJITChildIfRequested(argc, argv);
        if (childResult >= 0) {
            return childResult;
        }

        if (argc > 0 && argv[0]) {
            char *copy = strdup(argv[0]);
            if (copy) {
                setenv("BUNDLE_PATH", dirname(copy), 1);
                free(copy);
            }
        }

        DDEnsureDirectories();
        DDInstallRuntimeGuards();
        DDStartStdioRedirect(DDLatestLogPath());

        DDLogf(@"DroidDirect Native %s (build %s) starting on %@ (iOS %@)",
               DD_APP_VERSION, DD_APP_BUILD,
               DDDeviceModelIdentifier(),
               UIDevice.currentDevice.systemVersion);

        if (!DDJITIsEnabled() && DDHasEntitlement(@"com.apple.private.security.no-sandbox") && argc > 0 && argv[0]) {
            DDLogf(@"[JIT] no-sandbox detected; attempting PT_TRACE_ME self-JIT...");
            BOOL ok = DDAttemptSelfJIT(argv[0]);
            DDLogf(@"[JIT] Self-JIT result: %@", ok ? @"ENABLED" : @"NOT ENABLED");
        } else {
            DDLogf(@"[JIT] Initial status: %@ (unsandboxed=%@)",
                   DDJITIsEnabled() ? @"ENABLED" : @"OFF",
                   DDIsUnsandboxed() ? @"YES" : @"NO");
        }

        return UIApplicationMain(argc, argv, nil, NSStringFromClass([DDAppDelegate class]));
    }
}
