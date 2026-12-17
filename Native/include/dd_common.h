#pragma once

#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#include <stdbool.h>
#include <stdint.h>

#ifndef DD_APP_VERSION
#define DD_APP_VERSION "1.5.0"
#endif

#ifndef DD_APP_BUILD
#define DD_APP_BUILD "150"
#endif

#ifndef DD_DEFAULT_MC
#define DD_DEFAULT_MC "26.3"
#endif

// NSUserDefaults keys
extern NSString *const DDPrefSelectedVersion;
extern NSString *const DDPrefRamMB;
extern NSString *const DDPrefBackend;
extern NSString *const DDPrefRenderDistance;
extern NSString *const DDPrefGuiScale;
extern NSString *const DDPrefJvmArgs;
extern NSString *const DDPrefKeepAwake;
extern NSString *const DDPrefTouchSensitivity;
extern NSString *const DDPrefShowControls;
extern NSString *const DDPrefAccentTheme;
extern NSString *const DDPrefIncludeSnapshots;
extern NSString *const DDPrefVerboseVulkan;

// Notifications
extern NSString *const DDLogUpdatedNotification;
extern NSString *const DDGameDidExitNotification;
extern NSString *const DDJITStatusChangedNotification;
extern NSString *const DDAuthChangedNotification;

// Logging (writes to redirected stdio or directly to latestlog ring buffer)
void DDLogf(NSString *format, ...) NS_FORMAT_FUNCTION(1, 2);

// Zalith 2-inspired Material 3 dark palette
static inline UIColor *DDColorHex(uint32_t rgb, CGFloat alpha) {
    return [UIColor colorWithRed:((rgb >> 16) & 0xFF) / 255.0
                           green:((rgb >> 8) & 0xFF) / 255.0
                            blue:(rgb & 0xFF) / 255.0
                           alpha:alpha];
}

UIColor *DDBgColor(void);
UIColor *DDSurfaceLow(void);
UIColor *DDSurfaceMid(void);
UIColor *DDSurfaceHigh(void);
UIColor *DDAccentColor(void);
UIColor *DDAccentContainer(void);
UIColor *DDOnAccentColor(void);
UIColor *DDTextPrimary(void);
UIColor *DDTextSecondary(void);
UIColor *DDOutlineColor(void);
UIColor *DDWarnColor(void);
UIColor *DDErrorColor(void);
UIColor *DDSuccessColor(void);

// MARK: - JIT & Environment (dd_jit.m)
bool DDJITIsEnabled(void);
bool DDHasEntitlement(NSString *key);
bool DDIsUnsandboxed(void);
bool DDIsTrollStoreInstalled(void);
bool DDIsDopamineRootHide(void);
bool DDAttemptSelfJIT(const char *argv0);
int DDRunJITChildIfRequested(int argc, char *argv[]);
BOOL DDOpenTrollStoreJIT(void);
NSInteger DDAvailableMemoryMB(void);
NSInteger DDPhysicalMemoryMB(void);
NSInteger DDMemoryFootprintMB(void);
NSInteger DDRecommendedMaxHeapMB(void);
NSString *DDDeviceModelIdentifier(void);
NSString *DDDiagnosticsSummary(void);

// MARK: - Paths & Runtime Discovery (dd_paths.m)
NSString *DDRealPath(NSString *path);
NSString *DDBaseDataDir(void);
NSString *DDMinecraftDir(void);
NSString *DDVersionsDir(void);
NSString *DDLibrariesDir(void);
NSString *DDAssetsDir(void);
NSString *DDCachesDir(void);
NSString *DDLogsDir(void);
NSString *DDLatestLogPath(void);
NSString *DDPrevLogPath(void);
NSString *DDAuthFallbackPath(void);
NSString *DDResolvedJavaHome(void);
NSString *DDResolvedLibJLIPath(void);
NSString *DDResolvedFrameworksDir(void);
BOOL DDIsRuntimeOutsideBundle(void);
NSString *DDShimsJarPath(void);
void DDEnsureDirectories(void);
NSString *DDVersionDir(NSString *versionId);
NSString *DDVersionJsonPath(NSString *versionId);
NSString *DDVersionJarPath(NSString *versionId);
BOOL DDIsVersionInstalled(NSString *versionId);
NSArray<NSString *> *DDInstalledVersionIds(void);

// MARK: - Runtime Guards & Logging (dd_hooks.m)
void DDInstallRuntimeGuards(void);
void DDRestoreJVMSignals(void);
NSString *DDResolvConfPath(void);
NSString *DDRedactSensitiveText(NSString *text);
void DDStartStdioRedirect(NSString *logPath);
void DDAppendLogText(NSString *text);
NSString *DDCurrentLogSnapshot(void);
void DDClearLogBuffer(void);

