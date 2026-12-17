#import "dd_common.h"

#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import <QuartzCore/QuartzCore.h>
#include <math.h>

// MARK: - Preference & Notification Constants

NSString *const DDPrefSelectedVersion  = @"dd.selectedVersion";
NSString *const DDPrefActiveProfileId  = @"dd.activeProfileId";
NSString *const DDPrefRamMB            = @"dd.ramMB";
NSString *const DDPrefBackend          = @"dd.backend";
NSString *const DDPrefPerfPreset       = @"dd.perfPreset";
NSString *const DDPrefRenderDistance   = @"dd.renderDistance";
NSString *const DDPrefGuiScale         = @"dd.guiScale";
NSString *const DDPrefJvmArgs          = @"dd.jvmArgs";
NSString *const DDPrefKeepAwake        = @"dd.keepAwake";
NSString *const DDPrefTouchSensitivity = @"dd.touchSensitivity";
NSString *const DDPrefShowControls     = @"dd.showControls";
NSString *const DDPrefControlOpacity   = @"dd.controlOpacity";
NSString *const DDPrefControlScale     = @"dd.controlScale";
NSString *const DDPrefControlPreset    = @"dd.controlPreset";
NSString *const DDPrefHapticsEnabled   = @"dd.hapticsEnabled";
NSString *const DDPrefAccentTheme      = @"dd.accentTheme";
NSString *const DDPrefIncludeSnapshots = @"dd.includeSnapshots";
NSString *const DDPrefVerboseVulkan    = @"dd.verboseVulkan";
NSString *const DDPrefMvkFastMath      = @"dd.mvkFastMath";
NSString *const DDPrefMgComputeShader  = @"dd.mgComputeShader";
NSString *const DDPrefMgCacheMB        = @"dd.mgCacheMB";
NSString *const DDPrefMgFsr1           = @"dd.mgFsr1";
NSString *const DDPrefHudLayoutOffsets = @"dd.hudLayoutOffsets";

NSString *const DDLogUpdatedNotification          = @"DDLogUpdatedNotification";
NSString *const DDGameDidExitNotification         = @"DDGameDidExitNotification";
NSString *const DDJITStatusChangedNotification    = @"DDJITStatusChangedNotification";
NSString *const DDAuthChangedNotification         = @"DDAuthChangedNotification";
NSString *const DDProfilesChangedNotification     = @"DDProfilesChangedNotification";
NSString *const DDThemeChangedNotification        = @"DDThemeChangedNotification";
NSString *const DDImportFileRequestedNotification = @"DDImportFileRequestedNotification";

// MARK: - Zalith 2-Inspired Material 3 Dark Palettes (7 Themes)

static const DDThemePalette kDDThemes[] = {
    { "emerald",  "Ngọc lục bảo", 0x101410, 0x181D18, 0x1E241E, 0x272F27, 0x8ED88E, 0x005219, 0x00390F, 0x3D463D },
    { "cyan",     "Xanh băng",    0x101416, 0x181C1F, 0x1E2327, 0x272D32, 0x73D2FB, 0x004D65, 0x002635, 0x3B464C },
    { "flame",    "San hô lửa",   0x171211, 0x211A18, 0x28201E, 0x322926, 0xFFB4A4, 0x733427, 0x561F14, 0x524340 },
    { "sakura",   "Hoa anh đào",  0x171215, 0x211A1E, 0x282024, 0x32292E, 0xFFB0D0, 0x6F334D, 0x541D36, 0x514349 },
    { "glacier",  "Chàm thiên hà",0x111318, 0x191C22, 0x1F222A, 0x292D36, 0xADC6FF, 0x2B4678, 0x102F60, 0x424752 },
    { "amber",    "Hổ phách",     0x16130E, 0x201C16, 0x27221B, 0x312C24, 0xF2C063, 0x5D4200, 0x402D00, 0x4E4639 },
    { "graphite", "Than chì",     0x121314, 0x1A1C1E, 0x212326, 0x2B2E32, 0xC6C8CC, 0x424549, 0x1E2022, 0x46484C },
};

NSInteger DDThemeCount(void) {
    return (NSInteger)(sizeof(kDDThemes) / sizeof(kDDThemes[0]));
}

DDThemePalette DDThemeAtIndex(NSInteger index) {
    NSInteger cnt = DDThemeCount();
    if (index < 0 || index >= cnt) index = 0;
    return kDDThemes[index];
}

NSInteger DDCurrentThemeIndex(void) {
    NSString *saved = [NSUserDefaults.standardUserDefaults stringForKey:DDPrefAccentTheme] ?: @"emerald";
    NSInteger cnt = DDThemeCount();
    for (NSInteger i = 0; i < cnt; i++) {
        if ([saved isEqualToString:@(kDDThemes[i].themeId)]) return i;
    }
    return 0;
}

void DDSetThemeById(NSString *themeId) {
    [NSUserDefaults.standardUserDefaults setObject:(themeId ?: @"emerald") forKey:DDPrefAccentTheme];
    [NSNotificationCenter.defaultCenter postNotificationName:DDThemeChangedNotification object:nil];
}

static DDThemePalette DDCurPalette(void) { return kDDThemes[DDCurrentThemeIndex()]; }
UIColor *DDBgColor(void)         { return DDColorHex(DDCurPalette().bg, 1.0); }
UIColor *DDSurfaceLow(void)      { return DDColorHex(DDCurPalette().surfaceLow, 1.0); }
UIColor *DDSurfaceMid(void)      { return DDColorHex(DDCurPalette().surfaceMid, 1.0); }
UIColor *DDSurfaceHigh(void)     { return DDColorHex(DDCurPalette().surfaceHigh, 1.0); }
UIColor *DDAccentColor(void)     { return DDColorHex(DDCurPalette().accent, 1.0); }
UIColor *DDAccentContainer(void) { return DDColorHex(DDCurPalette().accentContainer, 1.0); }
UIColor *DDOnAccentColor(void)   { return DDColorHex(DDCurPalette().onAccent, 1.0); }
UIColor *DDTextPrimary(void)     { return DDColorHex(0xE6E8E5, 1.0); }
UIColor *DDTextSecondary(void)   { return DDColorHex(0xA6ADA6, 1.0); }
UIColor *DDOutlineColor(void)    { return DDColorHex(DDCurPalette().outline, 0.85); }
UIColor *DDWarnColor(void)       { return DDColorHex(0xF5C26B, 1.0); }
UIColor *DDErrorColor(void)      { return DDColorHex(0xF28B82, 1.0); }
UIColor *DDSuccessColor(void)    { return DDColorHex(0x8ED88E, 1.0); }

static void DDApplyDefaultPrefs(void) {
    NSUserDefaults *ud = NSUserDefaults.standardUserDefaults;
    [ud registerDefaults:@{
        DDPrefSelectedVersion: @DD_DEFAULT_MC,
        DDPrefActiveProfileId: @"default",
        DDPrefRamMB: @(DDRecommendedMaxHeapMBForBackend(@"vulkan")),
        DDPrefBackend: @"vulkan",
        DDPrefPerfPreset: @"balanced",
        DDPrefRenderDistance: @(6),
        DDPrefGuiScale: @(0),
        DDPrefJvmArgs: @"",
        DDPrefKeepAwake: @YES,
        DDPrefTouchSensitivity: @(1.0),
        DDPrefShowControls: @YES,
        DDPrefControlOpacity: @(0.85),
        DDPrefControlScale: @(1.0),
        DDPrefControlPreset: @"standard",
        DDPrefHapticsEnabled: @YES,
        DDPrefAccentTheme: @"emerald",
        DDPrefIncludeSnapshots: @NO,
        DDPrefVerboseVulkan: @NO,
        DDPrefMvkFastMath: @NO,
        DDPrefMgComputeShader: @NO,
        DDPrefMgCacheMB: @(64),
        DDPrefMgFsr1: @(0),
    }];
    UIApplication.sharedApplication.idleTimerDisabled = [ud boolForKey:DDPrefKeepAwake];
}

static NSString *DDFormatBytes(unsigned long long bytes) {
    if (bytes >= (1024ULL * 1024ULL * 1024ULL)) return [NSString stringWithFormat:@"%.2f GB", bytes / (1024.0 * 1024.0 * 1024.0)];
    if (bytes >= (1024ULL * 1024ULL)) return [NSString stringWithFormat:@"%.1f MB", bytes / (1024.0 * 1024.0)];
    if (bytes >= 1024ULL) return [NSString stringWithFormat:@"%.0f KB", bytes / 1024.0];
    return [NSString stringWithFormat:@"%llu B", bytes];
}

static NSString *DDFormatDownloads(long long n) {
    if (n >= 1000000) return [NSString stringWithFormat:@"%.1fM", n / 1000000.0];
    if (n >= 1000) return [NSString stringWithFormat:@"%.1fK", n / 1000.0];
    return [NSString stringWithFormat:@"%lld", n];
}

static UIView *DDMakeCard(CGFloat radius) {
    UIView *v = [[UIView alloc] initWithFrame:CGRectZero];
    v.translatesAutoresizingMaskIntoConstraints = NO;
    v.backgroundColor = DDSurfaceLow();
    v.layer.cornerRadius = radius;
    v.layer.borderWidth = 1.0;
    v.layer.borderColor = DDOutlineColor().CGColor;
    return v;
}

static UIButton *DDMakePillButton(NSString *title, UIColor *bg, UIColor *fg, id target, SEL action) {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
    b.translatesAutoresizingMaskIntoConstraints = NO;
    [b setTitle:title forState:UIControlStateNormal];
    [b setTitleColor:fg forState:UIControlStateNormal];
    b.backgroundColor = bg;
    b.layer.cornerRadius = 12;
    b.titleLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightSemibold];
    b.contentEdgeInsets = UIEdgeInsetsMake(8, 12, 8, 12);
    if (target && action) [b addTarget:target action:action forControlEvents:UIControlEventTouchUpInside];
    return b;
}

static UILabel *DDMakeLabel(NSString *text, CGFloat size, UIFontWeight weight, UIColor *color) {
    UILabel *l = [[UILabel alloc] initWithFrame:CGRectZero];
    l.translatesAutoresizingMaskIntoConstraints = NO;
    l.text = text;
    l.font = [UIFont systemFontOfSize:size weight:weight];
    l.textColor = color;
    l.numberOfLines = 0;
    return l;
}

static UIImage *_Nullable DDLoadAppIconImage(void) {
    NSString *path = [NSBundle.mainBundle pathForResource:@"AppIcon60x60@3x" ofType:@"png"]
                     ?: [NSBundle.mainBundle pathForResource:@"AppIcon" ofType:@"png"];
    return path ? [UIImage imageWithContentsOfFile:path] : [UIImage systemImageNamed:@"cube.fill"];
}

// MARK: - Root Launcher Controller

@interface DDRootViewController : UIViewController <UITableViewDataSource, UITableViewDelegate, UIDocumentPickerDelegate, UITextFieldDelegate, UISearchBarDelegate>
@property (nonatomic, assign) NSInteger selectedTab;
@property (nonatomic, strong) UIView *navContainer;
@property (nonatomic, strong) UIStackView *navStack;
@property (nonatomic, strong) NSMutableArray<UIButton *> *navButtons;
@property (nonatomic, strong) UIView *contentHost;
@property (nonatomic, strong) NSMutableArray<UIView *> *tabViews;
@property (nonatomic, strong) NSArray<NSLayoutConstraint *> *activeLayoutConstraints;
@property (nonatomic, assign) BOOL usingRailLayout;

// Home tab
@property (nonatomic, strong) UIButton *profileSwitchBtn;
@property (nonatomic, strong) UIView *crashCard;
@property (nonatomic, strong) UILabel *crashTitleLabel;
@property (nonatomic, strong) UILabel *crashBodyLabel;
@property (nonatomic, strong) UIButton *crashFixBtn;
@property (nonatomic, strong) DDCrashAnalysis *latestCrash;
@property (nonatomic, assign) BOOL crashDismissed;
@property (nonatomic, strong) UILabel *heroVersionLabel;
@property (nonatomic, strong) UILabel *heroSubLabel;
@property (nonatomic, strong) UILabel *heroBadgeLabel;
@property (nonatomic, strong) UILabel *heroLoaderBadge;
@property (nonatomic, strong) UILabel *accountTitleLabel;
@property (nonatomic, strong) UILabel *accountSubLabel;
@property (nonatomic, strong) UIButton *accountActionBtn;
@property (nonatomic, strong) UILabel *jitValueLabel;
@property (nonatomic, strong) UIButton *jitFixBtn;
@property (nonatomic, strong) UILabel *ramValueLabel;
@property (nonatomic, strong) UILabel *rtValueLabel;
@property (nonatomic, strong) UIStackView *preflightStack;
@property (nonatomic, strong) UIButton *primaryPlayBtn;
@property (nonatomic, strong) UIButton *secondaryActionBtn;
@property (nonatomic, strong) UIProgressView *dlProgress;
@property (nonatomic, strong) UILabel *dlStatusLabel;
@property (nonatomic, strong) UIButton *dlCancelBtn;

// Tab 1: Versions / Fabric / Modrinth
@property (nonatomic, strong) UISegmentedControl *browseModeSeg;
@property (nonatomic, strong) UIView *versionsControlsBar;
@property (nonatomic, strong) UIView *fabricControlsBar;
@property (nonatomic, strong) UIView *modrinthControlsBar;
@property (nonatomic, strong) UISwitch *snapshotSwitch;
@property (nonatomic, strong) UILabel *versionsInfoLabel;
@property (nonatomic, strong) UILabel *fabricInfoLabel;
@property (nonatomic, strong) UISearchBar *modrinthSearchBar;
@property (nonatomic, strong) UISegmentedControl *modrinthTypeSeg;
@property (nonatomic, strong) UILabel *modrinthStatusLabel;
@property (nonatomic, strong) UITableView *browseTable;
@property (nonatomic, strong) NSArray<NSString *> *installedVersions;
@property (nonatomic, strong) NSArray<DDVersionEntry *> *allVersions;
@property (nonatomic, strong) NSArray<DDVersionEntry *> *filteredVersions;
@property (nonatomic, strong) NSArray<DDFabricLoaderEntry *> *fabricLoaders;
@property (nonatomic, strong) NSArray<DDModrinthProject *> *modrinthResults;
@property (nonatomic, assign) BOOL showingRecommendedMods;
@property (nonatomic, assign) BOOL fabricLoadedOnce;

// Tab 2: Library (Mods / Resources / Shaders / Worlds)
@property (nonatomic, strong) UILabel *libraryProfileLabel;
@property (nonatomic, strong) UISegmentedControl *librarySeg;
@property (nonatomic, strong) UITableView *libraryTable;
@property (nonatomic, strong) NSArray<NSString *> *libraryFiles;

// Tab 3: Logs
@property (nonatomic, strong) UISegmentedControl *logSourceSeg;
@property (nonatomic, strong) UILabel *logCrashHint;
@property (nonatomic, strong) UITextView *logTextView;

