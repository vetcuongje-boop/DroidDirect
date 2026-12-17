#import "dd_common.h"

#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import <QuartzCore/QuartzCore.h>
#include <math.h>

// MARK: - Preference & Notification Constants

NSString *const DDPrefSelectedVersion  = @"dd.selectedVersion";
NSString *const DDPrefRamMB            = @"dd.ramMB";
NSString *const DDPrefBackend          = @"dd.backend";
NSString *const DDPrefRenderDistance   = @"dd.renderDistance";
NSString *const DDPrefGuiScale         = @"dd.guiScale";
NSString *const DDPrefJvmArgs          = @"dd.jvmArgs";
NSString *const DDPrefKeepAwake        = @"dd.keepAwake";
NSString *const DDPrefTouchSensitivity = @"dd.touchSensitivity";
NSString *const DDPrefShowControls     = @"dd.showControls";
NSString *const DDPrefAccentTheme      = @"dd.accentTheme";
NSString *const DDPrefIncludeSnapshots = @"dd.includeSnapshots";
NSString *const DDPrefVerboseVulkan    = @"dd.verboseVulkan";

NSString *const DDLogUpdatedNotification       = @"DDLogUpdatedNotification";
NSString *const DDGameDidExitNotification      = @"DDGameDidExitNotification";
NSString *const DDJITStatusChangedNotification = @"DDJITStatusChangedNotification";
NSString *const DDAuthChangedNotification      = @"DDAuthChangedNotification";

// MARK: - Zalith 2-Inspired Material 3 Dark Palette

static BOOL DDIsCyanTheme(void) {
    return [[NSUserDefaults.standardUserDefaults stringForKey:DDPrefAccentTheme] isEqualToString:@"cyan"];
}

UIColor *DDBgColor(void)          { return DDIsCyanTheme() ? DDColorHex(0x101416, 1.0) : DDColorHex(0x101410, 1.0); }
UIColor *DDSurfaceLow(void)       { return DDIsCyanTheme() ? DDColorHex(0x181C1F, 1.0) : DDColorHex(0x181D18, 1.0); }
UIColor *DDSurfaceMid(void)       { return DDIsCyanTheme() ? DDColorHex(0x1E2327, 1.0) : DDColorHex(0x1E241E, 1.0); }
UIColor *DDSurfaceHigh(void)      { return DDIsCyanTheme() ? DDColorHex(0x272D32, 1.0) : DDColorHex(0x272F27, 1.0); }
UIColor *DDAccentColor(void)      { return DDIsCyanTheme() ? DDColorHex(0x73D2FB, 1.0) : DDColorHex(0x8ED88E, 1.0); }
UIColor *DDAccentContainer(void)  { return DDIsCyanTheme() ? DDColorHex(0x004D65, 1.0) : DDColorHex(0x005219, 1.0); }
UIColor *DDOnAccentColor(void)    { return DDIsCyanTheme() ? DDColorHex(0x002635, 1.0) : DDColorHex(0x00390F, 1.0); }
UIColor *DDTextPrimary(void)      { return DDColorHex(0xE2E5E1, 1.0); }
UIColor *DDTextSecondary(void)    { return DDColorHex(0xA4ACA3, 1.0); }
UIColor *DDOutlineColor(void)     { return DDColorHex(0x3D463D, 0.85); }
UIColor *DDWarnColor(void)        { return DDColorHex(0xF5C26B, 1.0); }
UIColor *DDErrorColor(void)       { return DDColorHex(0xF28B82, 1.0); }
UIColor *DDSuccessColor(void)     { return DDColorHex(0x8ED88E, 1.0); }

static void DDApplyDefaultPrefs(void) {
    NSUserDefaults *ud = NSUserDefaults.standardUserDefaults;
    [ud registerDefaults:@{
        DDPrefSelectedVersion: @DD_DEFAULT_MC,
        DDPrefRamMB: @(DDRecommendedMaxHeapMB()),
        DDPrefBackend: @"vulkan",
        DDPrefRenderDistance: @(6),
        DDPrefGuiScale: @(0),
        DDPrefJvmArgs: @"",
        DDPrefKeepAwake: @YES,
        DDPrefTouchSensitivity: @(1.0),
        DDPrefShowControls: @YES,
        DDPrefAccentTheme: @"emerald",
        DDPrefIncludeSnapshots: @NO,
        DDPrefVerboseVulkan: @NO,
    }];
    UIApplication.sharedApplication.idleTimerDisabled = [ud boolForKey:DDPrefKeepAwake];
}

