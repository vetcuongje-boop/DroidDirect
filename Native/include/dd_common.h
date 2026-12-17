#pragma once

#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#include <stdbool.h>
#include <stdint.h>

#ifndef DD_APP_VERSION
#define DD_APP_VERSION "2.0.1"
#endif

#ifndef DD_APP_BUILD
#define DD_APP_BUILD "201"
#endif

#ifndef DD_DEFAULT_MC
#define DD_DEFAULT_MC "26.3"
#endif

// NSUserDefaults keys
extern NSString *const DDPrefSelectedVersion;
extern NSString *const DDPrefActiveProfileId;
extern NSString *const DDPrefRamMB;
extern NSString *const DDPrefBackend;
extern NSString *const DDPrefPerfPreset;
extern NSString *const DDPrefRenderDistance;
extern NSString *const DDPrefGuiScale;
extern NSString *const DDPrefJvmArgs;
extern NSString *const DDPrefKeepAwake;
extern NSString *const DDPrefTouchSensitivity;
extern NSString *const DDPrefShowControls;
extern NSString *const DDPrefControlOpacity;
extern NSString *const DDPrefControlScale;
extern NSString *const DDPrefControlPreset;
extern NSString *const DDPrefHapticsEnabled;
extern NSString *const DDPrefAccentTheme;
extern NSString *const DDPrefIncludeSnapshots;
extern NSString *const DDPrefVerboseVulkan;
extern NSString *const DDPrefMvkFastMath;
extern NSString *const DDPrefMgComputeShader;
extern NSString *const DDPrefMgCacheMB;
extern NSString *const DDPrefMgFsr1;
extern NSString *const DDPrefHudLayoutOffsets;

// Notifications
extern NSString *const DDLogUpdatedNotification;
extern NSString *const DDGameDidExitNotification;
extern NSString *const DDJITStatusChangedNotification;
extern NSString *const DDAuthChangedNotification;
extern NSString *const DDProfilesChangedNotification;
extern NSString *const DDThemeChangedNotification;
extern NSString *const DDImportFileRequestedNotification;

// Logging (writes to redirected stdio or directly to latestlog ring buffer)
void DDLogf(NSString *format, ...) NS_FORMAT_FUNCTION(1, 2);

// Zalith 2-inspired Material 3 dark palettes (7 themes)
static inline UIColor *DDColorHex(uint32_t rgb, CGFloat alpha) {
    return [UIColor colorWithRed:((rgb >> 16) & 0xFF) / 255.0
                           green:((rgb >> 8) & 0xFF) / 255.0
                            blue:(rgb & 0xFF) / 255.0
                           alpha:alpha];
}

typedef struct {
    const char *themeId;
    const char *displayName;
    uint32_t bg;
    uint32_t surfaceLow;
    uint32_t surfaceMid;
    uint32_t surfaceHigh;
    uint32_t accent;
    uint32_t accentContainer;
    uint32_t onAccent;
    uint32_t outline;
} DDThemePalette;

NSInteger DDThemeCount(void);
DDThemePalette DDThemeAtIndex(NSInteger index);
NSInteger DDCurrentThemeIndex(void);
void DDSetThemeById(NSString *themeId);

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

// Performance presets ("ultra_fps", "balanced", "quality", "shader")
void DDApplyPerfPreset(NSString *presetId, BOOL overwriteOptionsTxt);
NSString *DDPerfPresetDisplayName(NSString *presetId);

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
NSInteger DDRecommendedMaxHeapMBForBackend(NSString *_Nullable backend);
NSString *DDDeviceModelIdentifier(void);
NSString *DDDiagnosticsSummary(void);