// Tab 4: Settings
@property (nonatomic, strong) UISegmentedControl *presetSeg;
@property (nonatomic, strong) UILabel *ramSliderLabel;
@property (nonatomic, strong) UISlider *ramSlider;
@property (nonatomic, strong) UISegmentedControl *backendSeg;
@property (nonatomic, strong) UILabel *backendHintLabel;
@property (nonatomic, strong) UILabel *rdLabel;
@property (nonatomic, strong) UIStepper *rdStepper;
@property (nonatomic, strong) UILabel *guiLabel;
@property (nonatomic, strong) UIStepper *guiStepper;
@property (nonatomic, strong) UISwitch *mvkFastMathSwitch;
@property (nonatomic, strong) UISwitch *mgComputeSwitch;
@property (nonatomic, strong) UISegmentedControl *mgCacheSeg;
@property (nonatomic, strong) UILabel *sensLabel;
@property (nonatomic, strong) UISlider *sensSlider;
@property (nonatomic, strong) UILabel *opacityLabel;
@property (nonatomic, strong) UISlider *opacitySlider;
@property (nonatomic, strong) UISegmentedControl *hudPresetSeg;
@property (nonatomic, strong) UISwitch *hapticsSwitch;
@property (nonatomic, strong) UISwitch *awakeSwitch;
@property (nonatomic, strong) UISwitch *controlsSwitch;
@property (nonatomic, strong) UISwitch *verboseVkSwitch;
@property (nonatomic, strong) UITextField *jvmArgsField;
@property (nonatomic, strong) UILabel *horizonStatusLabel;
@end

@implementation DDRootViewController

- (UIStatusBarStyle)preferredStatusBarStyle {
    return UIStatusBarStyleLightContent;
}

- (void)dealloc {
    [NSNotificationCenter.defaultCenter removeObserver:self];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = DDBgColor();
    self.navButtons = [NSMutableArray array];
    self.tabViews = [NSMutableArray array];
    self.installedVersions = @[];
    self.allVersions = @[];
    self.filteredVersions = @[];
    self.fabricLoaders = @[];
    self.modrinthResults = @[];
    self.libraryFiles = @[];
    self.showingRecommendedMods = YES;

    self.latestCrash = DDAnalyzePreviousSessionCrash();

    [self buildChrome];
    [self buildHomeTab];
    [self buildBrowseTab];
    [self buildLibraryTab];
    [self buildLogsTab];
    [self buildSettingsTab];
    [self selectTab:0];
    [self updateResponsiveLayout];

    NSNotificationCenter *nc = NSNotificationCenter.defaultCenter;
    [nc addObserver:self selector:@selector(refreshAll) name:DDJITStatusChangedNotification object:nil];
    [nc addObserver:self selector:@selector(refreshAll) name:DDAuthChangedNotification object:nil];
    [nc addObserver:self selector:@selector(refreshAll) name:DDProfilesChangedNotification object:nil];
    [nc addObserver:self selector:@selector(refreshLogView) name:DDLogUpdatedNotification object:nil];
    [nc addObserver:self selector:@selector(onImportURLRequested:) name:DDImportFileRequestedNotification object:nil];

    [self refreshAll];
    [self reloadManifest];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    [self updateResponsiveLayout];
}

- (DDProfile *)activeProfile {
    return DDProfileManager.shared.activeProfile;
}

- (NSString *)selectedVersionId {
    return self.activeProfile.versionId ?: [NSUserDefaults.standardUserDefaults stringForKey:DDPrefSelectedVersion] ?: @DD_DEFAULT_MC;
}

- (NSString *)selectedBackend {
    return [NSUserDefaults.standardUserDefaults stringForKey:DDPrefBackend] ?: self.activeProfile.backend ?: @"vulkan";
}

// MARK: - Responsive Navigation Rail / Bottom Bar

- (void)buildChrome {
    self.navContainer = [[UIView alloc] initWithFrame:CGRectZero];
    self.navContainer.translatesAutoresizingMaskIntoConstraints = NO;
    self.navContainer.backgroundColor = DDSurfaceLow();
    [self.view addSubview:self.navContainer];

    self.navStack = [[UIStackView alloc] initWithFrame:CGRectZero];
    self.navStack.translatesAutoresizingMaskIntoConstraints = NO;
    self.navStack.distribution = UIStackViewDistributionFillEqually;
    self.navStack.alignment = UIStackViewAlignmentFill;
    self.navStack.spacing = 4;
    [self.navContainer addSubview:self.navStack];

    [NSLayoutConstraint activateConstraints:@[
        [self.navStack.leadingAnchor constraintEqualToAnchor:self.navContainer.leadingAnchor constant:6],
        [self.navStack.trailingAnchor constraintEqualToAnchor:self.navContainer.trailingAnchor constant:-6],
        [self.navStack.topAnchor constraintEqualToAnchor:self.navContainer.topAnchor constant:6],
        [self.navStack.bottomAnchor constraintEqualToAnchor:self.navContainer.bottomAnchor constant:-6],
    ]];

    NSArray<NSArray<NSString *> *> *tabs = @[
        @[ @"Chơi", @"play.fill" ],
        @[ @"Bản & Mod", @"square.stack.3d.up.fill" ],
        @[ @"Kho", @"folder.fill" ],
        @[ @"Log", @"terminal.fill" ],
        @[ @"Cài đặt", @"slider.horizontal.3" ],
    ];
    for (NSInteger i = 0; i < (NSInteger)tabs.count; i++) {
        UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
        b.tag = i;
        b.layer.cornerRadius = 12;
        if (@available(iOS 15.0, *)) {
            UIButtonConfiguration *cfg = [UIButtonConfiguration plainButtonConfiguration];
            cfg.image = [UIImage systemImageNamed:tabs[i][1]];
            cfg.title = tabs[i][0];
            cfg.imagePlacement = NSDirectionalRectEdgeTop;
            cfg.imagePadding = 3;
            cfg.contentInsets = NSDirectionalEdgeInsetsMake(5, 2, 5, 2);
            cfg.titleTextAttributesTransformer = ^NSDictionary<NSAttributedStringKey, id> *(NSDictionary<NSAttributedStringKey, id> *inAttr) {
                NSMutableDictionary *m = [inAttr mutableCopy];
                m[NSFontAttributeName] = [UIFont systemFontOfSize:10 weight:UIFontWeightSemibold];
                return m;
            };
            b.configuration = cfg;
        } else {
            [b setTitle:tabs[i][0] forState:UIControlStateNormal];
        }
        [b addTarget:self action:@selector(navTapped:) forControlEvents:UIControlEventTouchUpInside];
        [self.navStack addArrangedSubview:b];
        [self.navButtons addObject:b];
    }

    self.contentHost = [[UIView alloc] initWithFrame:CGRectZero];
    self.contentHost.translatesAutoresizingMaskIntoConstraints = NO;
    self.contentHost.backgroundColor = UIColor.clearColor;
    [self.view addSubview:self.contentHost];
}