static NSString *DDFormatBytes(unsigned long long bytes) {
    if (bytes >= (1024ULL * 1024ULL)) return [NSString stringWithFormat:@"%.1f MB", bytes / (1024.0 * 1024.0)];
    if (bytes >= 1024ULL) return [NSString stringWithFormat:@"%.0f KB", bytes / 1024.0];
    return [NSString stringWithFormat:@"%llu B", bytes];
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
    b.titleLabel.font = [UIFont systemFontOfSize:13.5 weight:UIFontWeightSemibold];
    b.contentEdgeInsets = UIEdgeInsetsMake(9, 14, 9, 14);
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

// MARK: - Root Launcher Controller

@interface DDRootViewController : UIViewController <UITableViewDataSource, UITableViewDelegate, UIDocumentPickerDelegate, UITextFieldDelegate>
@property (nonatomic, assign) NSInteger selectedTab;
@property (nonatomic, strong) UIView *navContainer;
@property (nonatomic, strong) UIStackView *navStack;
@property (nonatomic, strong) NSMutableArray<UIButton *> *navButtons;
@property (nonatomic, strong) UIView *contentHost;
@property (nonatomic, strong) NSMutableArray<UIView *> *tabViews;
@property (nonatomic, strong) NSArray<NSLayoutConstraint *> *activeLayoutConstraints;
@property (nonatomic, assign) BOOL usingRailLayout;

// Home tab
@property (nonatomic, strong) UILabel *heroVersionLabel;
@property (nonatomic, strong) UILabel *heroSubLabel;
@property (nonatomic, strong) UILabel *heroBadgeLabel;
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

// Versions tab
@property (nonatomic, strong) NSArray<DDVersionEntry *> *allVersions;
@property (nonatomic, strong) NSArray<DDVersionEntry *> *filteredVersions;
@property (nonatomic, strong) UITableView *versionsTable;
@property (nonatomic, strong) UISwitch *snapshotSwitch;
@property (nonatomic, strong) UILabel *versionsInfoLabel;

// Library tab
@property (nonatomic, strong) UISegmentedControl *librarySeg;
@property (nonatomic, strong) UITableView *libraryTable;
@property (nonatomic, strong) NSArray<NSString *> *libraryFiles;

// Logs tab
@property (nonatomic, strong) UISegmentedControl *logSourceSeg;
@property (nonatomic, strong) UITextView *logTextView;

// Settings tab
@property (nonatomic, strong) UILabel *ramSliderLabel;
@property (nonatomic, strong) UISlider *ramSlider;
@property (nonatomic, strong) UISegmentedControl *backendSeg;
@property (nonatomic, strong) UILabel *rdLabel;
@property (nonatomic, strong) UIStepper *rdStepper;
@property (nonatomic, strong) UILabel *guiLabel;
@property (nonatomic, strong) UIStepper *guiStepper;
@property (nonatomic, strong) UILabel *sensLabel;
@property (nonatomic, strong) UISlider *sensSlider;
@property (nonatomic, strong) UISwitch *awakeSwitch;
@property (nonatomic, strong) UISwitch *controlsSwitch;
@property (nonatomic, strong) UISwitch *verboseVkSwitch;
@property (nonatomic, strong) UISegmentedControl *themeSeg;
@property (nonatomic, strong) UITextField *jvmArgsField;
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
    self.allVersions = @[];
    self.filteredVersions = @[];
    self.libraryFiles = @[];

    [self buildChrome];
    [self buildHomeTab];
    [self buildVersionsTab];
    [self buildLibraryTab];
    [self buildLogsTab];
    [self buildSettingsTab];
    [self selectTab:0];
    [self updateResponsiveLayout];

    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(refreshAll)
                                               name:DDJITStatusChangedNotification object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(refreshAll)
                                               name:DDAuthChangedNotification object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(refreshLogView)
                                               name:DDLogUpdatedNotification object:nil];

    [self refreshAll];
    [self reloadManifest];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    [self updateResponsiveLayout];
}

- (NSString *)selectedVersionId {
    return [NSUserDefaults.standardUserDefaults stringForKey:DDPrefSelectedVersion] ?: @DD_DEFAULT_MC;
}