// MARK: - Paths & Runtime Discovery (dd_paths.m)
NSString *DDRealPath(NSString *path);
NSString *DDBaseDataDir(void);
NSString *DDMinecraftDir(void);
NSString *DDInstancesDir(void);
NSString *DDActiveGameDir(void);
NSString *DDVersionsDir(void);
NSString *DDLibrariesDir(void);
NSString *DDAssetsDir(void);
NSString *DDCachesDir(void);
NSString *DDMobileGluesDir(void);
NSString *DDLogsDir(void);
NSString *DDLatestLogPath(void);
NSString *DDPrevLogPath(void);
NSString *DDAuthFallbackPath(void);
NSString *DDResolvedJavaHome(void);
NSString *DDResolvedLibJLIPath(void);
NSString *DDResolvedFrameworksDir(void);
BOOL DDIsRuntimeOutsideBundle(void);
BOOL DDHasMobileGluesSupport(void);
NSString *DDShimsJarPath(void);
void DDEnsureDirectories(void);
void DDEnsureGameDirLayout(NSString *gameDir);
NSString *DDVersionDir(NSString *versionId);
NSString *DDVersionJsonPath(NSString *versionId);
NSString *DDVersionJarPath(NSString *versionId);
BOOL DDIsVersionInstalled(NSString *versionId);
NSArray<NSString *> *DDInstalledVersionIds(void);
NSString *DDExtractBaseMinecraftVersion(NSString *versionId);
NSString *_Nullable DDMavenRelativePath(NSString *coordinate);
unsigned long long DDDirectorySizeBytes(NSString *dirPath);

// MARK: - Profiles / Instances (dd_profiles.m)
@interface DDProfile : NSObject
@property (nonatomic, copy) NSString *profileId;
@property (nonatomic, copy) NSString *name;
@property (nonatomic, copy) NSString *versionId;
@property (nonatomic, copy) NSString *backend;     // "vulkan", "opengl", "auto"
@property (nonatomic, copy) NSString *perfPreset;  // "ultra_fps", "balanced", "quality", "shader"
@property (nonatomic, copy) NSString *iconSymbol;
@property (nonatomic, assign) NSInteger ramMB;     // 0 = use global slider
@property (nonatomic, assign) double lastPlayedMs;
@property (nonatomic, assign) BOOL isDefault;
@property (nonatomic, readonly, copy) NSString *gameDir;
@property (nonatomic, readonly, copy) NSString *loaderLabel;
- (NSDictionary *)toDictionary;
+ (instancetype)fromDictionary:(NSDictionary *)dict;
@end

@interface DDProfileManager : NSObject
@property (nonatomic, readonly) NSArray<DDProfile *> *profiles;
@property (nonatomic, readonly) DDProfile *activeProfile;
+ (instancetype)shared;
- (void)reload;
- (void)save;
- (void)selectProfileWithId:(NSString *)profileId;
- (DDProfile *)createProfileNamed:(NSString *)name
                        versionId:(NSString *)versionId
                          backend:(NSString *)backend
                       perfPreset:(NSString *)perfPreset;
- (DDProfile *_Nullable)duplicateProfile:(DDProfile *)profile;
- (BOOL)deleteProfileWithId:(NSString *)profileId;
- (void)touchLastPlayed:(DDProfile *)profile;
@end

// MARK: - Runtime Guards, Crash Analysis & Logging (dd_hooks.m)
@interface DDCrashAnalysis : NSObject
@property (nonatomic, copy) NSString *code;
@property (nonatomic, copy) NSString *title;
@property (nonatomic, copy) NSString *suggestion;
@property (nonatomic, copy) NSString *excerpt;
@property (nonatomic, copy, nullable) NSString *fixActionKey; // "lower_ram", "switch_vulkan", "switch_opengl", "enable_jit", "reinstall_version", "clear_mg_cache"
@property (nonatomic, copy, nullable) NSString *fixActionLabel;
@end

void DDInstallRuntimeGuards(void);
void DDRestoreJVMSignals(void);
void DDTrimMemoryCaches(BOOL aggressive);
NSString *DDResolvConfPath(void);
NSString *DDRedactSensitiveText(NSString *text);
void DDStartStdioRedirect(NSString *logPath);
void DDAppendLogText(NSString *text);
NSString *DDCurrentLogSnapshot(void);
void DDClearLogBuffer(void);
DDCrashAnalysis *_Nullable DDAnalyzeLogText(NSString *_Nullable logText);
DDCrashAnalysis *_Nullable DDAnalyzePreviousSessionCrash(void);
BOOL DDVerifyFileSHA1(NSString *path, NSString *_Nullable expectedSha1, long long expectedSize);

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

@interface DDDownloadSpec : NSObject
@property (nonatomic, copy) NSString *url;
@property (nonatomic, copy) NSString *dest;
@property (nonatomic, copy, nullable) NSString *sha1;
@property (nonatomic, assign) long long size;
@property (nonatomic, copy) NSString *label;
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
- (void)downloadBatch:(NSArray<DDDownloadSpec *> *)specs
          concurrency:(NSInteger)concurrency
             progress:(void (^)(float fraction, NSString *status))progress
           completion:(void (^)(NSError *_Nullable error))completion;