// MARK: - SDL3 Dynamic Bridge (dd_sdl.m)
BOOL DDSDLBootstrap(BOOL initVideoNow);
NSString *DDSDLVersionString(void);
BOOL DDSDLIsWindowReady(void);
BOOL DDSDLIsMouseGrabbed(void);
BOOL DDSDLGetWindowSize(int *outW, int *outH);
void DDSDLResetModifiers(void);
BOOL DDSDLSendKey(int scancode, int action); // action: 0=up, 1=down, 2=repeat
BOOL DDSDLSendText(NSString *text);
BOOL DDSDLSendMouseButton(int button, BOOL down); // 1=left, 2=middle, 3=right
BOOL DDSDLSendCursorAbsolute(CGFloat normX, CGFloat normY);
BOOL DDSDLSendCursorDelta(CGFloat dx, CGFloat dy);
BOOL DDSDLSendWheel(CGFloat dx, CGFloat dy);

// MARK: - Accounts (dd_auth.m)
@interface DDAccount : NSObject
@property (nonatomic, copy) NSString *username;
@property (nonatomic, copy) NSString *uuid;
@property (nonatomic, copy) NSString *accessToken;
@property (nonatomic, copy) NSString *refreshToken;
@property (nonatomic, assign) double expiresAtMs;
@property (nonatomic, assign) BOOL isDemo;
@property (nonatomic, readonly) BOOL isTokenFresh;
+ (instancetype)demoAccount;
@end

@interface DDAuthManager : NSObject
@property (nonatomic, strong, readonly, nullable) DDAccount *currentAccount;
@property (nonatomic, assign, readonly) BOOL isBusy;
@property (nonatomic, copy, readonly, nullable) NSString *statusMessage;
+ (instancetype)shared;
- (NSURL *)microsoftAuthorizeURL;
- (void)signOut;
- (void)presentMicrosoftLoginFrom:(UIViewController *)presenter
                       completion:(void (^)(DDAccount *_Nullable account, NSError *_Nullable error))completion;
- (void)completeWithRedirectURLString:(NSString *)urlString
                           completion:(void (^)(DDAccount *_Nullable account, NSError *_Nullable error))completion;
- (void)refreshIfNeededWithCompletion:(void (^)(DDAccount *_Nullable account, NSError *_Nullable error))completion;
@end

// MARK: - Downloader (dd_downloader.m)
BOOL DDShouldIncludeMojangLibrary(NSDictionary *lib);
@interface DDVersionEntry : NSObject
@property (nonatomic, copy) NSString *versionId;
@property (nonatomic, copy) NSString *type;
@property (nonatomic, copy) NSString *url;
@property (nonatomic, copy) NSString *sha1;
@property (nonatomic, copy) NSString *releaseTime;
@end

@interface DDDownloader : NSObject
@property (nonatomic, assign, readonly) BOOL isInstalling;
+ (instancetype)shared;
- (void)fetchManifestWithCompletion:(void (^)(NSArray<DDVersionEntry *> *_Nullable versions,
                                              NSString *_Nullable latestRelease,
                                              NSError *_Nullable error))completion;
- (void)installVersion:(DDVersionEntry *)entry
              progress:(void (^)(float fraction, NSString *status))progress
            completion:(void (^)(NSError *_Nullable error))completion;
- (void)cancelCurrentInstall;
@end

// MARK: - JVM Launcher (dd_jvm.m)
@interface DDPreflightCheck : NSObject
@property (nonatomic, copy) NSString *label;
@property (nonatomic, copy) NSString *detail;
@property (nonatomic, assign) BOOL passed;
@property (nonatomic, assign) BOOL critical;
@end

@interface DDPreflightReport : NSObject
@property (nonatomic, strong) NSArray<DDPreflightCheck *> *checks;
@property (nonatomic, assign) BOOL canLaunch;
@property (nonatomic, copy) NSString *summary;
@end

DDPreflightReport *DDRunPreflight(NSString *versionId, NSString *backend);
bool DDJVMTryContinueReentry(int argc, char *argv[]);
BOOL DDJVMIsRunning(void);
BOOL DDJVMHasLaunchedOnce(void);
BOOL DDLaunchMinecraft(NSString *versionId,
                       DDAccount *account,
                       NSString *backend,
                       NSError *_Nullable *_Nullable outError);
void DDRunJavaVersionProbe(void (^completion)(BOOL ok, NSString *summary));

// MARK: - Game Host & Launcher UI
@interface DDGameViewController : UIViewController
- (instancetype)initWithVersion:(NSString *)versionId
                        backend:(NSString *)backend
                        account:(DDAccount *)account;
@end

@interface DDAppDelegate : UIResponder <UIApplicationDelegate>
@property (nonatomic, strong) UIWindow *window;
@end