- (void)updateResponsiveLayout {
    BOOL wantRail = self.view.bounds.size.width >= 600.0;
    if (self.activeLayoutConstraints.count > 0 && wantRail == self.usingRailLayout) return;
    self.usingRailLayout = wantRail;
    if (self.activeLayoutConstraints) {
        [NSLayoutConstraint deactivateConstraints:self.activeLayoutConstraints];
    }
    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
    if (wantRail) {
        self.navStack.axis = UILayoutConstraintAxisVertical;
        self.activeLayoutConstraints = @[
            [self.navContainer.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor],
            [self.navContainer.topAnchor constraintEqualToAnchor:self.view.topAnchor],
            [self.navContainer.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
            [self.navContainer.widthAnchor constraintEqualToConstant:82],
            [self.contentHost.leadingAnchor constraintEqualToAnchor:self.navContainer.trailingAnchor],
            [self.contentHost.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor],
            [self.contentHost.topAnchor constraintEqualToAnchor:safe.topAnchor],
            [self.contentHost.bottomAnchor constraintEqualToAnchor:safe.bottomAnchor],
        ];
    } else {
        self.navStack.axis = UILayoutConstraintAxisHorizontal;
        self.activeLayoutConstraints = @[
            [self.navContainer.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
            [self.navContainer.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
            [self.navContainer.bottomAnchor constraintEqualToAnchor:safe.bottomAnchor],
            [self.navContainer.heightAnchor constraintEqualToConstant:62],
            [self.contentHost.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor],
            [self.contentHost.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor],
            [self.contentHost.topAnchor constraintEqualToAnchor:safe.topAnchor],
            [self.contentHost.bottomAnchor constraintEqualToAnchor:self.navContainer.topAnchor],
        ];
    }
    [NSLayoutConstraint activateConstraints:self.activeLayoutConstraints];
}

- (void)addTabRootView:(UIView *)v {
    v.translatesAutoresizingMaskIntoConstraints = NO;
    v.hidden = YES;
    [self.contentHost addSubview:v];
    [NSLayoutConstraint activateConstraints:@[
        [v.leadingAnchor constraintEqualToAnchor:self.contentHost.leadingAnchor],
        [v.trailingAnchor constraintEqualToAnchor:self.contentHost.trailingAnchor],
        [v.topAnchor constraintEqualToAnchor:self.contentHost.topAnchor],
        [v.bottomAnchor constraintEqualToAnchor:self.contentHost.bottomAnchor],
    ]];
    [self.tabViews addObject:v];
}

- (void)navTapped:(UIButton *)sender {
    [self selectTab:sender.tag];
}

- (void)selectTab:(NSInteger)idx {
    self.selectedTab = idx;
    for (NSInteger i = 0; i < (NSInteger)self.tabViews.count; i++) {
        self.tabViews[i].hidden = (i != idx);
        UIButton *b = self.navButtons[i];
        BOOL active = (i == idx);
        b.backgroundColor = active ? DDAccentContainer() : UIColor.clearColor;
        b.tintColor = active ? DDAccentColor() : DDTextSecondary();
        [b setTitleColor:active ? DDAccentColor() : DDTextSecondary() forState:UIControlStateNormal];
    }
    if (idx == 0) [self refreshHome];
    else if (idx == 1) [self refreshBrowseTab];
    else if (idx == 2) [self reloadLibraryFiles];
    else if (idx == 3) [self refreshLogView];
    else if (idx == 4) [self updateSettingsLabels];
}

// MARK: - Tab 0: Home (Zalith 2 style)

- (void)buildHomeTab {
    UIScrollView *scroll = [[UIScrollView alloc] init];
    scroll.alwaysBounceVertical = YES;
    UIStackView *col = [[UIStackView alloc] init];
    col.axis = UILayoutConstraintAxisVertical;
    col.spacing = 12;
    col.translatesAutoresizingMaskIntoConstraints = NO;
    [scroll addSubview:col];
    [NSLayoutConstraint activateConstraints:@[
        [col.leadingAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.leadingAnchor constant:16],
        [col.trailingAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.trailingAnchor constant:-16],
        [col.topAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.topAnchor constant:14],
        [col.bottomAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.bottomAnchor constant:-22],
        [col.widthAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.widthAnchor constant:-32],
    ]];

    // Brand header row with app icon + profile selector button
    UIStackView *hdr = [[UIStackView alloc] init];
    hdr.axis = UILayoutConstraintAxisHorizontal;
    hdr.alignment = UIStackViewAlignmentCenter;
    hdr.spacing = 10;

    UIImageView *iconView = [[UIImageView alloc] initWithImage:DDLoadAppIconImage()];
    iconView.translatesAutoresizingMaskIntoConstraints = NO;
    iconView.contentMode = UIViewContentModeScaleAspectFill;
    iconView.layer.cornerRadius = 11;
    iconView.clipsToBounds = YES;
    iconView.tintColor = DDAccentColor();
    [iconView.widthAnchor constraintEqualToConstant:44].active = YES;
    [iconView.heightAnchor constraintEqualToConstant:44].active = YES;
    [hdr addArrangedSubview:iconView];

    UIStackView *titleCol = [[UIStackView alloc] init];
    titleCol.axis = UILayoutConstraintAxisVertical;
    titleCol.spacing = 1;
    [titleCol addArrangedSubview:DDMakeLabel(@"DroidDirect Native", 20, UIFontWeightBold, DDTextPrimary())];
    [titleCol addArrangedSubview:DDMakeLabel([NSString stringWithFormat:@"v%s · Java 25 · SDL3 · Vulkan / MobileGlues", DD_APP_VERSION],
                                             11, UIFontWeightMedium, DDTextSecondary())];
    [hdr addArrangedSubview:titleCol];

    self.profileSwitchBtn = DDMakePillButton(@"Hồ sơ ▾", DDSurfaceHigh(), DDAccentColor(), self, @selector(openProfilePickerTapped));
    self.profileSwitchBtn.titleLabel.font = [UIFont systemFontOfSize:12 weight:UIFontWeightBold];
    [self.profileSwitchBtn setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [hdr addArrangedSubview:self.profileSwitchBtn];
    [col addArrangedSubview:hdr];

    // Previous-session crash analysis banner (hidden when clean)
    self.crashCard = DDMakeCard(14);
    self.crashCard.backgroundColor = [DDErrorColor() colorWithAlphaComponent:0.12];
    self.crashCard.layer.borderColor = [DDErrorColor() colorWithAlphaComponent:0.55].CGColor;
    self.crashCard.hidden = YES;
    UIStackView *cs = [[UIStackView alloc] init];
    cs.axis = UILayoutConstraintAxisVertical;
    cs.spacing = 6;
    cs.translatesAutoresizingMaskIntoConstraints = NO;
    [self.crashCard addSubview:cs];
    [NSLayoutConstraint activateConstraints:@[
        [cs.leadingAnchor constraintEqualToAnchor:self.crashCard.leadingAnchor constant:14],
        [cs.trailingAnchor constraintEqualToAnchor:self.crashCard.trailingAnchor constant:-14],
        [cs.topAnchor constraintEqualToAnchor:self.crashCard.topAnchor constant:12],
        [cs.bottomAnchor constraintEqualToAnchor:self.crashCard.bottomAnchor constant:-12],
    ]];
    self.crashTitleLabel = DDMakeLabel(@"", 13.5, UIFontWeightBold, DDErrorColor());
    self.crashBodyLabel = DDMakeLabel(@"", 11.5, UIFontWeightRegular, DDTextPrimary());
    UIStackView *cBtns = [[UIStackView alloc] init];
    cBtns.axis = UILayoutConstraintAxisHorizontal;
    cBtns.distribution = UIStackViewDistributionFillEqually;
    cBtns.spacing = 8;
    self.crashFixBtn = DDMakePillButton(@"Sửa nhanh", DDErrorColor(), DDColorHex(0x2B0907, 1.0), self, @selector(applyCrashFixTapped));
    UIButton *cLog = DDMakePillButton(@"Xem log", DDSurfaceHigh(), DDTextPrimary(), self, @selector(viewPrevLogTapped));
    UIButton *cDismiss = DDMakePillButton(@"Ẩn", DDSurfaceHigh(), DDTextSecondary(), self, @selector(dismissCrashTapped));
    [cBtns addArrangedSubview:self.crashFixBtn];
    [cBtns addArrangedSubview:cLog];
    [cBtns addArrangedSubview:cDismiss];
    [cs addArrangedSubview:self.crashTitleLabel];
    [cs addArrangedSubview:self.crashBodyLabel];
    [cs addArrangedSubview:cBtns];
    [col addArrangedSubview:self.crashCard];

    // Hero card
    UIView *hero = DDMakeCard(16);
    hero.backgroundColor = DDSurfaceMid();
    UIStackView *heroStack = [[UIStackView alloc] init];
    heroStack.axis = UILayoutConstraintAxisVertical;
    heroStack.spacing = 8;
    heroStack.translatesAutoresizingMaskIntoConstraints = NO;
    [hero addSubview:heroStack];
    [NSLayoutConstraint activateConstraints:@[
        [heroStack.leadingAnchor constraintEqualToAnchor:hero.leadingAnchor constant:16],
        [heroStack.trailingAnchor constraintEqualToAnchor:hero.trailingAnchor constant:-16],
        [heroStack.topAnchor constraintEqualToAnchor:hero.topAnchor constant:16],
        [heroStack.bottomAnchor constraintEqualToAnchor:hero.bottomAnchor constant:-16],
    ]];

    UIStackView *heroTop = [[UIStackView alloc] init];
    heroTop.axis = UILayoutConstraintAxisHorizontal;
    heroTop.alignment = UIStackViewAlignmentCenter;
    heroTop.spacing = 6;
    self.heroVersionLabel = DDMakeLabel(@"Minecraft 26.3", 19, UIFontWeightBold, DDTextPrimary());
    self.heroVersionLabel.adjustsFontSizeToFitWidth = YES;
    self.heroVersionLabel.minimumScaleFactor = 0.72;
    self.heroLoaderBadge = DDMakeLabel(@" VANILLA ", 10, UIFontWeightBold, DDAccentColor());
    self.heroLoaderBadge.backgroundColor = DDAccentContainer();
    self.heroLoaderBadge.layer.cornerRadius = 7;
    self.heroLoaderBadge.clipsToBounds = YES;
    [self.heroLoaderBadge setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    self.heroBadgeLabel = DDMakeLabel(@" CHƯA CÀI ", 10, UIFontWeightBold, DDOnAccentColor());
    self.heroBadgeLabel.backgroundColor = DDWarnColor();
    self.heroBadgeLabel.layer.cornerRadius = 7;
    self.heroBadgeLabel.clipsToBounds = YES;
    [self.heroBadgeLabel setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [heroTop addArrangedSubview:self.heroVersionLabel];
    [heroTop addArrangedSubview:self.heroLoaderBadge];
    [heroTop addArrangedSubview:self.heroBadgeLabel];
    [heroStack addArrangedSubview:heroTop];

    self.heroSubLabel = DDMakeLabel(@"", 12, UIFontWeightRegular, DDTextSecondary());
    [heroStack addArrangedSubview:self.heroSubLabel];

    UIStackView *btnRow = [[UIStackView alloc] init];
    btnRow.axis = UILayoutConstraintAxisHorizontal;
    btnRow.spacing = 8;
    self.primaryPlayBtn = DDMakePillButton(@"Chơi ngay", DDAccentColor(), DDOnAccentColor(), self, @selector(primaryPlayTapped));
    self.secondaryActionBtn = DDMakePillButton(@"Kiểm tra / Tải lại", DDSurfaceHigh(), DDTextPrimary(), self, @selector(installSelectedTapped));
    [self.primaryPlayBtn.heightAnchor constraintEqualToConstant:44].active = YES;
    [self.secondaryActionBtn.heightAnchor constraintEqualToConstant:44].active = YES;
    [btnRow addArrangedSubview:self.primaryPlayBtn];
    [btnRow addArrangedSubview:self.secondaryActionBtn];
    [heroStack addArrangedSubview:btnRow];

    self.dlProgress = [[UIProgressView alloc] initWithProgressViewStyle:UIProgressViewStyleDefault];
    self.dlProgress.progressTintColor = DDAccentColor();
    self.dlProgress.trackTintColor = DDSurfaceHigh();
    self.dlProgress.hidden = YES;
    [heroStack addArrangedSubview:self.dlProgress];

    UIStackView *dlRow = [[UIStackView alloc] init];
    dlRow.axis = UILayoutConstraintAxisHorizontal;
    dlRow.spacing = 8;
    dlRow.alignment = UIStackViewAlignmentCenter;
    self.dlStatusLabel = DDMakeLabel(@"", 11.5, UIFontWeightMedium, DDTextSecondary());
    self.dlStatusLabel.hidden = YES;
    self.dlCancelBtn = DDMakePillButton(@"Hủy", DDSurfaceHigh(), DDErrorColor(), self, @selector(cancelDownloadTapped));
    self.dlCancelBtn.hidden = YES;
    [self.dlCancelBtn setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [dlRow addArrangedSubview:self.dlStatusLabel];
    [dlRow addArrangedSubview:self.dlCancelBtn];
    [heroStack addArrangedSubview:dlRow];
    [col addArrangedSubview:hero];

    // Quick-action strip (Fabric / Modrinth / Preset)
    UIStackView *quickRow = [[UIStackView alloc] init];
    quickRow.axis = UILayoutConstraintAxisHorizontal;
    quickRow.distribution = UIStackViewDistributionFillEqually;
    quickRow.spacing = 8;
    [quickRow addArrangedSubview:DDMakePillButton(@"Cài Fabric", DDSurfaceLow(), DDAccentColor(), self, @selector(jumpToFabricTapped))];
    [quickRow addArrangedSubview:DDMakePillButton(@"Tải Mod FPS", DDSurfaceLow(), DDAccentColor(), self, @selector(jumpToModrinthTapped))];
    [quickRow addArrangedSubview:DDMakePillButton(@"Preset mượt", DDSurfaceLow(), DDTextPrimary(), self, @selector(quickUltraFpsTapped))];
    for (UIView *v in quickRow.arrangedSubviews) {
        v.layer.borderWidth = 1;
        v.layer.borderColor = DDOutlineColor().CGColor;
    }
    [col addArrangedSubview:quickRow];

    // Account card
    UIView *acctCard = DDMakeCard(14);
    UIStackView *acctRow = [[UIStackView alloc] init];
    acctRow.axis = UILayoutConstraintAxisHorizontal;
    acctRow.alignment = UIStackViewAlignmentCenter;
    acctRow.spacing = 10;
    acctRow.translatesAutoresizingMaskIntoConstraints = NO;
    [acctCard addSubview:acctRow];
    [NSLayoutConstraint activateConstraints:@[
        [acctRow.leadingAnchor constraintEqualToAnchor:acctCard.leadingAnchor constant:14],
        [acctRow.trailingAnchor constraintEqualToAnchor:acctCard.trailingAnchor constant:-14],
        [acctRow.topAnchor constraintEqualToAnchor:acctCard.topAnchor constant:12],
        [acctRow.bottomAnchor constraintEqualToAnchor:acctCard.bottomAnchor constant:-12],
    ]];
    UIStackView *acctCol = [[UIStackView alloc] init];
    acctCol.axis = UILayoutConstraintAxisVertical;
    acctCol.spacing = 2;
    self.accountTitleLabel = DDMakeLabel(@"Chế độ Demo (Mojang)", 14, UIFontWeightSemibold, DDTextPrimary());
    self.accountSubLabel = DDMakeLabel(@"Đăng nhập Microsoft để chơi đầy đủ", 11.5, UIFontWeightRegular, DDTextSecondary());
    [acctCol addArrangedSubview:self.accountTitleLabel];
    [acctCol addArrangedSubview:self.accountSubLabel];
    self.accountActionBtn = DDMakePillButton(@"Đăng nhập", DDSurfaceHigh(), DDAccentColor(), self, @selector(accountActionTapped));
    [self.accountActionBtn setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [acctRow addArrangedSubview:acctCol];
    [acctRow addArrangedSubview:self.accountActionBtn];
    [col addArrangedSubview:acctCard];

    // Status row (JIT / RAM / Runtime)
    UIStackView *statRow = [[UIStackView alloc] init];
    statRow.axis = UILayoutConstraintAxisHorizontal;
    statRow.distribution = UIStackViewDistributionFillEqually;
    statRow.spacing = 8;

    UIView *(^statCard)(NSString *, UILabel **, UIButton **) = ^(NSString *title, UILabel **valOut, UIButton **btnOut) {
        UIView *c = DDMakeCard(12);
        UIStackView *s = [[UIStackView alloc] init];
        s.axis = UILayoutConstraintAxisVertical;
        s.spacing = 4;
        s.translatesAutoresizingMaskIntoConstraints = NO;
        [c addSubview:s];
        [NSLayoutConstraint activateConstraints:@[
            [s.leadingAnchor constraintEqualToAnchor:c.leadingAnchor constant:10],
            [s.trailingAnchor constraintEqualToAnchor:c.trailingAnchor constant:-10],
            [s.topAnchor constraintEqualToAnchor:c.topAnchor constant:10],
            [s.bottomAnchor constraintEqualToAnchor:c.bottomAnchor constant:-10],
        ]];
        [s addArrangedSubview:DDMakeLabel(title, 10.5, UIFontWeightSemibold, DDTextSecondary())];
        UILabel *v = DDMakeLabel(@"--", 12.5, UIFontWeightBold, DDTextPrimary());
        [s addArrangedSubview:v];
        if (valOut) *valOut = v;
        if (btnOut) {
            UIButton *b = DDMakePillButton(@"Bật JIT", DDAccentContainer(), DDAccentColor(), self, @selector(enableJITTapped));
            b.titleLabel.font = [UIFont systemFontOfSize:10.5 weight:UIFontWeightBold];
            b.contentEdgeInsets = UIEdgeInsetsMake(4, 7, 4, 7);
            b.hidden = YES;
            [s addArrangedSubview:b];
            *btnOut = b;
        }
        return c;
    };
    UILabel *jitV = nil, *ramV = nil, *rtV = nil;
    UIButton *jitB = nil;
    [statRow addArrangedSubview:statCard(@"JIT", &jitV, &jitB)];
    [statRow addArrangedSubview:statCard(@"RAM", &ramV, NULL)];
    [statRow addArrangedSubview:statCard(@"RUNTIME", &rtV, NULL)];
    self.jitValueLabel = jitV;
    self.jitFixBtn = jitB;
    self.ramValueLabel = ramV;
    self.rtValueLabel = rtV;
    [col addArrangedSubview:statRow];

    // Preflight checklist card
    UIView *pfCard = DDMakeCard(14);
    UIStackView *pfWrap = [[UIStackView alloc] init];
    pfWrap.axis = UILayoutConstraintAxisVertical;
    pfWrap.spacing = 6;
    pfWrap.translatesAutoresizingMaskIntoConstraints = NO;
    [pfCard addSubview:pfWrap];
    [NSLayoutConstraint activateConstraints:@[
        [pfWrap.leadingAnchor constraintEqualToAnchor:pfCard.leadingAnchor constant:14],
        [pfWrap.trailingAnchor constraintEqualToAnchor:pfCard.trailingAnchor constant:-14],
        [pfWrap.topAnchor constraintEqualToAnchor:pfCard.topAnchor constant:12],
        [pfWrap.bottomAnchor constraintEqualToAnchor:pfCard.bottomAnchor constant:-12],
    ]];
    [pfWrap addArrangedSubview:DDMakeLabel(@"Kiểm tra trước khi chạy (Preflight)", 13.5, UIFontWeightBold, DDTextPrimary())];
    self.preflightStack = [[UIStackView alloc] init];
    self.preflightStack.axis = UILayoutConstraintAxisVertical;
    self.preflightStack.spacing = 4;
    [pfWrap addArrangedSubview:self.preflightStack];
    [col addArrangedSubview:pfCard];

    [self addTabRootView:scroll];
}

// MARK: - Tab 1: Versions / Fabric / Modrinth

- (void)buildBrowseTab {
    UIView *wrap = [[UIView alloc] init];
    UIStackView *header = [[UIStackView alloc] init];
    header.axis = UILayoutConstraintAxisVertical;
    header.spacing = 8;
    header.translatesAutoresizingMaskIntoConstraints = NO;
    [wrap addSubview:header];

    self.browseModeSeg = [[UISegmentedControl alloc] initWithItems:@[ @"Phiên bản", @"Fabric", @"Modrinth" ]];
    self.browseModeSeg.selectedSegmentIndex = 0;
    [self.browseModeSeg addTarget:self action:@selector(browseModeChanged) forControlEvents:UIControlEventValueChanged];
    [header addArrangedSubview:self.browseModeSeg];

    // Versions bar
    UIStackView *vBar = [[UIStackView alloc] init];
    vBar.axis = UILayoutConstraintAxisHorizontal;
    vBar.spacing = 8;
    vBar.alignment = UIStackViewAlignmentCenter;
    self.versionsInfoLabel = DDMakeLabel(@"Mojang", 13.5, UIFontWeightBold, DDTextPrimary());
    UILabel *snapLbl = DDMakeLabel(@"Snap", 11.5, UIFontWeightMedium, DDTextSecondary());
    [snapLbl setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    self.snapshotSwitch = [[UISwitch alloc] init];
    self.snapshotSwitch.onTintColor = DDAccentColor();
    self.snapshotSwitch.on = [NSUserDefaults.standardUserDefaults boolForKey:DDPrefIncludeSnapshots];
    [self.snapshotSwitch addTarget:self action:@selector(snapshotToggled:) forControlEvents:UIControlEventValueChanged];
    UIButton *refBtn = DDMakePillButton(@"Làm mới", DDSurfaceHigh(), DDTextPrimary(), self, @selector(reloadManifest));
    [refBtn setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [vBar addArrangedSubview:self.versionsInfoLabel];
    [vBar addArrangedSubview:snapLbl];
    [vBar addArrangedSubview:self.snapshotSwitch];
    [vBar addArrangedSubview:refBtn];
    self.versionsControlsBar = vBar;
    [header addArrangedSubview:vBar];

    // Fabric bar
    UIStackView *fBar = [[UIStackView alloc] init];
    fBar.axis = UILayoutConstraintAxisHorizontal;
    fBar.spacing = 8;
    fBar.alignment = UIStackViewAlignmentCenter;
    self.fabricInfoLabel = DDMakeLabel(@"Chọn Fabric Loader để cài", 13, UIFontWeightMedium, DDTextSecondary());
    UIButton *fRef = DDMakePillButton(@"Tải DS", DDSurfaceHigh(), DDAccentColor(), self, @selector(reloadFabricLoaders));
    [fRef setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [fBar addArrangedSubview:self.fabricInfoLabel];
    [fBar addArrangedSubview:fRef];
    self.fabricControlsBar = fBar;
    fBar.hidden = YES;
    [header addArrangedSubview:fBar];

    // Modrinth bar
    UIStackView *mBar = [[UIStackView alloc] init];
    mBar.axis = UILayoutConstraintAxisVertical;
    mBar.spacing = 6;
    self.modrinthSearchBar = [[UISearchBar alloc] init];
    self.modrinthSearchBar.searchBarStyle = UISearchBarStyleMinimal;
    self.modrinthSearchBar.placeholder = @"Tìm mod, shader, resource pack trên Modrinth...";
    self.modrinthSearchBar.delegate = self;
    self.modrinthSearchBar.barStyle = UIBarStyleBlack;
    self.modrinthSearchBar.tintColor = DDAccentColor();
    self.modrinthTypeSeg = [[UISegmentedControl alloc] initWithItems:@[ @"Mod (Fabric)", @"Shader", @"Resource" ]];
    self.modrinthTypeSeg.selectedSegmentIndex = 0;
    [self.modrinthTypeSeg addTarget:self action:@selector(modrinthFilterChanged) forControlEvents:UIControlEventValueChanged];
    self.modrinthStatusLabel = DDMakeLabel(@"Gói tối ưu FPS gợi ý (để trống ô tìm kiếm)", 11.5, UIFontWeightMedium, DDTextSecondary());
    [mBar addArrangedSubview:self.modrinthSearchBar];
    [mBar addArrangedSubview:self.modrinthTypeSeg];
    [mBar addArrangedSubview:self.modrinthStatusLabel];
    self.modrinthControlsBar = mBar;
    mBar.hidden = YES;
    [header addArrangedSubview:mBar];

    self.browseTable = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain];
    self.browseTable.translatesAutoresizingMaskIntoConstraints = NO;
    self.browseTable.backgroundColor = UIColor.clearColor;
    self.browseTable.separatorColor = DDOutlineColor();
    self.browseTable.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
    self.browseTable.dataSource = self;
    self.browseTable.delegate = self;
    [wrap addSubview:self.browseTable];

    [NSLayoutConstraint activateConstraints:@[
        [header.leadingAnchor constraintEqualToAnchor:wrap.leadingAnchor constant:14],
        [header.trailingAnchor constraintEqualToAnchor:wrap.trailingAnchor constant:-14],
        [header.topAnchor constraintEqualToAnchor:wrap.topAnchor constant:12],
        [self.browseTable.leadingAnchor constraintEqualToAnchor:wrap.leadingAnchor],
        [self.browseTable.trailingAnchor constraintEqualToAnchor:wrap.trailingAnchor],
        [self.browseTable.topAnchor constraintEqualToAnchor:header.bottomAnchor constant:8],
        [self.browseTable.bottomAnchor constraintEqualToAnchor:wrap.bottomAnchor],
    ]];
    [self addTabRootView:wrap];
}

// MARK: - Tab 2: Library (Mods / Resources / Shaders / Worlds)

- (void)buildLibraryTab {
    UIView *wrap = [[UIView alloc] init];
    UIStackView *top = [[UIStackView alloc] init];
    top.axis = UILayoutConstraintAxisVertical;
    top.spacing = 8;
    top.translatesAutoresizingMaskIntoConstraints = NO;
    [wrap addSubview:top];

    UIStackView *row = [[UIStackView alloc] init];
    row.axis = UILayoutConstraintAxisHorizontal;
    row.spacing = 8;
    row.alignment = UIStackViewAlignmentCenter;
    self.libraryProfileLabel = DDMakeLabel(@"Hồ sơ: Mặc định", 14, UIFontWeightBold, DDTextPrimary());
    UIButton *impBtn = DDMakePillButton(@"+ Nhập .jar/.zip", DDAccentColor(), DDOnAccentColor(), self, @selector(importFileTapped));
    [impBtn setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [row addArrangedSubview:self.libraryProfileLabel];
    [row addArrangedSubview:impBtn];
    [top addArrangedSubview:row];

    self.librarySeg = [[UISegmentedControl alloc] initWithItems:@[ @"Mods", @"Resources", @"Shaders", @"Worlds" ]];
    self.librarySeg.selectedSegmentIndex = 0;
    [self.librarySeg addTarget:self action:@selector(reloadLibraryFiles) forControlEvents:UIControlEventValueChanged];
    [top addArrangedSubview:self.librarySeg];

    self.libraryTable = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain];
    self.libraryTable.translatesAutoresizingMaskIntoConstraints = NO;
    self.libraryTable.backgroundColor = UIColor.clearColor;
    self.libraryTable.separatorColor = DDOutlineColor();
    self.libraryTable.dataSource = self;
    self.libraryTable.delegate = self;
    [wrap addSubview:self.libraryTable];

    [NSLayoutConstraint activateConstraints:@[
        [top.leadingAnchor constraintEqualToAnchor:wrap.leadingAnchor constant:14],
        [top.trailingAnchor constraintEqualToAnchor:wrap.trailingAnchor constant:-14],
        [top.topAnchor constraintEqualToAnchor:wrap.topAnchor constant:12],
        [self.libraryTable.leadingAnchor constraintEqualToAnchor:wrap.leadingAnchor],
        [self.libraryTable.trailingAnchor constraintEqualToAnchor:wrap.trailingAnchor],
        [self.libraryTable.topAnchor constraintEqualToAnchor:top.bottomAnchor constant:8],
        [self.libraryTable.bottomAnchor constraintEqualToAnchor:wrap.bottomAnchor],
    ]];
    [self addTabRootView:wrap];
}

// MARK: - Tab 3: Logs & Diagnostics

- (void)buildLogsTab {
    UIView *wrap = [[UIView alloc] init];
    UIStackView *top = [[UIStackView alloc] init];
    top.axis = UILayoutConstraintAxisVertical;
    top.spacing = 8;
    top.translatesAutoresizingMaskIntoConstraints = NO;
    [wrap addSubview:top];

    self.logSourceSeg = [[UISegmentedControl alloc] initWithItems:@[ @"Hiện tại", @"Phiên trước" ]];
    self.logSourceSeg.selectedSegmentIndex = 0;
    [self.logSourceSeg addTarget:self action:@selector(refreshLogView) forControlEvents:UIControlEventValueChanged];
    [top addArrangedSubview:self.logSourceSeg];

    UIStackView *btnRow = [[UIStackView alloc] init];
    btnRow.axis = UILayoutConstraintAxisHorizontal;
    btnRow.spacing = 6;
    btnRow.distribution = UIStackViewDistributionFillProportionally;
    [btnRow addArrangedSubview:DDMakePillButton(@"Chẩn đoán", DDSurfaceHigh(), DDTextPrimary(), self, @selector(dumpDiagTapped))];
    [btnRow addArrangedSubview:DDMakePillButton(@"Test dylib", DDAccentContainer(), DDAccentColor(), self, @selector(probeDylibsTapped))];
    [btnRow addArrangedSubview:DDMakePillButton(@"Chép", DDSurfaceHigh(), DDTextPrimary(), self, @selector(copyLogTapped))];
    [btnRow addArrangedSubview:DDMakePillButton(@"Chia sẻ", DDSurfaceHigh(), DDTextPrimary(), self, @selector(shareLogTapped))];
    [btnRow addArrangedSubview:DDMakePillButton(@"Xóa", DDSurfaceHigh(), DDErrorColor(), self, @selector(clearLogTapped))];
    [top addArrangedSubview:btnRow];

    self.logCrashHint = DDMakeLabel(@"", 11.5, UIFontWeightSemibold, DDWarnColor());
    self.logCrashHint.hidden = YES;
    [top addArrangedSubview:self.logCrashHint];

    self.logTextView = [[UITextView alloc] init];
    self.logTextView.translatesAutoresizingMaskIntoConstraints = NO;
    self.logTextView.backgroundColor = DDSurfaceLow();
    self.logTextView.textColor = [UIColor colorWithWhite:0.90 alpha:1.0];
    self.logTextView.font = [UIFont monospacedSystemFontOfSize:10.5 weight:UIFontWeightRegular];
    self.logTextView.editable = NO;
    self.logTextView.layer.cornerRadius = 12;
    self.logTextView.layer.borderWidth = 1;
    self.logTextView.layer.borderColor = DDOutlineColor().CGColor;
    [wrap addSubview:self.logTextView];

    [NSLayoutConstraint activateConstraints:@[
        [top.leadingAnchor constraintEqualToAnchor:wrap.leadingAnchor constant:14],
        [top.trailingAnchor constraintEqualToAnchor:wrap.trailingAnchor constant:-14],
        [top.topAnchor constraintEqualToAnchor:wrap.topAnchor constant:12],
        [self.logTextView.leadingAnchor constraintEqualToAnchor:wrap.leadingAnchor constant:14],
        [self.logTextView.trailingAnchor constraintEqualToAnchor:wrap.trailingAnchor constant:-14],
        [self.logTextView.topAnchor constraintEqualToAnchor:top.bottomAnchor constant:8],
        [self.logTextView.bottomAnchor constraintEqualToAnchor:wrap.bottomAnchor constant:-12],
    ]];
    [self addTabRootView:wrap];
}

// MARK: - Tab 4: Settings

- (void)buildSettingsTab {
    UIScrollView *scroll = [[UIScrollView alloc] init];
    scroll.alwaysBounceVertical = YES;
    UIStackView *col = [[UIStackView alloc] init];
    col.axis = UILayoutConstraintAxisVertical;
    col.spacing = 12;
    col.translatesAutoresizingMaskIntoConstraints = NO;
    [scroll addSubview:col];
    [NSLayoutConstraint activateConstraints:@[
        [col.leadingAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.leadingAnchor constant:16],
        [col.trailingAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.trailingAnchor constant:-16],
        [col.topAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.topAnchor constant:14],
        [col.bottomAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.bottomAnchor constant:-28],
        [col.widthAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.widthAnchor constant:-32],
    ]];

    NSUserDefaults *ud = NSUserDefaults.standardUserDefaults;
    [col addArrangedSubview:DDMakeLabel(@"Cài đặt", 20, UIFontWeightBold, DDTextPrimary())];

    UIStackView *(^makeCardStack)(void) = ^{
        UIView *c = DDMakeCard(14);
        UIStackView *s = [[UIStackView alloc] init];
        s.axis = UILayoutConstraintAxisVertical;
        s.spacing = 10;
        s.translatesAutoresizingMaskIntoConstraints = NO;
        [c addSubview:s];
        [NSLayoutConstraint activateConstraints:@[
            [s.leadingAnchor constraintEqualToAnchor:c.leadingAnchor constant:14],
            [s.trailingAnchor constraintEqualToAnchor:c.trailingAnchor constant:-14],
            [s.topAnchor constraintEqualToAnchor:c.topAnchor constant:12],
            [s.bottomAnchor constraintEqualToAnchor:c.bottomAnchor constant:-12],
        ]];
        [col addArrangedSubview:c];
        return s;
    };

    UIStackView *(^switchRow)(NSString *, BOOL, UISwitch **, SEL) = ^(NSString *title, BOOL on, UISwitch **swOut, SEL act) {
        UIStackView *r = [[UIStackView alloc] init];
        r.axis = UILayoutConstraintAxisHorizontal;
        r.alignment = UIStackViewAlignmentCenter;
        [r addArrangedSubview:DDMakeLabel(title, 13, UIFontWeightMedium, DDTextPrimary())];
        UISwitch *sw = [[UISwitch alloc] init];
        sw.onTintColor = DDAccentColor();
        sw.on = on;
        [sw addTarget:self action:act forControlEvents:UIControlEventValueChanged];
        [r addArrangedSubview:sw];
        if (swOut) *swOut = sw;
        return r;
    };

    UIStackView *(^stepperRow)(NSString *, double, double, double, UILabel **, UIStepper **, SEL) =
    ^(NSString *title, double mn, double mx, double val, UILabel **lOut, UIStepper **sOut, SEL act) {
        UIStackView *r = [[UIStackView alloc] init];
        r.axis = UILayoutConstraintAxisHorizontal;
        r.alignment = UIStackViewAlignmentCenter;
        UILabel *l = DDMakeLabel(title, 13, UIFontWeightMedium, DDTextPrimary());
        UIStepper *st = [[UIStepper alloc] init];
        st.minimumValue = mn;
        st.maximumValue = mx;
        st.value = val;
        [st addTarget:self action:act forControlEvents:UIControlEventValueChanged];
        [r addArrangedSubview:l];
        [r addArrangedSubview:st];
        if (lOut) *lOut = l;
        if (sOut) *sOut = st;
        return r;
    };

    // 1. FPS Presets & Dual-Renderer & RAM
    UIStackView *ps = makeCardStack();
    [ps addArrangedSubview:DDMakeLabel(@"Hiệu năng & Đồ họa", 14, UIFontWeightBold, DDAccentColor())];
    self.presetSeg = [[UISegmentedControl alloc] initWithItems:@[ @"Siêu mượt", @"Cân bằng", @"Đẹp", @"Shader" ]];
    NSString *curPreset = [ud stringForKey:DDPrefPerfPreset] ?: @"balanced";
    self.presetSeg.selectedSegmentIndex = [curPreset isEqualToString:@"ultra_fps"] ? 0
        : ([curPreset isEqualToString:@"quality"] ? 2 : ([curPreset isEqualToString:@"shader"] ? 3 : 1));
    [self.presetSeg addTarget:self action:@selector(presetChanged:) forControlEvents:UIControlEventValueChanged];
    [ps addArrangedSubview:self.presetSeg];

    self.ramSliderLabel = DDMakeLabel(@"Heap tối đa (-Xmx)", 13, UIFontWeightSemibold, DDTextPrimary());
    self.ramSlider = [[UISlider alloc] init];
    self.ramSlider.minimumValue = 512;
    NSInteger maxCap = MAX(1536, MIN(3584, DDPhysicalMemoryMB() - 1024));
    self.ramSlider.maximumValue = (float)maxCap;
    self.ramSlider.value = (float)[ud integerForKey:DDPrefRamMB];
    self.ramSlider.minimumTrackTintColor = DDAccentColor();
    [self.ramSlider addTarget:self action:@selector(ramSliderChanged:) forControlEvents:UIControlEventValueChanged];
    [ps addArrangedSubview:self.ramSliderLabel];
    [ps addArrangedSubview:self.ramSlider];

    [ps addArrangedSubview:DDMakeLabel(@"Backend đồ họa (Minecraft 26.3+)", 13, UIFontWeightSemibold, DDTextPrimary())];
    self.backendSeg = [[UISegmentedControl alloc] initWithItems:@[ @"Vulkan", @"OpenGL (MG)", @"Tự động" ]];
    NSString *bk = [self selectedBackend];
    self.backendSeg.selectedSegmentIndex = [bk isEqualToString:@"opengl"] ? 1 : ([bk isEqualToString:@"auto"] ? 2 : 0);
    [self.backendSeg addTarget:self action:@selector(backendChanged:) forControlEvents:UIControlEventValueChanged];
    [ps addArrangedSubview:self.backendSeg];
    self.backendHintLabel = DDMakeLabel(@"", 11, UIFontWeightRegular, DDTextSecondary());
    [ps addArrangedSubview:self.backendHintLabel];

    UILabel *rdL = nil, *guiL = nil;
    UIStepper *rdS = nil, *guiS = nil;
    [ps addArrangedSubview:stepperRow(@"Tầm nhìn", 2, 16, [ud integerForKey:DDPrefRenderDistance], &rdL, &rdS, @selector(rdChanged:))];
    [ps addArrangedSubview:stepperRow(@"Tỷ lệ GUI", 0, 4, [ud integerForKey:DDPrefGuiScale], &guiL, &guiS, @selector(guiChanged:))];
    self.rdLabel = rdL; self.rdStepper = rdS;
    self.guiLabel = guiL; self.guiStepper = guiS;

    UISwitch *fmSw = nil, *mgSw = nil;
    [ps addArrangedSubview:switchRow(@"MoltenVK Fast Math (tăng nhẹ FPS, có thể lệch nhẹ màu)", [ud boolForKey:DDPrefMvkFastMath], &fmSw, @selector(mvkFastMathChanged:))];
    [ps addArrangedSubview:switchRow(@"MobileGlues Compute Shader (thử nghiệm)", [ud boolForKey:DDPrefMgComputeShader], &mgSw, @selector(mgComputeChanged:))];
    self.mvkFastMathSwitch = fmSw; self.mgComputeSwitch = mgSw;

    [ps addArrangedSubview:DDMakeLabel(@"Cache GLSL MobileGlues (MB)", 12.5, UIFontWeightMedium, DDTextPrimary())];
    self.mgCacheSeg = [[UISegmentedControl alloc] initWithItems:@[ @"Tắt", @"32 MB", @"64 MB", @"128 MB" ]];
    NSInteger cMB = [ud integerForKey:DDPrefMgCacheMB];
    self.mgCacheSeg.selectedSegmentIndex = (cMB <= 0) ? 0 : ((cMB <= 32) ? 1 : ((cMB <= 64) ? 2 : 3));
    [self.mgCacheSeg addTarget:self action:@selector(mgCacheChanged:) forControlEvents:UIControlEventValueChanged];
    [ps addArrangedSubview:self.mgCacheSeg];
    [ps addArrangedSubview:DDMakePillButton(@"Xóa cache shader MobileGlues", DDSurfaceHigh(), DDTextPrimary(), self, @selector(clearMgCacheTapped))];

    // 2. Controls & Zalith 2 7-Theme Swatches
    UIStackView *ctrl = makeCardStack();
    [ctrl addArrangedSubview:DDMakeLabel(@"Điều khiển & Giao diện (Zalith 2)", 14, UIFontWeightBold, DDAccentColor())];

    self.sensLabel = DDMakeLabel(@"Độ nhạy camera", 13, UIFontWeightSemibold, DDTextPrimary());
    self.sensSlider = [[UISlider alloc] init];
    self.sensSlider.minimumValue = 0.4f;
    self.sensSlider.maximumValue = 2.5f;
    self.sensSlider.value = (float)[ud doubleForKey:DDPrefTouchSensitivity];
    self.sensSlider.minimumTrackTintColor = DDAccentColor();
    [self.sensSlider addTarget:self action:@selector(sensChanged:) forControlEvents:UIControlEventValueChanged];
    [ctrl addArrangedSubview:self.sensLabel];
    [ctrl addArrangedSubview:self.sensSlider];

    self.opacityLabel = DDMakeLabel(@"Độ rõ nút cảm ứng", 13, UIFontWeightSemibold, DDTextPrimary());
    self.opacitySlider = [[UISlider alloc] init];
    self.opacitySlider.minimumValue = 0.3f;
    self.opacitySlider.maximumValue = 1.0f;
    self.opacitySlider.value = (float)[ud doubleForKey:DDPrefControlOpacity];
    self.opacitySlider.minimumTrackTintColor = DDAccentColor();
    [self.opacitySlider addTarget:self action:@selector(opacityChanged:) forControlEvents:UIControlEventValueChanged];
    [ctrl addArrangedSubview:self.opacityLabel];
    [ctrl addArrangedSubview:self.opacitySlider];

    [ctrl addArrangedSubview:DDMakeLabel(@"Kiểu bố cục nút (chỉnh vị trí trong Menu khi vào game)", 12.5, UIFontWeightMedium, DDTextPrimary())];
    self.hudPresetSeg = [[UISegmentedControl alloc] initWithItems:@[ @"Đầy đủ", @"Tối giản", @"Tay cầm" ]];
    NSString *hp = [ud stringForKey:DDPrefControlPreset] ?: @"standard";
    self.hudPresetSeg.selectedSegmentIndex = [hp isEqualToString:@"minimal"] ? 1 : ([hp isEqualToString:@"gamepad"] ? 2 : 0);
    [self.hudPresetSeg addTarget:self action:@selector(settingsHudPresetChanged:) forControlEvents:UIControlEventValueChanged];
    [ctrl addArrangedSubview:self.hudPresetSeg];

    UISwitch *hap = nil, *aw = nil, *ct = nil, *vv = nil;
    [ctrl addArrangedSubview:switchRow(@"Rung phản hồi khi chạm nút", [ud boolForKey:DDPrefHapticsEnabled], &hap, @selector(hapticsChanged:))];
    [ctrl addArrangedSubview:switchRow(@"Giữ màn hình luôn sáng", [ud boolForKey:DDPrefKeepAwake], &aw, @selector(awakeChanged:))];
    [ctrl addArrangedSubview:switchRow(@"Hiện nút cảm ứng mặc định", [ud boolForKey:DDPrefShowControls], &ct, @selector(controlsChanged:))];
    [ctrl addArrangedSubview:switchRow(@"Log Vulkan / LWJGL chi tiết (tắt để tăng FPS)", [ud boolForKey:DDPrefVerboseVulkan], &vv, @selector(verboseVkChanged:))];
    self.hapticsSwitch = hap; self.awakeSwitch = aw; self.controlsSwitch = ct; self.verboseVkSwitch = vv;

    [ctrl addArrangedSubview:DDMakeLabel(@"Bảng màu Material 3 (đổi ngay lập tức)", 13, UIFontWeightSemibold, DDTextPrimary())];
    UIStackView *swatchRow = [[UIStackView alloc] init];
    swatchRow.axis = UILayoutConstraintAxisHorizontal;
    swatchRow.distribution = UIStackViewDistributionEqualSpacing;
    swatchRow.alignment = UIStackViewAlignmentCenter;
    NSInteger curIdx = DDCurrentThemeIndex();
    for (NSInteger i = 0; i < DDThemeCount(); i++) {
        DDThemePalette pal = DDThemeAtIndex(i);
        UIButton *sw = [UIButton buttonWithType:UIButtonTypeCustom];
        sw.tag = i;
        sw.backgroundColor = DDColorHex(pal.accent, 1.0);
        sw.layer.cornerRadius = 17;
        sw.layer.borderWidth = (i == curIdx) ? 3.0 : 1.0;
        sw.layer.borderColor = (i == curIdx) ? UIColor.whiteColor.CGColor : DDOutlineColor().CGColor;
        sw.accessibilityLabel = @(pal.displayName);
        [sw.widthAnchor constraintEqualToConstant:34].active = YES;
        [sw.heightAnchor constraintEqualToConstant:34].active = YES;
        [sw addTarget:self action:@selector(themeSwatchTapped:) forControlEvents:UIControlEventTouchUpInside];
        [swatchRow addArrangedSubview:sw];
    }
    [ctrl addArrangedSubview:swatchRow];

    [ctrl addArrangedSubview:DDMakeLabel(@"Tham số JVM tùy chọn", 13, UIFontWeightSemibold, DDTextPrimary())];
    self.jvmArgsField = [[UITextField alloc] init];
    self.jvmArgsField.backgroundColor = DDSurfaceHigh();
    self.jvmArgsField.textColor = DDTextPrimary();
    self.jvmArgsField.font = [UIFont monospacedSystemFontOfSize:12 weight:UIFontWeightRegular];
    self.jvmArgsField.layer.cornerRadius = 8;
    self.jvmArgsField.placeholder = @"-Dfoo=bar (tự lọc cờ lỗi JDK 25 / iOS 16)";
    self.jvmArgsField.text = [ud stringForKey:DDPrefJvmArgs];
    self.jvmArgsField.autocorrectionType = UITextAutocorrectionTypeNo;
    self.jvmArgsField.autocapitalizationType = UITextAutocapitalizationTypeNone;
    self.jvmArgsField.returnKeyType = UIReturnKeyDone;
    self.jvmArgsField.delegate = self;
    self.jvmArgsField.leftView = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 8, 1)];
    self.jvmArgsField.leftViewMode = UITextFieldViewModeAlways;
    [self.jvmArgsField.heightAnchor constraintEqualToConstant:36].active = YES;
    [ctrl addArrangedSubview:self.jvmArgsField];

    // 3. JIT, Data & Horizon PE / Luros Companion
    UIStackView *tools = makeCardStack();
    [tools addArrangedSubview:DDMakeLabel(@"JIT & Hệ sinh thái", 14, UIFontWeightBold, DDAccentColor())];
    [tools addArrangedSubview:DDMakePillButton(@"Bật JIT qua TrollStore (apple-magnifier)", DDAccentContainer(), DDAccentColor(), self, @selector(enableJITTapped))];
    [tools addArrangedSubview:DDMakePillButton(@"Thử tự JIT (PT_TRACE_ME / no-sandbox)", DDSurfaceHigh(), DDTextPrimary(), self, @selector(selfJITTapped))];
    [tools addArrangedSubview:DDMakePillButton(@"Sao chép đường dẫn dữ liệu", DDSurfaceHigh(), DDTextPrimary(), self, @selector(copyDataDirTapped))];
    self.horizonStatusLabel = DDMakeLabel(
        @"• Luros (1103945342/Luros): dùng Clang Obj-C/C/Swift trên iPhone; chạy `python3 Scripts/setup_luros.py` để tạo `luros-project.json` đúng SDK/Toolchain trên máy.\n"
        @"• Horizon PE (`dev.horizon.pocketedition`): engine Rust thuần (không JVM, không chạy mod Java). Dùng tab Kho -> chia sẻ `.zip` để trao đổi resource pack giữa hai app.",
        11.5, UIFontWeightRegular, DDTextSecondary());
    [tools addArrangedSubview:self.horizonStatusLabel];

    [self updateSettingsLabels];
    [self addTabRootView:scroll];
}

// MARK: - Refreshers

- (void)refreshAll {
    self.installedVersions = DDInstalledVersionIds();
    [self refreshHome];
    [self updateSettingsLabels];
    [self refreshBrowseTab];
    [self reloadLibraryFiles];
    [self refreshLogView];
}

- (void)refreshHome {
    DDProfile *prof = self.activeProfile;
    NSString *ver = [self selectedVersionId];
    NSString *bk = [self selectedBackend];
    BOOL installed = DDIsVersionInstalled(ver);
    BOOL jit = DDJITIsEnabled();
    BOOL launchedOnce = DDJVMHasLaunchedOnce();
    NSInteger avail = DDAvailableMemoryMB();
    NSInteger xmx = (prof.ramMB >= 512) ? prof.ramMB : [NSUserDefaults.standardUserDefaults integerForKey:DDPrefRamMB];
    NSString *presetName = DDPerfPresetDisplayName([NSUserDefaults.standardUserDefaults stringForKey:DDPrefPerfPreset]);

    [self.profileSwitchBtn setTitle:[NSString stringWithFormat:@"%@ ▾", prof.name ?: @"Mặc định"] forState:UIControlStateNormal];

    // Crash banner
    if (self.latestCrash && !self.crashDismissed) {
        self.crashCard.hidden = NO;
        self.crashTitleLabel.text = [NSString stringWithFormat:@"⚠ %@", self.latestCrash.title];
        self.crashBodyLabel.text = self.latestCrash.excerpt.length
            ? [NSString stringWithFormat:@"%@\n\n%@", self.latestCrash.suggestion, self.latestCrash.excerpt]
            : self.latestCrash.suggestion;
        self.crashFixBtn.hidden = (self.latestCrash.fixActionKey == nil);
        if (self.latestCrash.fixActionLabel) {
            [self.crashFixBtn setTitle:self.latestCrash.fixActionLabel forState:UIControlStateNormal];
        }
    } else {
        self.crashCard.hidden = YES;
    }

    NSString *shortVer = [ver hasPrefix:@"fabric-loader-"]
        ? [NSString stringWithFormat:@"MC %@ (Fabric)", DDExtractBaseMinecraftVersion(ver)]
        : [NSString stringWithFormat:@"Minecraft %@", ver];
    self.heroVersionLabel.text = shortVer;
    self.heroLoaderBadge.text = [NSString stringWithFormat:@" %@ ", prof.loaderLabel.uppercaseString];
    self.heroSubLabel.text = [NSString stringWithFormat:@"%@ · %@ · %ld MB · %@",
                              [bk isEqualToString:@"opengl"] ? @"OpenGL (MobileGlues)" : ([bk isEqualToString:@"auto"] ? @"Tự động" : @"Vulkan (MoltenVK)"),
                              presetName, (long)xmx,
                              DDIsUnsandboxed() ? @"TrollStore" : @"Sandboxed"];
    self.heroBadgeLabel.text = installed ? @" ĐÃ CÀI " : @" CHƯA CÀI ";
    self.heroBadgeLabel.backgroundColor = installed ? DDSuccessColor() : DDWarnColor();

    BOOL busyDL = DDDownloader.shared.isInstalling;
    self.primaryPlayBtn.enabled = !busyDL;
    self.secondaryActionBtn.enabled = !busyDL;
    if (launchedOnce) {
        [self.primaryPlayBtn setTitle:@"Mở lại app để chơi" forState:UIControlStateNormal];
        self.primaryPlayBtn.backgroundColor = DDWarnColor();
    } else {
        [self.primaryPlayBtn setTitle:installed ? @"Chơi ngay" : [NSString stringWithFormat:@"Tải %@", DDExtractBaseMinecraftVersion(ver)]
                             forState:UIControlStateNormal];
        self.primaryPlayBtn.backgroundColor = DDAccentColor();
    }

    DDAccount *acct = DDAuthManager.shared.currentAccount;
    if (DDAuthManager.shared.isBusy) {
        self.accountTitleLabel.text = DDAuthManager.shared.statusMessage ?: @"Đang đăng nhập...";
        self.accountActionBtn.enabled = NO;
    } else if (acct) {
        self.accountTitleLabel.text = acct.username;
        self.accountSubLabel.text = [NSString stringWithFormat:@"Microsoft · UUID %@", acct.uuid];
        [self.accountActionBtn setTitle:@"Đăng xuất" forState:UIControlStateNormal];
        self.accountActionBtn.enabled = YES;
    } else {
        self.accountTitleLabel.text = @"Chế độ Demo (Mojang)";
        self.accountSubLabel.text = @"Khởi chạy --demo ngay, hoặc đăng nhập Microsoft";
        [self.accountActionBtn setTitle:@"Đăng nhập" forState:UIControlStateNormal];
        self.accountActionBtn.enabled = YES;
    }

    self.jitValueLabel.text = jit ? @"ĐÃ BẬT" : @"CHƯA BẬT";
    self.jitValueLabel.textColor = jit ? DDSuccessColor() : DDErrorColor();
    self.jitFixBtn.hidden = jit;

    self.ramValueLabel.text = (avail > 0)
        ? [NSString stringWithFormat:@"Còn %ldM / %ldM", (long)avail, (long)DDPhysicalMemoryMB()]
        : [NSString stringWithFormat:@"%ld MB", (long)DDPhysicalMemoryMB()];

    DDPreflightReport *rep = DDRunPreflight(ver, bk);
    self.rtValueLabel.text = rep.canLaunch ? @"Sẵn sàng" : @"Chưa đủ";
    self.rtValueLabel.textColor = rep.canLaunch ? DDSuccessColor() : DDWarnColor();

    for (UIView *v in [self.preflightStack.arrangedSubviews copy]) {
        [self.preflightStack removeArrangedSubview:v];
        [v removeFromSuperview];
    }
    for (DDPreflightCheck *c in rep.checks) {
        NSString *icon = c.passed ? @"✓" : (c.critical ? @"✗" : @"!");
        UIColor *col = c.passed ? DDSuccessColor() : (c.critical ? DDErrorColor() : DDWarnColor());
        UILabel *l = DDMakeLabel([NSString stringWithFormat:@"%@  %@ — %@", icon, c.label, c.detail],
                                 11.5, UIFontWeightMedium, col);
        [self.preflightStack addArrangedSubview:l];
    }
}

- (void)refreshBrowseTab {
    NSInteger mode = self.browseModeSeg.selectedSegmentIndex;
    self.versionsControlsBar.hidden = (mode != 0);
    self.fabricControlsBar.hidden = (mode != 1);
    self.modrinthControlsBar.hidden = (mode != 2);
    self.installedVersions = DDInstalledVersionIds();
    if (mode == 1 && !self.fabricLoadedOnce) {
        self.fabricLoadedOnce = YES;
        [self reloadFabricLoaders];
    }
    if (mode == 2) {
        NSString *base = DDExtractBaseMinecraftVersion([self selectedVersionId]);
        if (self.showingRecommendedMods) {
            self.modrinthStatusLabel.text = [NSString stringWithFormat:@"Gói tối ưu FPS gợi ý cho MC %@ (chạm để cài)", base];
        }
    }
    [self.browseTable reloadData];
}

- (void)refreshLogView {
    if (!self.logTextView) return;
    NSString *text;
    if (self.logSourceSeg.selectedSegmentIndex == 0) {
        text = DDCurrentLogSnapshot();
    } else {
        text = [NSString stringWithContentsOfFile:DDPrevLogPath() encoding:NSUTF8StringEncoding error:nil]
               ?: @"(Chưa có log phiên trước)";
    }
    DDCrashAnalysis *a = DDAnalyzeLogText(text);
    if (a) {
        self.logCrashHint.hidden = NO;
        self.logCrashHint.text = [NSString stringWithFormat:@"Phát hiện: %@ — %@", a.title, a.suggestion];
    } else {
        self.logCrashHint.hidden = YES;
    }
    self.logTextView.text = text;
    if (text.length > 0) {
        if (self.logSourceSeg.selectedSegmentIndex == 0) {
            [self.logTextView scrollRangeToVisible:NSMakeRange(text.length - 1, 1)];
        } else {
            NSRange crashR = [text rangeOfString:@"---- Minecraft Crash Report ----" options:NSBackwardsSearch];
            if (crashR.location != NSNotFound) {
                [self.logTextView scrollRangeToVisible:crashR];
            } else {
                [self.logTextView scrollRangeToVisible:NSMakeRange(text.length - 1, 1)];
            }
        }
    }
}

- (void)updateSettingsLabels {
    NSString *bk = [self selectedBackend];
    NSInteger xmx = ((NSInteger)llroundf(self.ramSlider.value) / 64) * 64;
    NSInteger avail = DDAvailableMemoryMB();
    NSInteger rec = DDRecommendedMaxHeapMBForBackend(bk);
    self.ramSliderLabel.text = [NSString stringWithFormat:@"Heap tối đa (-Xmx): %ld MB (khả dụng: %ldM, gợi ý %@: %ldM)",
                                (long)xmx, (long)avail, [bk isEqualToString:@"opengl"] ? @"GL" : @"VK", (long)rec];
    if ([bk isEqualToString:@"opengl"]) {
        self.backendHintLabel.text = DDHasMobileGluesSupport()
            ? @"MobileGlues + ANGLE Metal sẵn sàng. Hỗ trợ Sodium & Iris Shaders (ANGLE dùng ~1.3 GB off-heap, nên để Heap <= 1152 MB trên XS Max)."
            : @"Chưa có libmobileglues.dylib hoặc ANGLE (libEGL/libGLESv2) trong gói này. Hãy tải bản .tipa full hoặc dùng Vulkan.";
        self.backendHintLabel.textColor = DDHasMobileGluesSupport() ? DDSuccessColor() : DDWarnColor();
    } else {
        self.backendHintLabel.text = @"Vulkan qua MoltenVK 1.4.2 + shaderc v2026.4 — nhanh và tiết kiệm RAM nhất cho vanilla MC 26.3+.";
        self.backendHintLabel.textColor = DDTextSecondary();
    }
    self.rdLabel.text = [NSString stringWithFormat:@"Tầm nhìn: %d chunks", (int)self.rdStepper.value];
    int g = (int)self.guiStepper.value;
    self.guiLabel.text = (g == 0) ? @"Tỷ lệ GUI: Tự động" : [NSString stringWithFormat:@"Tỷ lệ GUI: %dx", g];
    self.sensLabel.text = [NSString stringWithFormat:@"Độ nhạy camera: %.2fx", self.sensSlider.value];
    self.opacityLabel.text = [NSString stringWithFormat:@"Độ rõ nút cảm ứng: %d%%", (int)llroundf(self.opacitySlider.value * 100.0f)];
}

// MARK: - Profile Picker & Management

- (void)openProfilePickerTapped {
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:@"Chọn hồ sơ (Instance)"
                                                                   message:@"Mỗi hồ sơ có mods/saves/options.txt riêng và dùng chung assets/libraries."
                                                            preferredStyle:UIAlertControllerStyleActionSheet];
    DDProfile *active = self.activeProfile;
    for (DDProfile *p in DDProfileManager.shared.profiles) {
        NSString *mark = [p.profileId isEqualToString:active.profileId] ? @"✓ " : @"";
        NSString *title = [NSString stringWithFormat:@"%@%@ (%@ · %@)", mark, p.name, p.loaderLabel, DDExtractBaseMinecraftVersion(p.versionId)];
        [sheet addAction:[UIAlertAction actionWithTitle:title style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
            [DDProfileManager.shared selectProfileWithId:p.profileId];
            self.fabricLoadedOnce = NO;
            [self syncSettingsControlsFromDefaults];
        }]];
    }
    [sheet addAction:[UIAlertAction actionWithTitle:@"+ Tạo hồ sơ mới" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        [self promptCreateProfile];
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"Nhân bản hồ sơ hiện tại" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        [DDProfileManager.shared duplicateProfile:active];
    }]];
    if (!active.isDefault) {
        [sheet addAction:[UIAlertAction actionWithTitle:[NSString stringWithFormat:@"Xóa '%@'", active.name]
                                                  style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
            [DDProfileManager.shared deleteProfileWithId:active.profileId];
        }]];
    }
    [sheet addAction:[UIAlertAction actionWithTitle:@"Hủy" style:UIAlertActionStyleCancel handler:nil]];
    sheet.popoverPresentationController.sourceView = self.profileSwitchBtn;
    sheet.popoverPresentationController.sourceRect = self.profileSwitchBtn.bounds;
    [self presentViewController:sheet animated:YES completion:nil];
}

- (void)promptCreateProfile {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"Tạo hồ sơ mới"
                                                                message:@"Nhập tên hồ sơ (ví dụ: Fabric FPS, Shader, Vanilla)"
                                                         preferredStyle:UIAlertControllerStyleAlert];
    [ac addTextFieldWithConfigurationHandler:^(UITextField *tf) {
        tf.placeholder = @"Tên hồ sơ";
    }];
    [ac addAction:[UIAlertAction actionWithTitle:@"Hủy" style:UIAlertActionStyleCancel handler:nil]];
    [ac addAction:[UIAlertAction actionWithTitle:@"Tạo" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        NSString *name = ac.textFields.firstObject.text ?: @"Hồ sơ mới";
        [DDProfileManager.shared createProfileNamed:name
                                          versionId:[self selectedVersionId]
                                            backend:[self selectedBackend]
                                         perfPreset:[NSUserDefaults.standardUserDefaults stringForKey:DDPrefPerfPreset] ?: @"balanced"];
        [self syncSettingsControlsFromDefaults];
    }]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)syncSettingsControlsFromDefaults {
    NSUserDefaults *ud = NSUserDefaults.standardUserDefaults;
    self.ramSlider.value = (float)[ud integerForKey:DDPrefRamMB];
    NSString *bk = [self selectedBackend];
    self.backendSeg.selectedSegmentIndex = [bk isEqualToString:@"opengl"] ? 1 : ([bk isEqualToString:@"auto"] ? 2 : 0);
    self.rdStepper.value = (double)[ud integerForKey:DDPrefRenderDistance];
    NSString *pr = [ud stringForKey:DDPrefPerfPreset] ?: @"balanced";
    self.presetSeg.selectedSegmentIndex = [pr isEqualToString:@"ultra_fps"] ? 0
        : ([pr isEqualToString:@"quality"] ? 2 : ([pr isEqualToString:@"shader"] ? 3 : 1));
    [self updateSettingsLabels];
}

// MARK: - Actions

- (void)showAlert:(NSString *)title message:(NSString *)msg {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:title message:msg preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)applyCrashFixTapped {
    NSString *key = self.latestCrash.fixActionKey;
    if ([key isEqualToString:@"lower_ram"]) {
        DDApplyPerfPreset(@"ultra_fps", YES);
        [self syncSettingsControlsFromDefaults];
        [self showAlert:@"Đã áp dụng" message:@"Đã chuyển sang preset Siêu mượt và đặt -Xmx về mức an toàn."];
    } else if ([key isEqualToString:@"switch_vulkan"]) {
        [NSUserDefaults.standardUserDefaults setObject:@"vulkan" forKey:DDPrefBackend];
        self.activeProfile.backend = @"vulkan";
        [DDProfileManager.shared save];
        [self syncSettingsControlsFromDefaults];
    } else if ([key isEqualToString:@"switch_opengl"]) {
        [NSUserDefaults.standardUserDefaults setObject:@"opengl" forKey:DDPrefBackend];
        self.activeProfile.backend = @"opengl";
        NSInteger rec = DDRecommendedMaxHeapMBForBackend(@"opengl");
        [NSUserDefaults.standardUserDefaults setInteger:rec forKey:DDPrefRamMB];
        [DDProfileManager.shared save];
        [self syncSettingsControlsFromDefaults];
    } else if ([key isEqualToString:@"clear_mg_cache"]) {
        DDWriteMobileGluesConfig(YES);
        [self showAlert:@"Đã xóa cache" message:@"Đã xóa bộ đệm shader GLSL của MobileGlues."];
    } else if ([key isEqualToString:@"reinstall_version"]) {
        [self installSelectedTapped];
    }
    self.crashDismissed = YES;
    [self refreshHome];
}

- (void)viewPrevLogTapped {
    if (self.logSourceSeg) {
        self.logSourceSeg.selectedSegmentIndex = 1;
    }
    [self selectTab:3];
}

- (void)dismissCrashTapped {
    self.crashDismissed = YES;
    [self refreshHome];
}

- (void)jumpToFabricTapped {
    self.browseModeSeg.selectedSegmentIndex = 1;
    [self selectTab:1];
}

- (void)jumpToModrinthTapped {
    self.browseModeSeg.selectedSegmentIndex = 2;
    self.modrinthTypeSeg.selectedSegmentIndex = 0;
    [self selectTab:1];
}

- (void)quickUltraFpsTapped {
    DDApplyPerfPreset(@"ultra_fps", YES);
    [self syncSettingsControlsFromDefaults];
    [self refreshHome];
    [self showAlert:@"Preset Siêu mượt" message:@"Đã tối ưu options.txt (RD 5, Fast, tắt mây/bóng/mipmap, Vulkan, Heap an toàn cho iPhone XS Max)."];
}

- (void)primaryPlayTapped {
    NSString *ver = [self selectedVersionId];
    if (!DDIsVersionInstalled(ver)) {
        [self installSelectedTapped];
        return;
    }
    if (DDJVMHasLaunchedOnce()) {
        [self showAlert:@"Cần mở lại ứng dụng"
                message:@"OpenJDK chỉ cho phép khởi chạy một lần trong mỗi tiến trình iOS. Hãy vuốt đóng ứng dụng và mở lại."];
        return;
    }
    NSString *bk = [self selectedBackend];
    DDPreflightReport *rep = DDRunPreflight(ver, bk);
    if (!rep.canLaunch) {
        UIAlertController *ac = [UIAlertController
            alertControllerWithTitle:@"Thiếu thành phần bắt buộc"
                             message:[rep.summary stringByAppendingString:@"\n\nBạn vẫn có thể bấm 'Chạy thử' để xem log chi tiết."]
                      preferredStyle:UIAlertControllerStyleAlert];
        [ac addAction:[UIAlertAction actionWithTitle:@"Đóng" style:UIAlertActionStyleCancel handler:nil]];
        if (!DDJITIsEnabled()) {
            [ac addAction:[UIAlertAction actionWithTitle:@"Bật JIT TrollStore" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
                [self enableJITTapped];
            }]];
        }
        [ac addAction:[UIAlertAction actionWithTitle:@"Chạy thử" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
            [self beginLaunch];
        }]];
        [self presentViewController:ac animated:YES completion:nil];
        return;
    }
    [self beginLaunch];
}

- (void)beginLaunch {
    __weak typeof(self) weakSelf = self;
    DDProfile *prof = self.activeProfile;
    [DDAuthManager.shared refreshIfNeededWithCompletion:^(DDAccount *account, NSError *error) {
        if (error) {
            [weakSelf showAlert:@"Lỗi làm mới tài khoản" message:error.localizedDescription];
            return;
        }
        DDAccount *useAcct = account ?: [DDAccount demoAccount];
        [DDProfileManager.shared touchLastPlayed:prof];
        DDGameViewController *gameVC = [[DDGameViewController alloc] initWithVersion:[weakSelf selectedVersionId]
                                                                             gameDir:prof.gameDir
                                                                       overrideRamMB:prof.ramMB
                                                                             backend:[weakSelf selectedBackend]
                                                                             account:useAcct];
        [weakSelf presentViewController:gameVC animated:YES completion:nil];
    }];
}

- (void)installSelectedTapped {
    NSString *base = DDExtractBaseMinecraftVersion([self selectedVersionId]);
    DDVersionEntry *found = nil;
    for (DDVersionEntry *e in self.allVersions) {
        if ([e.versionId isEqualToString:base]) { found = e; break; }
    }
    if (!found) {
        [self showAlert:@"Chưa có manifest" message:[NSString stringWithFormat:@"Không tìm thấy %@ trong danh sách Mojang. Hãy kiểm tra mạng và bấm Làm mới.", base]];
        [self reloadManifest];
        return;
    }
    [self startInstallEntry:found];
}

- (void)showDownloadUI:(BOOL)visible status:(NSString *)status {
    self.dlProgress.hidden = !visible;
    self.dlCancelBtn.hidden = !visible;
    self.dlStatusLabel.hidden = !status.length;
    self.dlStatusLabel.text = status ?: @"";
    [self refreshHome];
}

- (void)startInstallEntry:(DDVersionEntry *)entry {
    self.dlProgress.progress = 0.0f;
    [self showDownloadUI:YES status:[NSString stringWithFormat:@"Đang chuẩn bị tải %@...", entry.versionId]];

    __weak typeof(self) weakSelf = self;
    [DDDownloader.shared installVersion:entry progress:^(float frac, NSString *status) {
        weakSelf.dlProgress.progress = frac;
        weakSelf.dlStatusLabel.text = status;
    } completion:^(NSError *err) {
        [weakSelf showDownloadUI:NO status:err ? err.localizedDescription : [NSString stringWithFormat:@"Hoàn tất %@", entry.versionId]];
        [weakSelf refreshAll];
        if (err && err.code != NSUserCancelledError) {
            [weakSelf showAlert:@"Lỗi tải xuống" message:err.localizedDescription];
        }
    }];
}

- (void)cancelDownloadTapped {
    [DDDownloader.shared cancelCurrentInstall];
}

- (void)accountActionTapped {
    if (DDAuthManager.shared.currentAccount) {
        [DDAuthManager.shared signOut];
        return;
    }
    __weak typeof(self) weakSelf = self;
    [DDAuthManager.shared presentMicrosoftLoginFrom:self completion:^(DDAccount *account, NSError *error) {
        if (error) {
            [weakSelf showAlert:@"Đăng nhập thất bại" message:error.localizedDescription];
        }
        [weakSelf refreshHome];
    }];
}

- (void)enableJITTapped {
    DDOpenTrollStoreJIT();
}

- (void)selfJITTapped {
    NSString *exe = NSBundle.mainBundle.executablePath;
    BOOL ok = DDAttemptSelfJIT(exe.UTF8String);
    [self refreshHome];
    [self showAlert:@"Self-JIT" message:ok ? @"Đã bật JIT thành công!" : @"Không thể tự bật JIT (cần bản --trollstore có no-sandbox). Hãy dùng nút TrollStore JIT."];
}

- (void)copyDataDirTapped {
    UIPasteboard.generalPasteboard.string = DDBaseDataDir();
    [self showAlert:@"Đã sao chép" message:DDBaseDataDir()];
}

// MARK: - Browse (Versions / Fabric / Modrinth)

- (void)browseModeChanged {
    [self.modrinthSearchBar resignFirstResponder];
    [self refreshBrowseTab];
}

- (void)reloadManifest {
    self.versionsInfoLabel.text = @"Đang tải manifest...";
    __weak typeof(self) weakSelf = self;
    [DDDownloader.shared fetchManifestWithCompletion:^(NSArray<DDVersionEntry *> *versions, NSString *latest, NSError *error) {
        if (error) {
            weakSelf.versionsInfoLabel.text = @"Lỗi tải manifest";
            DDLogf(@"[Manifest] %@", error.localizedDescription);
            return;
        }
        weakSelf.allVersions = versions ?: @[];
        weakSelf.versionsInfoLabel.text = [NSString stringWithFormat:@"Mojang (mới nhất: %@)", latest ?: @"?"];
        [weakSelf applyVersionFilter];
    }];
}

- (void)applyVersionFilter {
    BOOL showSnap = self.snapshotSwitch.isOn;
    NSMutableArray<DDVersionEntry *> *arr = [NSMutableArray array];
    for (DDVersionEntry *e in self.allVersions) {
        if ([e.type isEqualToString:@"release"] || (showSnap && [e.type isEqualToString:@"snapshot"])) {
            [arr addObject:e];
        }
        if (arr.count >= 60) break;
    }
    self.filteredVersions = arr;
    [self.browseTable reloadData];
}

- (void)snapshotToggled:(UISwitch *)sw {
    [NSUserDefaults.standardUserDefaults setBool:sw.isOn forKey:DDPrefIncludeSnapshots];
    [self applyVersionFilter];
}

- (void)reloadFabricLoaders {
    NSString *base = DDExtractBaseMinecraftVersion([self selectedVersionId]);
    self.fabricInfoLabel.text = [NSString stringWithFormat:@"Đang tải Fabric Loader cho MC %@...", base];
    __weak typeof(self) weakSelf = self;
    [DDContentManager.shared fetchFabricLoadersForMinecraft:base completion:^(NSArray<DDFabricLoaderEntry *> *loaders, NSError *error) {
        if (error) {
            weakSelf.fabricInfoLabel.text = error.localizedDescription;
            weakSelf.fabricLoaders = @[];
        } else {
            weakSelf.fabricLoaders = loaders ?: @[];
            weakSelf.fabricInfoLabel.text = [NSString stringWithFormat:@"Fabric cho MC %@ (%lu bản) — chạm để cài",
                                             base, (unsigned long)weakSelf.fabricLoaders.count];
        }
        [weakSelf.browseTable reloadData];
    }];
}

- (NSString *)currentModrinthType {
    if (self.modrinthTypeSeg.selectedSegmentIndex == 1) return @"shader";
    if (self.modrinthTypeSeg.selectedSegmentIndex == 2) return @"resourcepack";
    return @"mod";
}

- (void)modrinthFilterChanged {
    NSString *q = [self.modrinthSearchBar.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (!q.length && self.modrinthTypeSeg.selectedSegmentIndex == 0) {
        self.showingRecommendedMods = YES;
        [self refreshBrowseTab];
        return;
    }
    [self runModrinthSearch:q ?: @""];
}

- (void)searchBarSearchButtonClicked:(UISearchBar *)searchBar {
    [searchBar resignFirstResponder];
    [self runModrinthSearch:searchBar.text ?: @""];
}

- (void)searchBar:(UISearchBar *)searchBar textDidChange:(NSString *)searchText {
    if (!searchText.length && self.modrinthTypeSeg.selectedSegmentIndex == 0) {
        self.showingRecommendedMods = YES;
        [self refreshBrowseTab];
    }
}

- (void)runModrinthSearch:(NSString *)query {
    self.showingRecommendedMods = NO;
    NSString *type = [self currentModrinthType];
    NSString *base = DDExtractBaseMinecraftVersion([self selectedVersionId]);
    NSString *loader = [type isEqualToString:@"mod"] ? @"fabric" : nil;
    self.modrinthStatusLabel.text = [NSString stringWithFormat:@"Đang tìm '%@' (%@, MC %@)...", query.length ? query : @"phổ biến", type, base];
    __weak typeof(self) weakSelf = self;
    [DDContentManager.shared searchModrinth:query projectType:type minecraftVersion:base loader:loader
                                 completion:^(NSArray<DDModrinthProject *> *results, NSError *error) {
        if (error) {
            weakSelf.modrinthStatusLabel.text = error.localizedDescription;
            weakSelf.modrinthResults = @[];
        } else {
            weakSelf.modrinthResults = results ?: @[];
            weakSelf.modrinthStatusLabel.text = [NSString stringWithFormat:@"Tìm thấy %lu kết quả cho MC %@ — chạm để cài vào '%@'",
                                                 (unsigned long)weakSelf.modrinthResults.count, base, weakSelf.activeProfile.name];
        }
        [weakSelf.browseTable reloadData];
    }];
}

- (void)installModrinthProject:(DDModrinthProject *)proj {
    NSString *base = DDExtractBaseMinecraftVersion([self selectedVersionId]);
    DDProfile *prof = self.activeProfile;
    self.modrinthStatusLabel.text = [NSString stringWithFormat:@"Đang chuẩn bị cài %@...", proj.title];
    [self selectTab:0];
    self.dlProgress.progress = 0.05f;
    [self showDownloadUI:YES status:[NSString stringWithFormat:@"Đang tìm bản %@ cho MC %@...", proj.title, base]];

    __weak typeof(self) weakSelf = self;
    [DDContentManager.shared installModrinthProject:proj minecraftVersion:base intoGameDir:prof.gameDir
                                           progress:^(NSString *status) {
        weakSelf.dlStatusLabel.text = status;
        weakSelf.modrinthStatusLabel.text = status;
    } completion:^(NSString *installedFile, NSError *err) {
        [weakSelf showDownloadUI:NO status:err ? err.localizedDescription : [NSString stringWithFormat:@"Đã cài %@", installedFile]];
        [weakSelf reloadLibraryFiles];
        if (err) {
            [weakSelf showAlert:@"Không cài được từ Modrinth" message:err.localizedDescription];
        } else {
            NSString *extra = @"";
            if ([proj.projectType isEqualToString:@"shader"] || [proj.slug isEqualToString:@"iris"] || [proj.slug isEqualToString:@"sodium"]) {
                extra = @"\n\nMẹo: Shader/Iris/Sodium cần backend OpenGL (MobileGlues) trong tab Cài đặt.";
            }
            [weakSelf showAlert:@"Cài đặt thành công" message:[NSString stringWithFormat:@"Đã tải %@ vào hồ sơ '%@'.%@", installedFile, prof.name, extra]];
        }
    }];
}

// MARK: - Library & OpenURL Import

- (NSString *)currentLibraryDir {
    NSString *sub = @"mods";
    NSInteger seg = self.librarySeg.selectedSegmentIndex;
    if (seg == 1) sub = @"resourcepacks";
    else if (seg == 2) sub = @"shaderpacks";
    else if (seg == 3) sub = @"saves";
    return [self.activeProfile.gameDir stringByAppendingPathComponent:sub];
}

- (void)reloadLibraryFiles {
    DDEnsureGameDirLayout(self.activeProfile.gameDir);
    self.libraryProfileLabel.text = [NSString stringWithFormat:@"Hồ sơ: %@", self.activeProfile.name ?: @"Mặc định"];
    NSArray<NSString *> *items = [NSFileManager.defaultManager contentsOfDirectoryAtPath:[self currentLibraryDir] error:nil] ?: @[];
    self.libraryFiles = [[items filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(NSString *n, NSDictionary *b) {
        return ![n hasPrefix:@"."];
    }]] sortedArrayUsingSelector:@selector(localizedCaseInsensitiveCompare:)];
    [self.libraryTable reloadData];
}

- (void)importFileTapped {
    if (self.librarySeg.selectedSegmentIndex == 3) {
        [self showAlert:@"Quản lý World" message:@"Các thế giới nằm trong thư mục `saves/` của hồ sơ. Bạn có thể chép thư mục world qua app Tệp (Files) hoặc Filza."];
        return;
    }
    UTType *jarType = [UTType typeWithFilenameExtension:@"jar"] ?: UTTypeData;
    NSArray<UTType *> *types = @[ jarType, UTTypeZIP, UTTypeItem ];
    UIDocumentPickerViewController *picker = [[UIDocumentPickerViewController alloc] initForOpeningContentTypes:types asCopy:YES];
    picker.delegate = self;
    picker.allowsMultipleSelection = YES;
    [self presentViewController:picker animated:YES completion:nil];
}

- (void)documentPicker:(UIDocumentPickerViewController *)controller didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    NSString *dir = [self currentLibraryDir];
    NSFileManager *fm = NSFileManager.defaultManager;
    NSInteger count = 0;
    for (NSURL *u in urls) {
        NSString *name = u.lastPathComponent;
        NSString *ext = name.pathExtension.lowercaseString;
        if (![ext isEqualToString:@"jar"] && ![ext isEqualToString:@"zip"]) continue;
        NSString *dst = [dir stringByAppendingPathComponent:name];
        [fm removeItemAtPath:dst error:nil];
        if ([fm copyItemAtPath:u.path toPath:dst error:nil]) count++;
    }
    DDLogf(@"[Library] Imported %ld file(s) into %@", (long)count, dir);
    [self reloadLibraryFiles];
}