- (void)cancelCurrentInstall;
@end

// MARK: - Fabric Loader & Modrinth Browser (dd_modrinth.m)
@interface DDFabricLoaderEntry : NSObject
@property (nonatomic, copy) NSString *version;
@property (nonatomic, assign) BOOL stable;
@end

@interface DDModrinthProject : NSObject
@property (nonatomic, copy) NSString *projectId;
@property (nonatomic, copy) NSString *slug;
@property (nonatomic, copy) NSString *title;
@property (nonatomic, copy) NSString *summary;
@property (nonatomic, copy) NSString *projectType; // "mod", "shader", "resourcepack"
@property (nonatomic, copy, nullable) NSString *iconURL;
@property (nonatomic, assign) long long downloads;
@end

@interface DDModrinthFile : NSObject
@property (nonatomic, copy) NSString *filename;
@property (nonatomic, copy) NSString *url;
@property (nonatomic, copy, nullable) NSString *sha1;
@property (nonatomic, assign) long long size;
@property (nonatomic, copy) NSString *versionNumber;
@property (nonatomic, strong) NSArray<NSString *> *requiredDependencyIds;
@end

@interface DDContentManager : NSObject
+ (instancetype)shared;
- (void)fetchFabricLoadersForMinecraft:(NSString *)mcVersion
                            completion:(void (^)(NSArray<DDFabricLoaderEntry *> *_Nullable loaders, NSError *_Nullable error))completion;
- (void)installFabricForMinecraft:(NSString *)mcVersion
                    loaderVersion:(NSString *)loaderVersion
                         progress:(void (^)(float fraction, NSString *status))progress
                       completion:(void (^)(NSString *_Nullable installedVersionId, NSError *_Nullable error))completion;
- (void)searchModrinth:(NSString *)query
           projectType:(NSString *)projectType
      minecraftVersion:(NSString *)mcVersion
                loader:(NSString *_Nullable)loader
            completion:(void (^)(NSArray<DDModrinthProject *> *_Nullable results, NSError *_Nullable error))completion;
- (void)fetchBestVersionForProject:(NSString *)projectIdOrSlug
                  minecraftVersion:(NSString *)mcVersion
                            loader:(NSString *_Nullable)loader
                        completion:(void (^)(DDModrinthFile *_Nullable file, NSError *_Nullable error))completion;
- (void)installModrinthProject:(DDModrinthProject *)project
              minecraftVersion:(NSString *)mcVersion
                   intoGameDir:(NSString *)gameDir
                      progress:(void (^)(NSString *status))progress
                    completion:(void (^)(NSString *_Nullable installedFile, NSError *_Nullable error))completion;
- (void)loadIconForURL:(NSString *)urlString completion:(void (^)(UIImage *_Nullable image))completion;
- (void)clearIconCache;
- (NSArray<NSDictionary<NSString *, NSString *> *> *)recommendedPerformancePacks;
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
void DDSyncOptionsTxtForGameDir(NSString *gameDir, NSString *backend, BOOL forcePresetValues);
void DDWriteMobileGluesConfig(BOOL forceClearCache);
bool DDJVMTryContinueReentry(int argc, char *argv[]);
BOOL DDJVMIsRunning(void);
BOOL DDJVMHasLaunchedOnce(void);
BOOL DDLaunchMinecraft(NSString *versionId,
                       NSString *_Nullable gameDir,
                       NSInteger overrideRamMB,
                       DDAccount *account,
                       NSString *backend,
                       NSError *_Nullable *_Nullable outError);
void DDRunJavaVersionProbe(void (^completion)(BOOL ok, NSString *summary));

// MARK: - Game Host & Launcher UI
@interface DDGameViewController : UIViewController
- (instancetype)initWithVersion:(NSString *)versionId
                        gameDir:(NSString *)gameDir
                  overrideRamMB:(NSInteger)overrideRamMB
                        backend:(NSString *)backend
                        account:(DDAccount *)account;
@end

@interface DDAppDelegate : UIResponder <UIApplicationDelegate>
@property (nonatomic, strong) UIWindow *window;
- (void)reloadRootInterface;
@end