- (NSString *)selectedBackend {
    return [NSUserDefaults.standardUserDefaults stringForKey:DDPrefBackend] ?: @"vulkan";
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
        @[ @"Bản", @"square.stack.3d.up.fill" ],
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
            cfg.contentInsets = NSDirectionalEdgeInsetsMake(6, 4, 6, 4);
            cfg.titleTextAttributesTransformer = ^NSDictionary<NSAttributedStringKey, id> *(NSDictionary<NSAttributedStringKey, id> *inAttr) {
                NSMutableDictionary *m = [inAttr mutableCopy];
                m[NSFontAttributeName] = [UIFont systemFontOfSize:10.5 weight:UIFontWeightSemibold];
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
            [self.navContainer.widthAnchor constraintEqualToConstant:78],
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
    else if (idx == 2) [self reloadLibraryFiles];
    else if (idx == 3) [self refreshLogView];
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
        [col.bottomAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.bottomAnchor constant:-20],
        [col.widthAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.widthAnchor constant:-32],
    ]];

    // Header
    UILabel *brand = DDMakeLabel(@"DroidDirect Native", 22, UIFontWeightBold, DDTextPrimary());
    UILabel *tag = DDMakeLabel([NSString stringWithFormat:@"v%s (%s) · iOS Native · Java 25 · SDL3 · Vulkan/MoltenVK",
                                DD_APP_VERSION, DD_APP_BUILD], 12, UIFontWeightMedium, DDTextSecondary());
    [col addArrangedSubview:brand];
    [col addArrangedSubview:tag];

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
    self.heroVersionLabel = DDMakeLabel(@"Minecraft 26.3", 20, UIFontWeightBold, DDTextPrimary());
    self.heroBadgeLabel = DDMakeLabel(@" CHƯA CÀI ", 11, UIFontWeightBold, DDOnAccentColor());
    self.heroBadgeLabel.backgroundColor = DDWarnColor();
    self.heroBadgeLabel.layer.cornerRadius = 8;
    self.heroBadgeLabel.clipsToBounds = YES;
    [self.heroBadgeLabel setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [heroTop addArrangedSubview:self.heroVersionLabel];
    [heroTop addArrangedSubview:self.heroBadgeLabel];
    [heroStack addArrangedSubview:heroTop];

    self.heroSubLabel = DDMakeLabel(@"", 12.5, UIFontWeightRegular, DDTextSecondary());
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
    self.accountTitleLabel = DDMakeLabel(@"Chế độ Demo (Mojang)", 14.5, UIFontWeightSemibold, DDTextPrimary());
    self.accountSubLabel = DDMakeLabel(@"Đăng nhập Microsoft để chơi đầy đủ (yêu cầu tài khoản sở hữu game)", 11.5, UIFontWeightRegular, DDTextSecondary());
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
        [s addArrangedSubview:DDMakeLabel(title, 11, UIFontWeightSemibold, DDTextSecondary())];
        UILabel *v = DDMakeLabel(@"--", 13, UIFontWeightBold, DDTextPrimary());
        [s addArrangedSubview:v];
        if (valOut) *valOut = v;
        if (btnOut) {
            UIButton *b = DDMakePillButton(@"Bật JIT", DDAccentContainer(), DDAccentColor(), self, @selector(enableJITTapped));
            b.titleLabel.font = [UIFont systemFontOfSize:11 weight:UIFontWeightBold];
            b.contentEdgeInsets = UIEdgeInsetsMake(5, 8, 5, 8);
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

// MARK: - Tab 1: Versions

- (void)buildVersionsTab {
    UIView *wrap = [[UIView alloc] init];
    UIStackView *top = [[UIStackView alloc] init];
    top.axis = UILayoutConstraintAxisHorizontal;
    top.spacing = 8;
    top.alignment = UIStackViewAlignmentCenter;
    top.translatesAutoresizingMaskIntoConstraints = NO;
    [wrap addSubview:top];

    self.versionsInfoLabel = DDMakeLabel(@"Phiên bản Minecraft", 17, UIFontWeightBold, DDTextPrimary());
    UILabel *snapLbl = DDMakeLabel(@"Snapshot", 12, UIFontWeightMedium, DDTextSecondary());
    [snapLbl setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    self.snapshotSwitch = [[UISwitch alloc] init];
    self.snapshotSwitch.onTintColor = DDAccentColor();
    self.snapshotSwitch.on = [NSUserDefaults.standardUserDefaults boolForKey:DDPrefIncludeSnapshots];
    [self.snapshotSwitch addTarget:self action:@selector(snapshotToggled:) forControlEvents:UIControlEventValueChanged];
    UIButton *refBtn = DDMakePillButton(@"Làm mới", DDSurfaceHigh(), DDTextPrimary(), self, @selector(reloadManifest));
    [refBtn setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];

    [top addArrangedSubview:self.versionsInfoLabel];
    [top addArrangedSubview:snapLbl];
    [top addArrangedSubview:self.snapshotSwitch];
    [top addArrangedSubview:refBtn];

    self.versionsTable = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain];
    self.versionsTable.translatesAutoresizingMaskIntoConstraints = NO;
    self.versionsTable.backgroundColor = UIColor.clearColor;
    self.versionsTable.separatorColor = DDOutlineColor();
    self.versionsTable.dataSource = self;
    self.versionsTable.delegate = self;
    [wrap addSubview:self.versionsTable];

    [NSLayoutConstraint activateConstraints:@[
        [top.leadingAnchor constraintEqualToAnchor:wrap.leadingAnchor constant:16],
        [top.trailingAnchor constraintEqualToAnchor:wrap.trailingAnchor constant:-16],
        [top.topAnchor constraintEqualToAnchor:wrap.topAnchor constant:12],
        [self.versionsTable.leadingAnchor constraintEqualToAnchor:wrap.leadingAnchor],
        [self.versionsTable.trailingAnchor constraintEqualToAnchor:wrap.trailingAnchor],
        [self.versionsTable.topAnchor constraintEqualToAnchor:top.bottomAnchor constant:10],
        [self.versionsTable.bottomAnchor constraintEqualToAnchor:wrap.bottomAnchor],
    ]];
    [self addTabRootView:wrap];
}

// MARK: - Tab 2: Library (Mods / Resource Packs / Shader Packs)

- (void)buildLibraryTab {
    UIView *wrap = [[UIView alloc] init];
    UIStackView *top = [[UIStackView alloc] init];
    top.axis = UILayoutConstraintAxisHorizontal;
    top.spacing = 8;
    top.alignment = UIStackViewAlignmentCenter;
    top.translatesAutoresizingMaskIntoConstraints = NO;
    [wrap addSubview:top];

    self.librarySeg = [[UISegmentedControl alloc] initWithItems:@[ @"Mods", @"Resources", @"Shaders" ]];
    self.librarySeg.selectedSegmentIndex = 0;
    [self.librarySeg addTarget:self action:@selector(reloadLibraryFiles) forControlEvents:UIControlEventValueChanged];
    UIButton *impBtn = DDMakePillButton(@"+ Nhập .jar/.zip", DDAccentColor(), DDOnAccentColor(), self, @selector(importFileTapped));
    [impBtn setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [top addArrangedSubview:self.librarySeg];
    [top addArrangedSubview:impBtn];

    self.libraryTable = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain];
    self.libraryTable.translatesAutoresizingMaskIntoConstraints = NO;
    self.libraryTable.backgroundColor = UIColor.clearColor;
    self.libraryTable.separatorColor = DDOutlineColor();
    self.libraryTable.dataSource = self;
    self.libraryTable.delegate = self;
    [wrap addSubview:self.libraryTable];

    [NSLayoutConstraint activateConstraints:@[
        [top.leadingAnchor constraintEqualToAnchor:wrap.leadingAnchor constant:16],
        [top.trailingAnchor constraintEqualToAnchor:wrap.trailingAnchor constant:-16],
        [top.topAnchor constraintEqualToAnchor:wrap.topAnchor constant:12],
        [self.libraryTable.leadingAnchor constraintEqualToAnchor:wrap.leadingAnchor],
        [self.libraryTable.trailingAnchor constraintEqualToAnchor:wrap.trailingAnchor],
        [self.libraryTable.topAnchor constraintEqualToAnchor:top.bottomAnchor constant:10],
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
    UIButton *diagBtn = DDMakePillButton(@"Chẩn đoán", DDSurfaceHigh(), DDTextPrimary(), self, @selector(dumpDiagTapped));
    UIButton *probeBtn = DDMakePillButton(@"Test dylib", DDAccentContainer(), DDAccentColor(), self, @selector(probeDylibsTapped));
    UIButton *copyBtn = DDMakePillButton(@"Chép", DDSurfaceHigh(), DDTextPrimary(), self, @selector(copyLogTapped));
    UIButton *clrBtn = DDMakePillButton(@"Xóa", DDSurfaceHigh(), DDErrorColor(), self, @selector(clearLogTapped));
    [btnRow addArrangedSubview:diagBtn];
    [btnRow addArrangedSubview:probeBtn];
    [btnRow addArrangedSubview:copyBtn];
    [btnRow addArrangedSubview:clrBtn];
    [top addArrangedSubview:btnRow];

    self.logTextView = [[UITextView alloc] init];
    self.logTextView.translatesAutoresizingMaskIntoConstraints = NO;
    self.logTextView.backgroundColor = DDSurfaceLow();
    self.logTextView.textColor = [UIColor colorWithWhite:0.90 alpha:1.0];
    self.logTextView.font = [UIFont monospacedSystemFontOfSize:11 weight:UIFontWeightRegular];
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
        [self.logTextView.topAnchor constraintEqualToAnchor:top.bottomAnchor constant:10],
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
        [col.bottomAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.bottomAnchor constant:-24],
        [col.widthAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.widthAnchor constant:-32],
    ]];

    NSUserDefaults *ud = NSUserDefaults.standardUserDefaults;
    [col addArrangedSubview:DDMakeLabel(@"Cài đặt", 20, UIFontWeightBold, DDTextPrimary())];

    // Memory & backend card
    UIView *perf = DDMakeCard(14);
    UIStackView *ps = [[UIStackView alloc] init];
    ps.axis = UILayoutConstraintAxisVertical;
    ps.spacing = 10;
    ps.translatesAutoresizingMaskIntoConstraints = NO;
    [perf addSubview:ps];
    [NSLayoutConstraint activateConstraints:@[
        [ps.leadingAnchor constraintEqualToAnchor:perf.leadingAnchor constant:14],
        [ps.trailingAnchor constraintEqualToAnchor:perf.trailingAnchor constant:-14],
        [ps.topAnchor constraintEqualToAnchor:perf.topAnchor constant:12],
        [ps.bottomAnchor constraintEqualToAnchor:perf.bottomAnchor constant:-12],
    ]];

    self.ramSliderLabel = DDMakeLabel(@"Heap tối đa (-Xmx)", 13.5, UIFontWeightSemibold, DDTextPrimary());
    self.ramSlider = [[UISlider alloc] init];
    self.ramSlider.minimumValue = 512;
    NSInteger maxCap = MAX(1536, MIN(3584, DDPhysicalMemoryMB() - 1024));
    self.ramSlider.maximumValue = (float)maxCap;
    self.ramSlider.value = (float)[ud integerForKey:DDPrefRamMB];
    self.ramSlider.minimumTrackTintColor = DDAccentColor();
    [self.ramSlider addTarget:self action:@selector(ramSliderChanged:) forControlEvents:UIControlEventValueChanged];
    [ps addArrangedSubview:self.ramSliderLabel];
    [ps addArrangedSubview:self.ramSlider];

    [ps addArrangedSubview:DDMakeLabel(@"Backend đồ họa (Minecraft 26.3)", 13, UIFontWeightSemibold, DDTextPrimary())];
    self.backendSeg = [[UISegmentedControl alloc] initWithItems:@[ @"Vulkan", @"OpenGL", @"Tự động" ]];
    NSString *bk = [ud stringForKey:DDPrefBackend] ?: @"vulkan";
    self.backendSeg.selectedSegmentIndex = [bk isEqualToString:@"opengl"] ? 1 : ([bk isEqualToString:@"auto"] ? 2 : 0);
    [self.backendSeg addTarget:self action:@selector(backendChanged:) forControlEvents:UIControlEventValueChanged];
    [ps addArrangedSubview:self.backendSeg];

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
    UILabel *rdL = nil, *guiL = nil;
    UIStepper *rdS = nil, *guiS = nil;
    [ps addArrangedSubview:stepperRow(@"Tầm nhìn (chunks)", 2, 16, [ud integerForKey:DDPrefRenderDistance], &rdL, &rdS, @selector(rdChanged:))];
    [ps addArrangedSubview:stepperRow(@"Tỷ lệ GUI (0 = Tự động)", 0, 4, [ud integerForKey:DDPrefGuiScale], &guiL, &guiS, @selector(guiChanged:))];
    self.rdLabel = rdL; self.rdStepper = rdS;
    self.guiLabel = guiL; self.guiStepper = guiS;
    [col addArrangedSubview:perf];

    // Controls & appearance card
    UIView *ctrl = DDMakeCard(14);
    UIStackView *cs = [[UIStackView alloc] init];
    cs.axis = UILayoutConstraintAxisVertical;
    cs.spacing = 10;
    cs.translatesAutoresizingMaskIntoConstraints = NO;
    [ctrl addSubview:cs];
    [NSLayoutConstraint activateConstraints:@[
        [cs.leadingAnchor constraintEqualToAnchor:ctrl.leadingAnchor constant:14],
        [cs.trailingAnchor constraintEqualToAnchor:ctrl.trailingAnchor constant:-14],
        [cs.topAnchor constraintEqualToAnchor:ctrl.topAnchor constant:12],
        [cs.bottomAnchor constraintEqualToAnchor:ctrl.bottomAnchor constant:-12],
    ]];

    self.sensLabel = DDMakeLabel(@"Độ nhạy camera", 13, UIFontWeightSemibold, DDTextPrimary());
    self.sensSlider = [[UISlider alloc] init];
    self.sensSlider.minimumValue = 0.4f;
    self.sensSlider.maximumValue = 2.5f;
    self.sensSlider.value = (float)[ud doubleForKey:DDPrefTouchSensitivity];
    self.sensSlider.minimumTrackTintColor = DDAccentColor();
    [self.sensSlider addTarget:self action:@selector(sensChanged:) forControlEvents:UIControlEventValueChanged];
    [cs addArrangedSubview:self.sensLabel];
    [cs addArrangedSubview:self.sensSlider];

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
    UISwitch *aw = nil, *ct = nil, *vv = nil;
    [cs addArrangedSubview:switchRow(@"Giữ màn hình luôn sáng", [ud boolForKey:DDPrefKeepAwake], &aw, @selector(awakeChanged:))];
    [cs addArrangedSubview:switchRow(@"Hiện nút cảm ứng mặc định", [ud boolForKey:DDPrefShowControls], &ct, @selector(controlsChanged:))];
    [cs addArrangedSubview:switchRow(@"Log MoltenVK chi tiết", [ud boolForKey:DDPrefVerboseVulkan], &vv, @selector(verboseVkChanged:))];
    self.awakeSwitch = aw; self.controlsSwitch = ct; self.verboseVkSwitch = vv;

    [cs addArrangedSubview:DDMakeLabel(@"Màu nhấn giao diện (cần mở lại app)", 13, UIFontWeightSemibold, DDTextPrimary())];
    self.themeSeg = [[UISegmentedControl alloc] initWithItems:@[ @"Ngọc lục bảo (Zalith)", @"Xanh băng" ]];
    self.themeSeg.selectedSegmentIndex = DDIsCyanTheme() ? 1 : 0;
    [self.themeSeg addTarget:self action:@selector(themeChanged:) forControlEvents:UIControlEventValueChanged];
    [cs addArrangedSubview:self.themeSeg];

    [cs addArrangedSubview:DDMakeLabel(@"Tham số JVM tùy chọn", 13, UIFontWeightSemibold, DDTextPrimary())];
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
    [cs addArrangedSubview:self.jvmArgsField];
    [col addArrangedSubview:ctrl];

    // Tools & JIT card
    UIView *tools = DDMakeCard(14);
    UIStackView *ts = [[UIStackView alloc] init];
    ts.axis = UILayoutConstraintAxisVertical;
    ts.spacing = 8;
    ts.translatesAutoresizingMaskIntoConstraints = NO;
    [tools addSubview:ts];
    [NSLayoutConstraint activateConstraints:@[
        [ts.leadingAnchor constraintEqualToAnchor:tools.leadingAnchor constant:14],
        [ts.trailingAnchor constraintEqualToAnchor:tools.trailingAnchor constant:-14],
        [ts.topAnchor constraintEqualToAnchor:tools.topAnchor constant:12],
        [ts.bottomAnchor constraintEqualToAnchor:tools.bottomAnchor constant:-12],
    ]];
    [ts addArrangedSubview:DDMakeLabel(@"JIT & Thư mục dữ liệu", 13.5, UIFontWeightBold, DDTextPrimary())];
    [ts addArrangedSubview:DDMakePillButton(@"Bật JIT qua TrollStore (apple-magnifier)", DDAccentContainer(), DDAccentColor(), self, @selector(enableJITTapped))];
    [ts addArrangedSubview:DDMakePillButton(@"Thử tự JIT (PT_TRACE_ME / no-sandbox)", DDSurfaceHigh(), DDTextPrimary(), self, @selector(selfJITTapped))];
    [ts addArrangedSubview:DDMakePillButton(@"Sao chép đường dẫn dữ liệu", DDSurfaceHigh(), DDTextPrimary(), self, @selector(copyDataDirTapped))];
    [col addArrangedSubview:tools];

    [self updateSettingsLabels];
    [self addTabRootView:scroll];
}

// MARK: - Refreshers

- (void)refreshAll {
    [self refreshHome];
    [self updateSettingsLabels];
    [self.versionsTable reloadData];
    [self reloadLibraryFiles];
    [self refreshLogView];
}

- (void)refreshHome {
    NSString *ver = [self selectedVersionId];
    NSString *bk = [self selectedBackend];
    BOOL installed = DDIsVersionInstalled(ver);
    BOOL jit = DDJITIsEnabled();
    NSInteger avail = DDAvailableMemoryMB();
    NSInteger xmx = [NSUserDefaults.standardUserDefaults integerForKey:DDPrefRamMB];

    self.heroVersionLabel.text = [NSString stringWithFormat:@"Minecraft %@", ver];
    self.heroSubLabel.text = [NSString stringWithFormat:@"Backend: %@ · Heap: %ld MB · Chế độ: %@",
                              bk.uppercaseString, (long)xmx,
                              DDIsUnsandboxed() ? @"TrollStore (unsandboxed)" : @"Sandboxed"];
    self.heroBadgeLabel.text = installed ? @" ĐÃ CÀI " : @" CHƯA CÀI ";
    self.heroBadgeLabel.backgroundColor = installed ? DDSuccessColor() : DDWarnColor();

    BOOL busyDL = DDDownloader.shared.isInstalling;
    self.primaryPlayBtn.enabled = !busyDL;
    self.secondaryActionBtn.enabled = !busyDL;
    [self.primaryPlayBtn setTitle:installed ? @"Chơi ngay" : [NSString stringWithFormat:@"Tải %@", ver]
                         forState:UIControlStateNormal];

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
        self.accountSubLabel.text = @"Khởi chạy --demo để kiểm tra game ngay, hoặc đăng nhập Microsoft";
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

- (void)refreshLogView {
    if (!self.logTextView) return;
    NSString *text;
    if (self.logSourceSeg.selectedSegmentIndex == 0) {
        text = DDCurrentLogSnapshot();
    } else {
        text = [NSString stringWithContentsOfFile:DDPrevLogPath() encoding:NSUTF8StringEncoding error:nil]
               ?: @"(Chưa có log phiên trước)";
    }
    self.logTextView.text = text;
    if (text.length > 0 && self.logSourceSeg.selectedSegmentIndex == 0) {
        [self.logTextView scrollRangeToVisible:NSMakeRange(text.length - 1, 1)];
    }
}

- (void)updateSettingsLabels {
    NSInteger xmx = ((NSInteger)llroundf(self.ramSlider.value) / 64) * 64;
    NSInteger avail = DDAvailableMemoryMB();
    self.ramSliderLabel.text = [NSString stringWithFormat:@"Heap tối đa (-Xmx): %ld MB (khả dụng: %ld MB, gợi ý: %ld MB)",
                                (long)xmx, (long)avail, (long)DDRecommendedMaxHeapMB()];
    self.rdLabel.text = [NSString stringWithFormat:@"Tầm nhìn: %d chunks", (int)self.rdStepper.value];
    int g = (int)self.guiStepper.value;
    self.guiLabel.text = (g == 0) ? @"Tỷ lệ GUI: Tự động" : [NSString stringWithFormat:@"Tỷ lệ GUI: %dx", g];
    self.sensLabel.text = [NSString stringWithFormat:@"Độ nhạy camera: %.2fx", self.sensSlider.value];
}

// MARK: - Actions

- (void)showAlert:(NSString *)title message:(NSString *)msg {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:title message:msg preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)primaryPlayTapped {
    NSString *ver = [self selectedVersionId];
    if (!DDIsVersionInstalled(ver)) {
        [self installSelectedTapped];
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
    if (DDJVMHasLaunchedOnce()) {
        [self showAlert:@"Cần mở lại ứng dụng"
                message:@"OpenJDK chỉ cho phép khởi chạy một lần trong mỗi tiến trình iOS. Hãy vuốt đóng ứng dụng và mở lại."];
        return;
    }
    __weak typeof(self) weakSelf = self;
    [DDAuthManager.shared refreshIfNeededWithCompletion:^(DDAccount *account, NSError *error) {
        if (error) {
            [weakSelf showAlert:@"Lỗi làm mới tài khoản" message:error.localizedDescription];
            return;
        }
        DDAccount *useAcct = account ?: [DDAccount demoAccount];
        DDGameViewController *gameVC = [[DDGameViewController alloc] initWithVersion:[weakSelf selectedVersionId]
                                                                             backend:[weakSelf selectedBackend]
                                                                             account:useAcct];
        [weakSelf presentViewController:gameVC animated:YES completion:nil];
    }];
}

- (void)installSelectedTapped {
    NSString *ver = [self selectedVersionId];
    DDVersionEntry *found = nil;
    for (DDVersionEntry *e in self.allVersions) {
        if ([e.versionId isEqualToString:ver]) { found = e; break; }
    }
    if (!found) {
        [self showAlert:@"Chưa có manifest" message:[NSString stringWithFormat:@"Không tìm thấy %@ trong danh sách Mojang. Hãy kiểm tra mạng và bấm Làm mới.", ver]];
        [self reloadManifest];
        return;
    }
    [self startInstallEntry:found];
}

- (void)startInstallEntry:(DDVersionEntry *)entry {
    self.dlProgress.hidden = NO;
    self.dlProgress.progress = 0.0f;
    self.dlStatusLabel.hidden = NO;
    self.dlStatusLabel.text = @"Đang chuẩn bị tải...";
    self.dlCancelBtn.hidden = NO;
    [self refreshHome];

    __weak typeof(self) weakSelf = self;
    [DDDownloader.shared installVersion:entry progress:^(float frac, NSString *status) {
        weakSelf.dlProgress.progress = frac;
        weakSelf.dlStatusLabel.text = status;
    } completion:^(NSError *err) {
        weakSelf.dlProgress.hidden = YES;
        weakSelf.dlCancelBtn.hidden = YES;
        weakSelf.dlStatusLabel.text = err ? err.localizedDescription : [NSString stringWithFormat:@"Hoàn tất %@", entry.versionId];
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
    [self.versionsTable reloadData];
}

- (void)snapshotToggled:(UISwitch *)sw {
    [NSUserDefaults.standardUserDefaults setBool:sw.isOn forKey:DDPrefIncludeSnapshots];
    [self applyVersionFilter];
}

- (NSString *)currentLibraryDir {
    NSString *sub = @"mods";
    if (self.librarySeg.selectedSegmentIndex == 1) sub = @"resourcepacks";
    else if (self.librarySeg.selectedSegmentIndex == 2) sub = @"shaderpacks";
    return [DDMinecraftDir() stringByAppendingPathComponent:sub];
}

- (void)reloadLibraryFiles {
    DDEnsureDirectories();
    NSArray<NSString *> *items = [NSFileManager.defaultManager contentsOfDirectoryAtPath:[self currentLibraryDir] error:nil] ?: @[];
    self.libraryFiles = [[items filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(NSString *n, NSDictionary *b) {
        return ![n hasPrefix:@"."];
    }]] sortedArrayUsingSelector:@selector(localizedCaseInsensitiveCompare:)];
    [self.libraryTable reloadData];
}

- (void)importFileTapped {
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
        [weakSelf showAlert:ok ? @"Tất cả dylib OK" : @"Phát hiện dylib thiếu/lỗi" message:summary];
    });
}

- (void)copyLogTapped {
    UIPasteboard.generalPasteboard.string = self.logTextView.text ?: @"";
    [self showAlert:@"Đã sao chép log" message:@"Nội dung log đã được lưu vào clipboard (token đã được ẩn)."];
}

- (void)clearLogTapped {
    DDClearLogBuffer();
    [self refreshLogView];
}

- (void)ramSliderChanged:(UISlider *)s {
    NSInteger val = ((NSInteger)llroundf(s.value) / 64) * 64;
    [NSUserDefaults.standardUserDefaults setInteger:val forKey:DDPrefRamMB];
    [self updateSettingsLabels];
}

- (void)backendChanged:(UISegmentedControl *)s {
    NSArray<NSString *> *vals = @[ @"vulkan", @"opengl", @"auto" ];
    [NSUserDefaults.standardUserDefaults setObject:vals[s.selectedSegmentIndex] forKey:DDPrefBackend];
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

- (void)sensChanged:(UISlider *)s {
    [NSUserDefaults.standardUserDefaults setDouble:s.value forKey:DDPrefTouchSensitivity];
    [self updateSettingsLabels];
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

- (void)themeChanged:(UISegmentedControl *)s {
    [NSUserDefaults.standardUserDefaults setObject:(s.selectedSegmentIndex == 1 ? @"cyan" : @"emerald") forKey:DDPrefAccentTheme];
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

- (NSInteger)tableView:(UITableView *)tv numberOfRowsInSection:(NSInteger)section {
    return (tv == self.versionsTable) ? (NSInteger)self.filteredVersions.count : (NSInteger)self.libraryFiles.count;
}

- (UITableViewCell *)tableView:(UITableView *)tv cellForRowAtIndexPath:(NSIndexPath *)ip {
    UITableViewCell *cell = [tv dequeueReusableCellWithIdentifier:@"cell"];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"cell"];
        cell.backgroundColor = UIColor.clearColor;
        cell.textLabel.textColor = DDTextPrimary();
        cell.detailTextLabel.textColor = DDTextSecondary();
        UIView *sel = [[UIView alloc] init];
        sel.backgroundColor = DDSurfaceMid();
        cell.selectedBackgroundView = sel;
    }
    if (tv == self.versionsTable) {
        DDVersionEntry *e = self.filteredVersions[ip.row];
        BOOL isSel = [e.versionId isEqualToString:[self selectedVersionId]];
        BOOL isInst = DDIsVersionInstalled(e.versionId);
        cell.textLabel.text = [NSString stringWithFormat:@"%@%@", e.versionId, isSel ? @"  ●" : @""];
        cell.textLabel.textColor = isSel ? DDAccentColor() : DDTextPrimary();
        NSString *date = e.releaseTime.length >= 10 ? [e.releaseTime substringToIndex:10] : @"";
        cell.detailTextLabel.text = [NSString stringWithFormat:@"%@ · %@ · %@", e.type, date, isInst ? @"Đã cài" : @"Chưa cài"];
        cell.accessoryType = isSel ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
        cell.tintColor = DDAccentColor();
    } else {
        NSString *name = self.libraryFiles[ip.row];
        NSString *full = [[self currentLibraryDir] stringByAppendingPathComponent:name];
        NSDictionary *attrs = [NSFileManager.defaultManager attributesOfItemAtPath:full error:nil];
        cell.textLabel.text = name;
        cell.detailTextLabel.text = DDFormatBytes(attrs.fileSize);
        cell.accessoryType = UITableViewCellAccessoryNone;
    }
    return cell;
}

- (void)tableView:(UITableView *)tv didSelectRowAtIndexPath:(NSIndexPath *)ip {
    [tv deselectRowAtIndexPath:ip animated:YES];
    if (tv == self.versionsTable) {
        DDVersionEntry *e = self.filteredVersions[ip.row];
        [NSUserDefaults.standardUserDefaults setObject:e.versionId forKey:DDPrefSelectedVersion];
        [self.versionsTable reloadData];
        [self refreshHome];
        [self selectTab:0];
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
    self.window = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    self.window.backgroundColor = DDBgColor();
    self.window.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    self.window.rootViewController = [[DDRootViewController alloc] init];
    [self.window makeKeyAndVisible];
    return YES;
}

- (void)applicationDidBecomeActive:(UIApplication *)application {
    [NSNotificationCenter.defaultCenter postNotificationName:DDJITStatusChangedNotification object:@(DDJITIsEnabled())];
}

- (UIInterfaceOrientationMask)application:(UIApplication *)application supportedInterfaceOrientationsForWindow:(UIWindow *)window {
    UIViewController *presented = window.rootViewController.presentedViewController;
    if ([presented isKindOfClass:[DDGameViewController class]]) {
        return UIInterfaceOrientationMaskLandscape;
    }
    return UIInterfaceOrientationMaskAllButUpsideDown;
}

@end