- (void)onImportURLRequested:(NSNotification *)note {
    NSURL *url = note.object;
    if (![url isKindOfClass:[NSURL class]]) return;
    NSString *name = url.lastPathComponent ?: @"file";
    NSString *ext = name.pathExtension.lowercaseString;
    if (![ext isEqualToString:@"jar"] && ![ext isEqualToString:@"zip"]) return;

    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"Nhập tệp vào DroidDirect"
                                                                message:[NSString stringWithFormat:@"Chọn thư mục đích cho '%@' trong hồ sơ '%@':", name, self.activeProfile.name]
                                                         preferredStyle:UIAlertControllerStyleAlert];
    void (^copyTo)(NSString *) = ^(NSString *sub) {
        BOOL scoped = [url startAccessingSecurityScopedResource];
        NSString *dstDir = [self.activeProfile.gameDir stringByAppendingPathComponent:sub];
        [NSFileManager.defaultManager createDirectoryAtPath:dstDir withIntermediateDirectories:YES attributes:nil error:nil];
        NSString *dst = [dstDir stringByAppendingPathComponent:name];
        [NSFileManager.defaultManager removeItemAtPath:dst error:nil];
        BOOL ok = [NSFileManager.defaultManager copyItemAtPath:url.path toPath:dst error:nil];
        if (scoped) [url stopAccessingSecurityScopedResource];
        [self reloadLibraryFiles];
        [self showAlert:ok ? @"Đã nhập tệp" : @"Lỗi nhập tệp"
                message:ok ? [NSString stringWithFormat:@"Đã lưu vào %@/%@", sub, name] : @"Không thể sao chép tệp."];
    };
    [ac addAction:[UIAlertAction actionWithTitle:@"Mods" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) { copyTo(@"mods"); }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"Resource Packs" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) { copyTo(@"resourcepacks"); }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"Shader Packs" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) { copyTo(@"shaderpacks"); }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"Hủy" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)modToggleChanged:(UISwitch *)sw {
    NSInteger row = sw.tag;
    if (row < 0 || row >= (NSInteger)self.libraryFiles.count) return;
    NSString *dir = [self currentLibraryDir];
    NSString *name = self.libraryFiles[row];
    NSString *src = [dir stringByAppendingPathComponent:name];
    NSString *dstName = nil;
    if (sw.isOn && [name hasSuffix:@".disabled"]) {
        dstName = [name substringToIndex:name.length - @".disabled".length];
    } else if (!sw.isOn && [name hasSuffix:@".jar"]) {
        dstName = [name stringByAppendingString:@".disabled"];
    }
    if (dstName.length) {
        NSString *dst = [dir stringByAppendingPathComponent:dstName];
        [NSFileManager.defaultManager moveItemAtPath:src toPath:dst error:nil];
        [self reloadLibraryFiles];
    }
}

// MARK: - Logs

- (void)dumpDiagTapped {
    DDLogf(@"\n%@", DDDiagnosticsSummary());
    self.logSourceSeg.selectedSegmentIndex = 0;
    [self refreshLogView];
}

- (void)probeDylibsTapped {
    self.logSourceSeg.selectedSegmentIndex = 0;
    __weak typeof(self) weakSelf = self;
    DDRunJavaVersionProbe(^(BOOL ok, NSString *summary) {
        [weakSelf refreshLogView];
        [weakSelf showAlert:ok ? @"Tất cả dylib cốt lõi OK" : @"Phát hiện dylib thiếu/lỗi" message:summary];
    });
}

- (void)copyLogTapped {
    UIPasteboard.generalPasteboard.string = self.logTextView.text ?: @"";
    [self showAlert:@"Đã sao chép log" message:@"Nội dung log đã được lưu vào clipboard (token đã được ẩn)."];
}

- (void)shareLogTapped {
    NSString *path = (self.logSourceSeg.selectedSegmentIndex == 0) ? DDLatestLogPath() : DDPrevLogPath();
    id item = [NSFileManager.defaultManager fileExistsAtPath:path] ? [NSURL fileURLWithPath:path] : (self.logTextView.text ?: @"");
    UIActivityViewController *avc = [[UIActivityViewController alloc] initWithActivityItems:@[ item ] applicationActivities:nil];
    avc.popoverPresentationController.sourceView = self.logSourceSeg;
    [self presentViewController:avc animated:YES completion:nil];
}

- (void)clearLogTapped {
    DDClearLogBuffer();
    [self refreshLogView];
}

// MARK: - Settings Handlers

- (void)presetChanged:(UISegmentedControl *)s {
    NSArray<NSString *> *vals = @[ @"ultra_fps", @"balanced", @"quality", @"shader" ];
    DDApplyPerfPreset(vals[s.selectedSegmentIndex], YES);
    [self syncSettingsControlsFromDefaults];
    [self refreshHome];
}

- (void)ramSliderChanged:(UISlider *)s {
    NSInteger val = ((NSInteger)llroundf(s.value) / 64) * 64;
    [NSUserDefaults.standardUserDefaults setInteger:val forKey:DDPrefRamMB];
    [self updateSettingsLabels];
}

- (void)backendChanged:(UISegmentedControl *)s {
    NSArray<NSString *> *vals = @[ @"vulkan", @"opengl", @"auto" ];
    NSString *bk = vals[s.selectedSegmentIndex];
    [NSUserDefaults.standardUserDefaults setObject:bk forKey:DDPrefBackend];
    self.activeProfile.backend = bk;
    [DDProfileManager.shared save];
    [self updateSettingsLabels];
    [self refreshHome];
}

- (void)rdChanged:(UIStepper *)s {
    [NSUserDefaults.standardUserDefaults setInteger:(NSInteger)s.value forKey:DDPrefRenderDistance];
    [self updateSettingsLabels];
}

- (void)guiChanged:(UIStepper *)s {
    [NSUserDefaults.standardUserDefaults setInteger:(NSInteger)s.value forKey:DDPrefGuiScale];
    [self updateSettingsLabels];
}

- (void)mvkFastMathChanged:(UISwitch *)s {
    [NSUserDefaults.standardUserDefaults setBool:s.isOn forKey:DDPrefMvkFastMath];
}

- (void)mgComputeChanged:(UISwitch *)s {
    [NSUserDefaults.standardUserDefaults setBool:s.isOn forKey:DDPrefMgComputeShader];
}

- (void)mgCacheChanged:(UISegmentedControl *)s {
    NSInteger vals[] = { 0, 32, 64, 128 };
    [NSUserDefaults.standardUserDefaults setInteger:vals[s.selectedSegmentIndex] forKey:DDPrefMgCacheMB];
}

- (void)clearMgCacheTapped {
    DDWriteMobileGluesConfig(YES);
    [self showAlert:@"MobileGlues" message:@"Đã xóa bộ đệm GLSL shader. Lần mở OpenGL kế tiếp sẽ biên dịch lại sạch sẽ."];
}

- (void)sensChanged:(UISlider *)s {
    [NSUserDefaults.standardUserDefaults setDouble:s.value forKey:DDPrefTouchSensitivity];
    [self updateSettingsLabels];
}

- (void)opacityChanged:(UISlider *)s {
    [NSUserDefaults.standardUserDefaults setDouble:s.value forKey:DDPrefControlOpacity];
    [self updateSettingsLabels];
}

- (void)settingsHudPresetChanged:(UISegmentedControl *)s {
    NSArray<NSString *> *vals = @[ @"standard", @"minimal", @"gamepad" ];
    [NSUserDefaults.standardUserDefaults setObject:vals[s.selectedSegmentIndex] forKey:DDPrefControlPreset];
}

- (void)hapticsChanged:(UISwitch *)s {
    [NSUserDefaults.standardUserDefaults setBool:s.isOn forKey:DDPrefHapticsEnabled];
}

- (void)awakeChanged:(UISwitch *)s {
    [NSUserDefaults.standardUserDefaults setBool:s.isOn forKey:DDPrefKeepAwake];
    UIApplication.sharedApplication.idleTimerDisabled = s.isOn;
}

- (void)controlsChanged:(UISwitch *)s {
    [NSUserDefaults.standardUserDefaults setBool:s.isOn forKey:DDPrefShowControls];
}

- (void)verboseVkChanged:(UISwitch *)s {
    [NSUserDefaults.standardUserDefaults setBool:s.isOn forKey:DDPrefVerboseVulkan];
}

- (void)themeSwatchTapped:(UIButton *)sender {
    DDThemePalette pal = DDThemeAtIndex(sender.tag);
    DDSetThemeById(@(pal.themeId));
    DDAppDelegate *del = (DDAppDelegate *)UIApplication.sharedApplication.delegate;
    if ([del respondsToSelector:@selector(reloadRootInterface)]) {
        [del reloadRootInterface];
    }
}

- (BOOL)textFieldShouldReturn:(UITextField *)textField {
    [NSUserDefaults.standardUserDefaults setObject:(textField.text ?: @"") forKey:DDPrefJvmArgs];
    [textField resignFirstResponder];
    return YES;
}

- (void)textFieldDidEndEditing:(UITextField *)textField {
    [NSUserDefaults.standardUserDefaults setObject:(textField.text ?: @"") forKey:DDPrefJvmArgs];
}

// MARK: - TableView DataSource / Delegate

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tv {
    if (tv == self.browseTable && self.browseModeSeg.selectedSegmentIndex == 0) {
        return self.installedVersions.count > 0 ? 2 : 1;
    }
    return 1;
}

- (NSString *)tableView:(UITableView *)tv titleForHeaderInSection:(NSInteger)section {
    if (tv == self.browseTable && self.browseModeSeg.selectedSegmentIndex == 0 && self.installedVersions.count > 0) {
        return (section == 0) ? @"Đã cài đặt (Vanilla & Fabric)" : @"Tải từ Mojang";
    }
    return nil;
}

- (NSInteger)tableView:(UITableView *)tv numberOfRowsInSection:(NSInteger)section {
    if (tv == self.browseTable) {
        NSInteger mode = self.browseModeSeg.selectedSegmentIndex;
        if (mode == 0) {
            if (self.installedVersions.count > 0 && section == 0) return (NSInteger)self.installedVersions.count;
            return (NSInteger)self.filteredVersions.count;
        }
        if (mode == 1) return (NSInteger)self.fabricLoaders.count;
        if (self.showingRecommendedMods) return (NSInteger)DDContentManager.shared.recommendedPerformancePacks.count;
        return (NSInteger)self.modrinthResults.count;
    }
    return (NSInteger)self.libraryFiles.count;
}

- (UITableViewCell *)tableView:(UITableView *)tv cellForRowAtIndexPath:(NSIndexPath *)ip {
    UITableViewCell *cell = [tv dequeueReusableCellWithIdentifier:@"cell"];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"cell"];
        cell.backgroundColor = UIColor.clearColor;
        cell.textLabel.textColor = DDTextPrimary();
        cell.detailTextLabel.textColor = DDTextSecondary();
        cell.detailTextLabel.numberOfLines = 2;
        UIView *sel = [[UIView alloc] init];
        sel.backgroundColor = DDSurfaceMid();
        cell.selectedBackgroundView = sel;
    }
    cell.accessoryView = nil;
    cell.accessoryType = UITableViewCellAccessoryNone;
    cell.imageView.image = nil;
    cell.textLabel.textColor = DDTextPrimary();
    cell.detailTextLabel.textColor = DDTextSecondary();
    cell.tintColor = DDAccentColor();

    if (tv == self.browseTable) {
        NSInteger mode = self.browseModeSeg.selectedSegmentIndex;
        if (mode == 0) {
            if (self.installedVersions.count > 0 && ip.section == 0) {
                NSString *vid = self.installedVersions[ip.row];
                BOOL isSel = [vid isEqualToString:[self selectedVersionId]];
                cell.textLabel.text = vid;
                cell.textLabel.textColor = isSel ? DDAccentColor() : DDTextPrimary();
                cell.detailTextLabel.text = [vid hasPrefix:@"fabric-loader-"] ? @"Fabric Loader · Đã cài" : @"Vanilla · Đã cài";
                cell.accessoryType = isSel ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
            } else {
                DDVersionEntry *e = self.filteredVersions[ip.row];
                BOOL isSel = [e.versionId isEqualToString:[self selectedVersionId]];
                BOOL isInst = DDIsVersionInstalled(e.versionId);
                cell.textLabel.text = [NSString stringWithFormat:@"%@%@", e.versionId, isSel ? @"  ●" : @""];
                cell.textLabel.textColor = isSel ? DDAccentColor() : DDTextPrimary();
                NSString *date = e.releaseTime.length >= 10 ? [e.releaseTime substringToIndex:10] : @"";
                cell.detailTextLabel.text = [NSString stringWithFormat:@"%@ · %@ · %@", e.type, date, isInst ? @"Đã cài" : @"Chưa cài"];
                cell.accessoryType = isSel ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
            }
        } else if (mode == 1) {
            DDFabricLoaderEntry *f = self.fabricLoaders[ip.row];
            cell.textLabel.text = [NSString stringWithFormat:@"Fabric Loader %@", f.version];
            cell.detailTextLabel.text = f.stable ? @"Ổn định (khuyến nghị)" : @"Beta / Thử nghiệm";
            cell.detailTextLabel.textColor = f.stable ? DDSuccessColor() : DDWarnColor();
            cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        } else if (self.showingRecommendedMods) {
            NSDictionary *d = DDContentManager.shared.recommendedPerformancePacks[ip.row];
            cell.textLabel.text = d[@"title"];
            cell.detailTextLabel.text = d[@"desc"];
            cell.imageView.image = [UIImage systemImageNamed:@"bolt.fill"];
            cell.imageView.tintColor = DDAccentColor();
            cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        } else {
            DDModrinthProject *p = self.modrinthResults[ip.row];
            cell.textLabel.text = [NSString stringWithFormat:@"%@  (%@ ↓)", p.title, DDFormatDownloads(p.downloads)];
            cell.detailTextLabel.text = p.summary;
            cell.imageView.image = [UIImage systemImageNamed:@"shippingbox"];
            cell.imageView.tintColor = DDTextSecondary();
            cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
            if (p.iconURL.length) {
                [DDContentManager.shared loadIconForURL:p.iconURL completion:^(UIImage *img) {
                    UITableViewCell *live = [tv cellForRowAtIndexPath:ip];
                    if (live && img) {
                        live.imageView.image = img;
                        [live setNeedsLayout];
                    }
                }];
            }
        }
        return cell;
    }

    // Library table
    NSString *name = self.libraryFiles[ip.row];
    NSString *full = [[self currentLibraryDir] stringByAppendingPathComponent:name];
    NSInteger seg = self.librarySeg.selectedSegmentIndex;
    if (seg == 3) {
        cell.textLabel.text = name;
        cell.detailTextLabel.text = [NSString stringWithFormat:@"World · %@", DDFormatBytes(DDDirectorySizeBytes(full))];
        cell.imageView.image = [UIImage systemImageNamed:@"globe.asia.australia.fill"];
    } else {
        NSDictionary *attrs = [NSFileManager.defaultManager attributesOfItemAtPath:full error:nil];
        BOOL disabled = [name hasSuffix:@".disabled"];
        cell.textLabel.text = disabled ? [name substringToIndex:name.length - @".disabled".length] : name;
        cell.textLabel.textColor = disabled ? DDTextSecondary() : DDTextPrimary();
        cell.detailTextLabel.text = disabled ? @"Đã tắt (.disabled)" : DDFormatBytes(attrs.fileSize);
        if (seg == 0 && ([name hasSuffix:@".jar"] || disabled)) {
            UISwitch *sw = [[UISwitch alloc] init];
            sw.tag = ip.row;
            sw.on = !disabled;
            sw.onTintColor = DDAccentColor();
            [sw addTarget:self action:@selector(modToggleChanged:) forControlEvents:UIControlEventValueChanged];
            cell.accessoryView = sw;
        }
    }
    return cell;
}

- (void)tableView:(UITableView *)tv didSelectRowAtIndexPath:(NSIndexPath *)ip {
    [tv deselectRowAtIndexPath:ip animated:YES];
    if (tv == self.browseTable) {
        NSInteger mode = self.browseModeSeg.selectedSegmentIndex;
        if (mode == 0) {
            NSString *chosen = nil;
            if (self.installedVersions.count > 0 && ip.section == 0) {
                chosen = self.installedVersions[ip.row];
            } else {
                chosen = self.filteredVersions[ip.row].versionId;
            }
            if (chosen.length) {
                self.activeProfile.versionId = chosen;
                [NSUserDefaults.standardUserDefaults setObject:chosen forKey:DDPrefSelectedVersion];
                [DDProfileManager.shared save];
                self.fabricLoadedOnce = NO;
                [self refreshHome];
                [self selectTab:0];
            }
        } else if (mode == 1) {
            DDFabricLoaderEntry *f = self.fabricLoaders[ip.row];
            NSString *base = DDExtractBaseMinecraftVersion([self selectedVersionId]);
            [self selectTab:0];
            self.dlProgress.progress = 0.05f;
            [self showDownloadUI:YES status:[NSString stringWithFormat:@"Đang cài Fabric %@ cho MC %@...", f.version, base]];
            __weak typeof(self) weakSelf = self;
            [DDContentManager.shared installFabricForMinecraft:base loaderVersion:f.version progress:^(float frac, NSString *status) {
                weakSelf.dlProgress.progress = frac;
                weakSelf.dlStatusLabel.text = status;
            } completion:^(NSString *installedId, NSError *err) {
                if (err || !installedId.length) {
                    [weakSelf showDownloadUI:NO status:err.localizedDescription ?: @"Lỗi cài Fabric"];
                    [weakSelf showAlert:@"Không cài được Fabric" message:err.localizedDescription ?: @"Lỗi không xác định."];
                    return;
                }
                weakSelf.activeProfile.versionId = installedId;
                [NSUserDefaults.standardUserDefaults setObject:installedId forKey:DDPrefSelectedVersion];
                [DDProfileManager.shared save];
                [weakSelf showDownloadUI:NO status:[NSString stringWithFormat:@"Đã cài xong %@", installedId]];
                [weakSelf refreshAll];
                [weakSelf showAlert:@"Đã cài Fabric" message:[NSString stringWithFormat:@"Đã chuyển hồ sơ '%@' sang %@.", weakSelf.activeProfile.name, installedId]];
            }];
        } else if (self.showingRecommendedMods) {
            NSDictionary *d = DDContentManager.shared.recommendedPerformancePacks[ip.row];
            DDModrinthProject *p = [[DDModrinthProject alloc] init];
            p.slug = d[@"slug"];
            p.title = d[@"title"];
            p.projectType = d[@"type"];
            [self installModrinthProject:p];
        } else {
            [self installModrinthProject:self.modrinthResults[ip.row]];
        }
        return;
    }

    // Tap library resource/shader to share (handy for exporting to Horizon PE or friends).
    if (self.librarySeg.selectedSegmentIndex == 1 || self.librarySeg.selectedSegmentIndex == 2) {
        NSString *full = [[self currentLibraryDir] stringByAppendingPathComponent:self.libraryFiles[ip.row]];
        UIActivityViewController *avc = [[UIActivityViewController alloc] initWithActivityItems:@[ [NSURL fileURLWithPath:full] ] applicationActivities:nil];
        UITableViewCell *cell = [tv cellForRowAtIndexPath:ip];
        avc.popoverPresentationController.sourceView = cell ?: tv;
        [self presentViewController:avc animated:YES completion:nil];
    }
}

- (BOOL)tableView:(UITableView *)tv canEditRowAtIndexPath:(NSIndexPath *)ip {
    return tv == self.libraryTable;
}

- (void)tableView:(UITableView *)tv commitEditingStyle:(UITableViewCellEditingStyle)style forRowAtIndexPath:(NSIndexPath *)ip {
    if (tv == self.libraryTable && style == UITableViewCellEditingStyleDelete) {
        NSString *name = self.libraryFiles[ip.row];
        NSString *full = [[self currentLibraryDir] stringByAppendingPathComponent:name];
        [NSFileManager.defaultManager removeItemAtPath:full error:nil];
        [self reloadLibraryFiles];
    }
}

@end

// MARK: - App Delegate

@implementation DDAppDelegate

- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)launchOptions {
    DDApplyDefaultPrefs();
    (void)DDProfileManager.shared;
    self.window = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    self.window.backgroundColor = DDBgColor();
    self.window.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    self.window.rootViewController = [[DDRootViewController alloc] init];
    [self.window makeKeyAndVisible];
    return YES;
}

// Always implement application:openURL:options: so returning from TrollStore JIT helpers
// (or opening a .jar/.zip from Files/Safari/Filza) never aborts the process.
- (BOOL)application:(UIApplication *)app openURL:(NSURL *)url options:(NSDictionary<UIApplicationOpenURLOptionsKey, id> *)options {
    if (!url) return NO;
    DDLogf(@"[App] openURL: %@", url.absoluteString);
    if (url.isFileURL) {
        NSString *ext = url.pathExtension.lowercaseString;
        if ([ext isEqualToString:@"jar"] || [ext isEqualToString:@"zip"]) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(250 * NSEC_PER_MSEC)),
                           dispatch_get_main_queue(), ^{
                [NSNotificationCenter.defaultCenter postNotificationName:DDImportFileRequestedNotification object:url];
            });
            return YES;
        }
    }
    [NSNotificationCenter.defaultCenter postNotificationName:DDJITStatusChangedNotification object:@(DDJITIsEnabled())];
    return YES;
}

- (void)applicationDidBecomeActive:(UIApplication *)application {
    [NSNotificationCenter.defaultCenter postNotificationName:DDJITStatusChangedNotification object:@(DDJITIsEnabled())];
}

- (void)applicationDidReceiveMemoryWarning:(UIApplication *)application {
    DDTrimMemoryCaches(DDJVMIsRunning());
}

- (void)reloadRootInterface {
    if (!self.window) return;
    NSInteger prevTab = 0;
    if ([self.window.rootViewController isKindOfClass:[DDRootViewController class]]) {
        prevTab = ((DDRootViewController *)self.window.rootViewController).selectedTab;
    }
    DDRootViewController *next = [[DDRootViewController alloc] init];
    [next loadViewIfNeeded];
    [next selectTab:prevTab];
    self.window.backgroundColor = DDBgColor();
    [UIView transitionWithView:self.window
                      duration:0.22
                       options:UIViewAnimationOptionTransitionCrossDissolve
                    animations:^{
        self.window.rootViewController = next;
    } completion:nil];
}

- (UIInterfaceOrientationMask)application:(UIApplication *)application supportedInterfaceOrientationsForWindow:(UIWindow *)window {
    UIViewController *presented = window.rootViewController.presentedViewController;
    if ([presented isKindOfClass:[DDGameViewController class]]) {
        return UIInterfaceOrientationMaskLandscape;
    }
    return UIInterfaceOrientationMaskAllButUpsideDown;
}

@end
