#import "dd_common.h"

#import <GameController/GameController.h>
#import <QuartzCore/QuartzCore.h>
#include <math.h>

@interface DDPassthroughView : UIView
@end
@implementation DDPassthroughView
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    UIView *v = [super hitTest:point withEvent:event];
    return (v == self) ? nil : v;
}
@end

@interface DDKeyInputField : UITextField
@property (nonatomic, copy) void (^onBackspace)(void);
@end
@implementation DDKeyInputField
- (void)deleteBackward {
    [super deleteBackward];
    if (self.onBackspace) self.onBackspace();
}
@end

// Translucent touch pad button supporting press/release, toggle mode, haptics, and edit mode.
@interface DDVirtualButton : UIControl
@property (nonatomic, copy) NSString *labelText;
@property (nonatomic, assign) int scancode;     // >0 for keyboard HID scancode
@property (nonatomic, assign) int mouseButton;  // 1=left, 2=middle, 3=right
@property (nonatomic, assign) BOOL toggleMode;
@property (nonatomic, assign) BOOL toggledOn;
@property (nonatomic, assign) BOOL isSecondary;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, copy, nullable) void (^onTap)(void);
@property (nonatomic, copy, nullable) void (^onHaptic)(void);
@end

@implementation DDVirtualButton

- (instancetype)initWithTitle:(NSString *)title scancode:(int)scancode mouseButton:(int)mouseButton {
    self = [super initWithFrame:CGRectZero];
    if (self) {
        _labelText = [title copy];
        _scancode = scancode;
        _mouseButton = mouseButton;
        self.backgroundColor = [UIColor colorWithWhite:0.08 alpha:0.52];
        self.layer.cornerRadius = 12;
        self.layer.borderWidth = 1.0;
        self.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.24].CGColor;
        self.clipsToBounds = YES;

        _titleLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _titleLabel.text = title;
        _titleLabel.textColor = [UIColor colorWithWhite:0.96 alpha:0.94];
        _titleLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightSemibold];
        _titleLabel.textAlignment = NSTextAlignmentCenter;
        _titleLabel.adjustsFontSizeToFitWidth = YES;
        _titleLabel.minimumScaleFactor = 0.7;
        _titleLabel.userInteractionEnabled = NO;
        _titleLabel.translatesAutoresizingMaskIntoConstraints = NO;
        [self addSubview:_titleLabel];
        [NSLayoutConstraint activateConstraints:@[
            [_titleLabel.leadingAnchor constraintEqualToAnchor:self.leadingAnchor constant:4],
            [_titleLabel.trailingAnchor constraintEqualToAnchor:self.trailingAnchor constant:-4],
            [_titleLabel.topAnchor constraintEqualToAnchor:self.topAnchor constant:2],
            [_titleLabel.bottomAnchor constraintEqualToAnchor:self.bottomAnchor constant:-2],
        ]];
    }
    return self;
}

- (void)refreshVisual:(BOOL)active {
    if (active) {
        self.backgroundColor = [DDAccentColor() colorWithAlphaComponent:0.58];
        self.layer.borderColor = DDAccentColor().CGColor;
    } else {
        self.backgroundColor = [UIColor colorWithWhite:0.08 alpha:0.52];
        self.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.24].CGColor;
    }
}

- (void)emitDown:(BOOL)down {
    if (self.scancode > 0) {
        DDSDLSendKey(self.scancode, down ? 1 : 0);
    } else if (self.mouseButton > 0) {
        DDSDLSendMouseButton(self.mouseButton, down);
    }
}

- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    if (self.onHaptic) self.onHaptic();
    if (self.onTap) {
        [self refreshVisual:YES];
        return;
    }
    if (self.toggleMode) {
        self.toggledOn = !self.toggledOn;
        [self refreshVisual:self.toggledOn];
        [self emitDown:self.toggledOn];
        return;
    }
    [self refreshVisual:YES];
    [self emitDown:YES];
}

- (void)touchesEnded:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    if (self.onTap) {
        [self refreshVisual:NO];
        self.onTap();
        return;
    }
    if (self.toggleMode) return;
    [self refreshVisual:NO];
    [self emitDown:NO];
}

- (void)touchesCancelled:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    if (self.onTap) {
        [self refreshVisual:NO];
        return;
    }
    if (self.toggleMode) return;
    [self refreshVisual:NO];
    [self emitDown:NO];
}

@end

// Full-screen touch surface forwarding drags/taps beneath the virtual control buttons.
@interface DDTouchSurfaceView : UIView
@property (nonatomic, assign) CGFloat sensitivity;
@property (nonatomic, copy, nullable) void (^onLongPressStart)(void);
@end

@implementation DDTouchSurfaceView {
    UITouch *_activeTouch;
    CGPoint _startPt;
    CGPoint _lastPt;
    NSTimeInterval _startTime;
    BOOL _movedFar;
    BOOL _holdingMine;
    BOOL _startedGrabbed;
    uint64_t _touchToken;
}

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.multipleTouchEnabled = YES;
        self.backgroundColor = UIColor.clearColor;
        _sensitivity = 1.0;
    }
    return self;
}

- (CGPoint)normalized:(CGPoint)pt {
    CGSize sz = self.bounds.size;
    if (sz.width <= 0 || sz.height <= 0) return CGPointZero;
    return CGPointMake(pt.x / sz.width, pt.y / sz.height);
}

- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    if (_activeTouch) return;
    UITouch *t = touches.anyObject;
    if (!t) return;
    _activeTouch = t;
    _startPt = [t locationInView:self];
    _lastPt = _startPt;
    _startTime = t.timestamp;
    _movedFar = NO;
    _holdingMine = NO;
    _startedGrabbed = DDSDLIsMouseGrabbed();
    uint64_t token = ++_touchToken;

    if (!_startedGrabbed) {
        CGPoint n = [self normalized:_startPt];
        DDSDLSendCursorAbsolute(n.x, n.y);
        DDSDLSendMouseButton(1, YES);
    } else {
        __weak typeof(self) weakSelf = self;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(380 * NSEC_PER_MSEC)),
                       dispatch_get_main_queue(), ^{
            __strong typeof(weakSelf) s = weakSelf;
            if (!s || s->_touchToken != token || !s->_activeTouch || s->_movedFar || !s->_startedGrabbed) return;
            s->_holdingMine = YES;
            if (s.onLongPressStart) s.onLongPressStart();
            DDSDLSendMouseButton(1, YES);
        });
    }
}

- (void)touchesMoved:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    if (!_activeTouch || ![touches containsObject:_activeTouch]) return;
    CGPoint pt = [_activeTouch locationInView:self];
    CGFloat dx = pt.x - _lastPt.x;
    CGFloat dy = pt.y - _lastPt.y;
    _lastPt = pt;
    if (hypot(pt.x - _startPt.x, pt.y - _startPt.y) > 12.0) {
        _movedFar = YES;
    }
    if (!_startedGrabbed) {
        CGPoint n = [self normalized:pt];
        DDSDLSendCursorAbsolute(n.x, n.y);
    } else {
        CGFloat scale = MAX(0.3, MIN(3.5, self.sensitivity)) * 2.1;
        DDSDLSendCursorDelta(dx * scale, dy * scale);
    }
}

- (void)finishTouch:(NSSet<UITouch *> *)touches cancelled:(BOOL)cancelled {
    if (!_activeTouch || ![touches containsObject:_activeTouch]) return;
    CGPoint pt = [_activeTouch locationInView:self];
    NSTimeInterval elapsed = _activeTouch.timestamp - _startTime;
    _activeTouch = nil;
    _touchToken++;

    if (!_startedGrabbed) {
        CGPoint n = [self normalized:pt];
        DDSDLSendCursorAbsolute(n.x, n.y);
        DDSDLSendMouseButton(1, NO);
    } else if (_holdingMine) {
        _holdingMine = NO;
        DDSDLSendMouseButton(1, NO);
    } else if (!cancelled && !_movedFar && elapsed < 0.30) {
        DDSDLSendMouseButton(3, YES);
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(50 * NSEC_PER_MSEC)),
                       dispatch_get_main_queue(), ^{
            DDSDLSendMouseButton(3, NO);
        });
    }
}

- (void)touchesEnded:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    [self finishTouch:touches cancelled:NO];
}

- (void)touchesCancelled:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    [self finishTouch:touches cancelled:YES];
}

@end

// MARK: - DDGameViewController

@interface DDGameViewController () <UITextFieldDelegate>
@property (nonatomic, copy) NSString *versionId;
@property (nonatomic, copy) NSString *gameDir;
@property (nonatomic, assign) NSInteger overrideRamMB;
@property (nonatomic, copy) NSString *backend;
@property (nonatomic, strong) DDAccount *account;
@property (nonatomic, strong) UIView *surfaceHost;
@property (nonatomic, strong) DDTouchSurfaceView *touchSurface;
@property (nonatomic, strong) UIView *controlsContainer;
@property (nonatomic, strong) UIView *dpadGroup;
@property (nonatomic, strong) UIView *rpadGroup;
@property (nonatomic, strong) UIView *hotbarGroup;
@property (nonatomic, strong) NSMutableArray<DDVirtualButton *> *allPadButtons;
@property (nonatomic, strong) NSMutableArray<UIPanGestureRecognizer *> *editPanGestures;
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSArray<NSNumber *> *> *hudOffsets;
@property (nonatomic, strong) UIView *editBanner;
@property (nonatomic, strong) UIView *pauseMenu;
@property (nonatomic, strong) UIView *bootOverlay;
@property (nonatomic, strong) UILabel *bootTitle;
@property (nonatomic, strong) UILabel *bootStatus;
@property (nonatomic, strong) UITextView *bootLogView;
@property (nonatomic, strong) UIButton *bootCloseBtn;
@property (nonatomic, strong) UIView *logDrawer;
@property (nonatomic, strong) UITextView *logDrawerText;
@property (nonatomic, strong) UILabel *ramPill;
@property (nonatomic, strong) DDKeyInputField *kbField;
@property (nonatomic, strong) UIImpactFeedbackGenerator *hapticGen;
@property (nonatomic, strong) NSTimer *pollTimer;
@property (nonatomic, strong) CADisplayLink *gamepadLink;
@property (nonatomic, weak) UIView *adoptedSDLView;
@property (nonatomic, weak) GCController *activeGamepad;
@property (nonatomic, assign) BOOL launchStarted;
@property (nonatomic, assign) BOOL controlsVisible;
@property (nonatomic, assign) BOOL editingHUD;
@property (nonatomic, assign) BOOL hapticsEnabled;
@property (nonatomic, assign) CGFloat controlOpacity;
@property (nonatomic, assign) CGFloat controlScale;
@property (nonatomic, copy) NSString *controlPreset;
@property (nonatomic, assign) NSInteger pollTicks;
@property (nonatomic, assign) BOOL gpW, gpA, gpS, gpD, gpSneak;
@property (nonatomic, assign) BOOL gpAtk, gpUse;
@end

@implementation DDGameViewController

- (instancetype)initWithVersion:(NSString *)versionId
                        gameDir:(NSString *)gameDir
                  overrideRamMB:(NSInteger)overrideRamMB
                        backend:(NSString *)backend
                        account:(DDAccount *)account {
    self = [super initWithNibName:nil bundle:nil];
    if (self) {
        _versionId = [versionId copy];
        _gameDir = [gameDir.length ? gameDir : DDActiveGameDir() copy];
        _overrideRamMB = overrideRamMB;
        _backend = [backend copy];
        _account = account ?: [DDAccount demoAccount];
        NSUserDefaults *ud = NSUserDefaults.standardUserDefaults;
        _controlsVisible = ([ud objectForKey:DDPrefShowControls] == nil) ? YES : [ud boolForKey:DDPrefShowControls];
        _hapticsEnabled = ([ud objectForKey:DDPrefHapticsEnabled] == nil) ? YES : [ud boolForKey:DDPrefHapticsEnabled];
        double op = [ud doubleForKey:DDPrefControlOpacity];
        _controlOpacity = (op >= 0.2 && op <= 1.0) ? op : 0.85;
        double sc = [ud doubleForKey:DDPrefControlScale];
        _controlScale = (sc >= 0.7 && sc <= 1.4) ? sc : 1.0;
        _controlPreset = [ud stringForKey:DDPrefControlPreset] ?: @"standard";
        NSDictionary *saved = [ud dictionaryForKey:DDPrefHudLayoutOffsets];
        _hudOffsets = saved ? [saved mutableCopy] : [NSMutableDictionary dictionary];
        _allPadButtons = [NSMutableArray array];
        _editPanGestures = [NSMutableArray array];
        self.modalPresentationStyle = UIModalPresentationFullScreen;
    }
    return self;
}

- (void)dealloc {
    [_pollTimer invalidate];
    [_gamepadLink invalidate];
    [NSNotificationCenter.defaultCenter removeObserver:self];
}

- (UIInterfaceOrientationMask)supportedInterfaceOrientations {
    return UIInterfaceOrientationMaskLandscape;
}

- (BOOL)prefersStatusBarHidden {
    return YES;
}

- (BOOL)prefersHomeIndicatorAutoHidden {
    return YES;
}

- (UIRectEdge)preferredScreenEdgesDeferringSystemGestures {
    return UIRectEdgeAll;
}

- (void)triggerHaptic {
    if (!self.hapticsEnabled) return;
    if (!self.hapticGen) {
        self.hapticGen = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight];
    }
    [self.hapticGen impactOccurredWithIntensity:0.55];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = UIColor.blackColor;

    // 1. Host surface for SDL_uikitviewcontroller's view (100% native scale for MC 26.3).
    self.surfaceHost = [[UIView alloc] initWithFrame:self.view.bounds];
    self.surfaceHost.backgroundColor = UIColor.blackColor;
    self.surfaceHost.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self.view addSubview:self.surfaceHost];

    // 2. Touch capture layer.
    self.touchSurface = [[DDTouchSurfaceView alloc] initWithFrame:self.view.bounds];
    self.touchSurface.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    double sens = [NSUserDefaults.standardUserDefaults doubleForKey:DDPrefTouchSensitivity];
    self.touchSurface.sensitivity = (sens > 0.1) ? sens : 1.0;
    __weak typeof(self) weakSelf = self;
    self.touchSurface.onLongPressStart = ^{ [weakSelf triggerHaptic]; };
    [self.view addSubview:self.touchSurface];

    // 3. Hidden keyboard field.
    self.kbField = [[DDKeyInputField alloc] initWithFrame:CGRectMake(-100, -100, 10, 10)];
    self.kbField.delegate = self;
    self.kbField.autocorrectionType = UITextAutocorrectionTypeNo;
    self.kbField.autocapitalizationType = UITextAutocapitalizationTypeNone;
    self.kbField.returnKeyType = UIReturnKeySend;
    self.kbField.onBackspace = ^{
        DDSDLSendKey(42, 1);
        DDSDLSendKey(42, 0);
    };
    [self.view addSubview:self.kbField];

    // 4. Virtual controls + top bar + overlays.
    [self buildControls];
    [self buildTopBar];
    [self buildEditBanner];
    [self buildPauseMenu];
    [self buildLogDrawer];
    [self buildBootOverlay];
    [self applyControlAppearance];
    [self setupGameControllers];

    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(onLogUpdated)
                                               name:DDLogUpdatedNotification object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(onGameDidExit:)
                                               name:DDGameDidExitNotification object:nil];
    [self onLogUpdated];
}

- (void)requestLandscapeIfNeeded {
    if (@available(iOS 16.0, *)) {
        UIWindowScene *scene = self.view.window.windowScene;
        if (!scene) return;
        CGSize sz = self.view.window.bounds.size;
        if (sz.width < sz.height) {
            UIWindowSceneGeometryPreferencesIOS *prefs =
                [[UIWindowSceneGeometryPreferencesIOS alloc] initWithInterfaceOrientations:UIInterfaceOrientationMaskLandscape];
            [scene requestGeometryUpdateWithPreferences:prefs errorHandler:^(NSError *err) {
                DDLogf(@"[UI] Landscape orientation request note: %@", err.localizedDescription);
            }];
            [self setNeedsUpdateOfSupportedInterfaceOrientations];
        }
    }
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    [self requestLandscapeIfNeeded];
    if (!self.launchStarted) {
        self.launchStarted = YES;
        [self startPollTimer];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(160 * NSEC_PER_MSEC)),
                       dispatch_get_main_queue(), ^{
            NSError *err = nil;
            if (!DDLaunchMinecraft(self.versionId, self.gameDir, self.overrideRamMB, self.account, self.backend, &err)) {
                [self showFailure:err.localizedDescription ?: @"Không thể khởi chạy Minecraft."];
            } else {
                NSString *ren = [self.backend isEqualToString:@"opengl"] ? @"MobileGlues / ANGLE" : @"MoltenVK 1.4.2";
                self.bootStatus.text = [NSString stringWithFormat:@"JVM 25 đang khởi động · Đang chờ cửa sổ SDL3 / %@...", ren];
            }
        });
    }
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    if (self.adoptedSDLView && self.adoptedSDLView.superview == self.surfaceHost) {
        // Guard against SDL separate-window collapsing to portrait bounds on iOS 16+.
        CGRect target = self.surfaceHost.bounds;
        if (!CGRectEqualToRect(self.adoptedSDLView.frame, target)) {
            self.adoptedSDLView.frame = target;
        }
        if (target.size.width < target.size.height) {
            [self requestLandscapeIfNeeded];
        }
    }
    [self applySavedGroupTransforms];
}

// MARK: - Controls & Editable HUD

- (void)attachDragHandle:(UIView *)group key:(NSString *)key {
    group.accessibilityIdentifier = key;
    UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(handleGroupPan:)];
    pan.enabled = NO;
    [group addGestureRecognizer:pan];
    [self.editPanGestures addObject:pan];
}

- (void)handleGroupPan:(UIPanGestureRecognizer *)gr {
    UIView *v = gr.view;
    NSString *key = v.accessibilityIdentifier;
    if (!v || !key.length) return;
    CGPoint delta = [gr translationInView:self.controlsContainer];
    [gr setTranslation:CGPointZero inView:self.controlsContainer];
    NSArray<NSNumber *> *cur = self.hudOffsets[key] ?: @[ @0, @0 ];
    CGFloat nx = MAX(-240.0, MIN(240.0, cur[0].doubleValue + delta.x));
    CGFloat ny = MAX(-200.0, MIN(120.0, cur[1].doubleValue + delta.y));
    self.hudOffsets[key] = @[ @(nx), @(ny) ];
    [self applySavedGroupTransforms];
}

- (void)viewDidDisappear:(BOOL)animated {
    [super viewDidDisappear:animated];
    if (self.isBeingDismissed) {
        [self.pollTimer invalidate];
        self.pollTimer = nil;
        [self.gamepadLink invalidate];
        self.gamepadLink = nil;
    }
}

- (void)applySavedGroupTransforms {
    CGFloat sc = MAX(0.7, MIN(1.4, self.controlScale));
    UIView *groups[3] = { self.dpadGroup, self.rpadGroup, self.hotbarGroup };
    for (int i = 0; i < 3; i++) {
        UIView *g = groups[i];
        NSString *key = g.accessibilityIdentifier;
        if (!g || !key.length) continue;
        NSArray<NSNumber *> *off = self.hudOffsets[key];
        CGFloat dx = (off.count == 2) ? off[0].doubleValue : 0;
        CGFloat dy = (off.count == 2) ? off[1].doubleValue : 0;
        CGAffineTransform t = CGAffineTransformMakeTranslation(dx, dy);
        g.transform = CGAffineTransformScale(t, sc, sc);
    }
}

- (void)applyControlAppearance {
    BOOL minimal = [self.controlPreset isEqualToString:@"minimal"];
    BOOL gamepadOnly = [self.controlPreset isEqualToString:@"gamepad"];
    self.controlsContainer.hidden = (!self.controlsVisible || gamepadOnly) && !self.editingHUD;
    self.controlsContainer.alpha = self.editingHUD ? 1.0 : MAX(0.25, MIN(1.0, self.controlOpacity));
    for (DDVirtualButton *b in self.allPadButtons) {
        b.hidden = minimal && b.isSecondary && !self.editingHUD;
        b.userInteractionEnabled = !self.editingHUD;
    }
    if (self.hotbarGroup) {
        self.hotbarGroup.hidden = minimal && !self.editingHUD;
    }
    UIView *groups[3] = { self.dpadGroup, self.rpadGroup, self.hotbarGroup };
    for (int i = 0; i < 3; i++) {
        UIView *g = groups[i];
        if (!g || !g.accessibilityIdentifier.length) continue;
        g.layer.borderWidth = self.editingHUD ? 1.5 : 0.0;
        g.layer.borderColor = self.editingHUD ? [DDAccentColor() colorWithAlphaComponent:0.9].CGColor : UIColor.clearColor.CGColor;
        g.layer.cornerRadius = self.editingHUD ? 14 : 0;
        g.backgroundColor = self.editingHUD ? [DDAccentColor() colorWithAlphaComponent:0.12] : UIColor.clearColor;
    }
    for (UIPanGestureRecognizer *p in self.editPanGestures) {
        p.enabled = self.editingHUD;
    }
    [self applySavedGroupTransforms];
}

- (void)setEditingHUDMode:(BOOL)editing {
    self.editingHUD = editing;
    self.editBanner.hidden = !editing;
    if (!editing) {
        [NSUserDefaults.standardUserDefaults setObject:self.hudOffsets forKey:DDPrefHudLayoutOffsets];
        [NSUserDefaults.standardUserDefaults setDouble:self.controlOpacity forKey:DDPrefControlOpacity];
        [NSUserDefaults.standardUserDefaults setDouble:self.controlScale forKey:DDPrefControlScale];
    } else {
        DDSDLResetModifiers();
    }
    [self applyControlAppearance];
}

- (void)buildControls {
    self.controlsContainer = [[DDPassthroughView alloc] initWithFrame:CGRectZero];
    self.controlsContainer.translatesAutoresizingMaskIntoConstraints = NO;
    self.controlsContainer.backgroundColor = UIColor.clearColor;
    self.controlsContainer.userInteractionEnabled = YES;
    [self.view addSubview:self.controlsContainer];
    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [self.controlsContainer.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor],
        [self.controlsContainer.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor],
        [self.controlsContainer.topAnchor constraintEqualToAnchor:safe.topAnchor constant:44],
        [self.controlsContainer.bottomAnchor constraintEqualToAnchor:safe.bottomAnchor],
    ]];

    __weak typeof(self) weakSelf = self;
    CGFloat sz = 52, gap = 6;

    // Left D-pad group
    self.dpadGroup = [[DDPassthroughView alloc] initWithFrame:CGRectZero];
    self.dpadGroup.translatesAutoresizingMaskIntoConstraints = NO;
    [self.controlsContainer addSubview:self.dpadGroup];
    [self attachDragHandle:self.dpadGroup key:@"dpad"];
    [NSLayoutConstraint activateConstraints:@[
        [self.dpadGroup.leadingAnchor constraintEqualToAnchor:self.controlsContainer.leadingAnchor constant:12],
        [self.dpadGroup.bottomAnchor constraintEqualToAnchor:self.controlsContainer.bottomAnchor constant:-12],
        [self.dpadGroup.widthAnchor constraintEqualToConstant:sz * 3 + gap * 2],
        [self.dpadGroup.heightAnchor constraintEqualToConstant:sz * 3 + gap * 2],
    ]];

    DDVirtualButton *(^place)(UIView *, DDVirtualButton *, int, int, BOOL) = ^(UIView *parent, DDVirtualButton *b, int col, int row, BOOL secondary) {
        b.translatesAutoresizingMaskIntoConstraints = NO;
        b.isSecondary = secondary;
        b.onHaptic = ^{ [weakSelf triggerHaptic]; };
        [parent addSubview:b];
        [weakSelf.allPadButtons addObject:b];
        [NSLayoutConstraint activateConstraints:@[
            [b.leadingAnchor constraintEqualToAnchor:parent.leadingAnchor constant:col * (sz + gap)],
            [b.topAnchor constraintEqualToAnchor:parent.topAnchor constant:row * (sz + gap)],
            [b.widthAnchor constraintEqualToConstant:sz],
            [b.heightAnchor constraintEqualToConstant:sz],
        ]];
        return b;
    };

    place(self.dpadGroup, [[DDVirtualButton alloc] initWithTitle:@"W" scancode:26 mouseButton:0], 1, 0, NO);
    place(self.dpadGroup, [[DDVirtualButton alloc] initWithTitle:@"A" scancode:4 mouseButton:0], 0, 1, NO);
    DDVirtualButton *sneak = place(self.dpadGroup, [[DDVirtualButton alloc] initWithTitle:@"SNK" scancode:225 mouseButton:0], 1, 1, NO);
    sneak.toggleMode = YES;
    place(self.dpadGroup, [[DDVirtualButton alloc] initWithTitle:@"D" scancode:7 mouseButton:0], 2, 1, NO);
    place(self.dpadGroup, [[DDVirtualButton alloc] initWithTitle:@"S" scancode:22 mouseButton:0], 1, 2, NO);
    DDVirtualButton *sprint = place(self.dpadGroup, [[DDVirtualButton alloc] initWithTitle:@"RUN" scancode:224 mouseButton:0], 0, 0, YES);
    sprint.toggleMode = YES;
    place(self.dpadGroup, [[DDVirtualButton alloc] initWithTitle:@"SWAP" scancode:9 mouseButton:0], 2, 0, YES); // F key

    // Right action pad group
    self.rpadGroup = [[DDPassthroughView alloc] initWithFrame:CGRectZero];
    self.rpadGroup.translatesAutoresizingMaskIntoConstraints = NO;
    [self.controlsContainer addSubview:self.rpadGroup];
    [self attachDragHandle:self.rpadGroup key:@"rpad"];
    [NSLayoutConstraint activateConstraints:@[
        [self.rpadGroup.trailingAnchor constraintEqualToAnchor:self.controlsContainer.trailingAnchor constant:-12],
        [self.rpadGroup.bottomAnchor constraintEqualToAnchor:self.controlsContainer.bottomAnchor constant:-12],
        [self.rpadGroup.widthAnchor constraintEqualToConstant:sz * 3 + gap * 2],
        [self.rpadGroup.heightAnchor constraintEqualToConstant:sz * 3 + gap * 2],
    ]];
    place(self.rpadGroup, [[DDVirtualButton alloc] initWithTitle:@"ATK" scancode:0 mouseButton:1], 0, 1, NO);
    place(self.rpadGroup, [[DDVirtualButton alloc] initWithTitle:@"USE" scancode:0 mouseButton:3], 2, 1, NO);
    place(self.rpadGroup, [[DDVirtualButton alloc] initWithTitle:@"JMP" scancode:44 mouseButton:0], 1, 2, NO);
    place(self.rpadGroup, [[DDVirtualButton alloc] initWithTitle:@"INV" scancode:8 mouseButton:0], 1, 0, NO);
    place(self.rpadGroup, [[DDVirtualButton alloc] initWithTitle:@"Q" scancode:20 mouseButton:0], 2, 2, YES);
    place(self.rpadGroup, [[DDVirtualButton alloc] initWithTitle:@"PICK" scancode:0 mouseButton:2], 0, 2, YES);

    // Hotbar strip (1..9 -> SDL scancodes 30..38)
    UIStackView *hotbar = [[UIStackView alloc] init];
    hotbar.axis = UILayoutConstraintAxisHorizontal;
    hotbar.spacing = 4;
    hotbar.distribution = UIStackViewDistributionFillEqually;
    hotbar.translatesAutoresizingMaskIntoConstraints = NO;
    for (int i = 0; i < 9; i++) {
        DDVirtualButton *hb = [[DDVirtualButton alloc] initWithTitle:[NSString stringWithFormat:@"%d", i + 1]
                                                            scancode:30 + i
                                                         mouseButton:0];
        hb.layer.cornerRadius = 8;
        hb.isSecondary = YES;
        hb.titleLabel.font = [UIFont monospacedDigitSystemFontOfSize:11 weight:UIFontWeightMedium];
        hb.onHaptic = ^{ [weakSelf triggerHaptic]; };
        [self.allPadButtons addObject:hb];
        [hotbar addArrangedSubview:hb];
    }
    self.hotbarGroup = hotbar;
    [self attachDragHandle:hotbar key:@"hotbar"];
    [self.controlsContainer addSubview:hotbar];
    [NSLayoutConstraint activateConstraints:@[
        [hotbar.centerXAnchor constraintEqualToAnchor:self.controlsContainer.centerXAnchor],
        [hotbar.bottomAnchor constraintEqualToAnchor:self.controlsContainer.bottomAnchor constant:-8],
        [hotbar.heightAnchor constraintEqualToConstant:32],
        [hotbar.widthAnchor constraintEqualToConstant:296],
    ]];
}

- (void)buildEditBanner {
    self.editBanner = [[UIView alloc] init];
    self.editBanner.translatesAutoresizingMaskIntoConstraints = NO;
    self.editBanner.backgroundColor = [DDSurfaceLow() colorWithAlphaComponent:0.94];
    self.editBanner.layer.cornerRadius = 14;
    self.editBanner.layer.borderWidth = 1;
    self.editBanner.layer.borderColor = DDAccentColor().CGColor;
    self.editBanner.hidden = YES;
    [self.view addSubview:self.editBanner];

    UIStackView *col = [[UIStackView alloc] init];
    col.axis = UILayoutConstraintAxisVertical;
    col.spacing = 6;
    col.translatesAutoresizingMaskIntoConstraints = NO;
    [self.editBanner addSubview:col];

    UILabel *hint = [[UILabel alloc] init];
    hint.text = @"Kéo cụm D-Pad, Nút phải hoặc Hotbar để di chuyển";
    hint.textColor = DDTextPrimary();
    hint.font = [UIFont systemFontOfSize:12 weight:UIFontWeightSemibold];
    hint.textAlignment = NSTextAlignmentCenter;
    [col addArrangedSubview:hint];

    UIStackView *row = [[UIStackView alloc] init];
    row.axis = UILayoutConstraintAxisHorizontal;
    row.spacing = 8;
    row.alignment = UIStackViewAlignmentCenter;

    UILabel *opLbl = [[UILabel alloc] init];
    opLbl.text = @"Mờ";
    opLbl.textColor = DDTextSecondary();
    opLbl.font = [UIFont systemFontOfSize:11 weight:UIFontWeightMedium];
    UISlider *opS = [[UISlider alloc] init];
    opS.minimumValue = 0.3f;
    opS.maximumValue = 1.0f;
    opS.value = (float)self.controlOpacity;
    opS.minimumTrackTintColor = DDAccentColor();
    [opS addTarget:self action:@selector(editOpacityChanged:) forControlEvents:UIControlEventValueChanged];

    UILabel *scLbl = [[UILabel alloc] init];
    scLbl.text = @"Cỡ";
    scLbl.textColor = DDTextSecondary();
    scLbl.font = [UIFont systemFontOfSize:11 weight:UIFontWeightMedium];
    UISlider *scS = [[UISlider alloc] init];
    scS.minimumValue = 0.75f;
    scS.maximumValue = 1.30f;
    scS.value = (float)self.controlScale;
    scS.minimumTrackTintColor = DDAccentColor();
    [scS addTarget:self action:@selector(editScaleChanged:) forControlEvents:UIControlEventValueChanged];

    [row addArrangedSubview:opLbl];
    [row addArrangedSubview:opS];
    [row addArrangedSubview:scLbl];
    [row addArrangedSubview:scS];
    [col addArrangedSubview:row];

    UIStackView *btns = [[UIStackView alloc] init];
    btns.axis = UILayoutConstraintAxisHorizontal;
    btns.spacing = 8;
    btns.distribution = UIStackViewDistributionFillEqually;
    UIButton *reset = [UIButton buttonWithType:UIButtonTypeSystem];
    [reset setTitle:@"Đặt lại" forState:UIControlStateNormal];
    [reset setTitleColor:DDErrorColor() forState:UIControlStateNormal];
    reset.backgroundColor = DDSurfaceHigh();
    reset.layer.cornerRadius = 8;
    [reset addTarget:self action:@selector(resetHudLayoutTapped) forControlEvents:UIControlEventTouchUpInside];

    UIButton *done = [UIButton buttonWithType:UIButtonTypeSystem];
    [done setTitle:@"Lưu & Xong" forState:UIControlStateNormal];
    [done setTitleColor:DDOnAccentColor() forState:UIControlStateNormal];
    done.backgroundColor = DDAccentColor();
    done.layer.cornerRadius = 8;
    [done addTarget:self action:@selector(doneHudEditTapped) forControlEvents:UIControlEventTouchUpInside];
    [btns addArrangedSubview:reset];
    [btns addArrangedSubview:done];
    [col addArrangedSubview:btns];

    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [self.editBanner.centerXAnchor constraintEqualToAnchor:safe.centerXAnchor],
        [self.editBanner.topAnchor constraintEqualToAnchor:safe.topAnchor constant:46],
        [self.editBanner.widthAnchor constraintEqualToConstant:340],
        [col.leadingAnchor constraintEqualToAnchor:self.editBanner.leadingAnchor constant:12],
        [col.trailingAnchor constraintEqualToAnchor:self.editBanner.trailingAnchor constant:-12],
        [col.topAnchor constraintEqualToAnchor:self.editBanner.topAnchor constant:10],
        [col.bottomAnchor constraintEqualToAnchor:self.editBanner.bottomAnchor constant:-10],
    ]];
}

- (void)editOpacityChanged:(UISlider *)s {
    self.controlOpacity = s.value;
    self.controlsContainer.alpha = s.value;
}

- (void)editScaleChanged:(UISlider *)s {
    self.controlScale = s.value;
    [self applySavedGroupTransforms];
}

- (void)resetHudLayoutTapped {
    [self.hudOffsets removeAllObjects];
    self.controlOpacity = 0.85;
    self.controlScale = 1.0;
    [NSUserDefaults.standardUserDefaults removeObjectForKey:DDPrefHudLayoutOffsets];
    [self applyControlAppearance];
}

- (void)doneHudEditTapped {
    [self setEditingHUDMode:NO];
}

- (void)buildPauseMenu {
    self.pauseMenu = [[UIView alloc] init];
    self.pauseMenu.translatesAutoresizingMaskIntoConstraints = NO;
    self.pauseMenu.backgroundColor = [UIColor colorWithWhite:0.0 alpha:0.58];
    self.pauseMenu.hidden = YES;
    [self.view addSubview:self.pauseMenu];

    UIView *card = [[UIView alloc] init];
    card.translatesAutoresizingMaskIntoConstraints = NO;
    card.backgroundColor = DDSurfaceLow();
    card.layer.cornerRadius = 16;
    card.layer.borderWidth = 1;
    card.layer.borderColor = DDOutlineColor().CGColor;
    [self.pauseMenu addSubview:card];

    UIStackView *col = [[UIStackView alloc] init];
    col.axis = UILayoutConstraintAxisVertical;
    col.spacing = 8;
    col.translatesAutoresizingMaskIntoConstraints = NO;
    [card addSubview:col];

    UILabel *t = [[UILabel alloc] init];
    t.text = @"Menu nhanh · DroidDirect";
    t.textColor = DDTextPrimary();
    t.font = [UIFont systemFontOfSize:16 weight:UIFontWeightBold];
    t.textAlignment = NSTextAlignmentCenter;
    [col addArrangedSubview:t];

    UIButton *(^item)(NSString *, UIColor *, UIColor *, SEL) = ^(NSString *title, UIColor *bg, UIColor *fg, SEL act) {
        UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
        [b setTitle:title forState:UIControlStateNormal];
        [b setTitleColor:fg forState:UIControlStateNormal];
        b.backgroundColor = bg;
        b.layer.cornerRadius = 10;
        b.titleLabel.font = [UIFont systemFontOfSize:13.5 weight:UIFontWeightSemibold];
        [b.heightAnchor constraintEqualToConstant:36].active = YES;
        [b addTarget:self action:act forControlEvents:UIControlEventTouchUpInside];
        return b;
    };

    UISegmentedControl *presetSeg = [[UISegmentedControl alloc] initWithItems:@[ @"Đầy đủ", @"Tối giản", @"Tay cầm" ]];
    presetSeg.selectedSegmentIndex = [self.controlPreset isEqualToString:@"minimal"] ? 1 : ([self.controlPreset isEqualToString:@"gamepad"] ? 2 : 0);
    [presetSeg addTarget:self action:@selector(hudPresetChanged:) forControlEvents:UIControlEventValueChanged];
    [col addArrangedSubview:presetSeg];

    [col addArrangedSubview:item(@"Chỉnh vị trí / cỡ nút", DDAccentContainer(), DDAccentColor(), @selector(openHudEditFromMenu))];
    [col addArrangedSubview:item(@"Bật / Tắt rung phản hồi", DDSurfaceHigh(), DDTextPrimary(), @selector(toggleHapticsFromMenu))];
    [col addArrangedSubview:item(@"Dọn bộ nhớ đệm ngay", DDSurfaceHigh(), DDTextPrimary(), @selector(trimMemFromMenu))];
    [col addArrangedSubview:item(@"Tiếp tục chơi", DDAccentColor(), DDOnAccentColor(), @selector(resumeFromMenu))];
    [col addArrangedSubview:item(@"Thoát game (ESC)", DDSurfaceHigh(), DDErrorColor(), @selector(sendEscFromMenu))];

    [NSLayoutConstraint activateConstraints:@[
        [self.pauseMenu.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.pauseMenu.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [self.pauseMenu.topAnchor constraintEqualToAnchor:self.view.topAnchor],
        [self.pauseMenu.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
        [card.centerXAnchor constraintEqualToAnchor:self.pauseMenu.centerXAnchor],
        [card.centerYAnchor constraintEqualToAnchor:self.pauseMenu.centerYAnchor],
        [card.widthAnchor constraintEqualToConstant:280],
        [col.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:16],
        [col.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-16],
        [col.topAnchor constraintEqualToAnchor:card.topAnchor constant:14],
        [col.bottomAnchor constraintEqualToAnchor:card.bottomAnchor constant:-14],
    ]];
}

- (void)hudPresetChanged:(UISegmentedControl *)s {
    NSArray<NSString *> *vals = @[ @"standard", @"minimal", @"gamepad" ];
    self.controlPreset = vals[s.selectedSegmentIndex];
    [NSUserDefaults.standardUserDefaults setObject:self.controlPreset forKey:DDPrefControlPreset];
    [self applyControlAppearance];
}

- (void)openHudEditFromMenu {
    self.pauseMenu.hidden = YES;
    [self setEditingHUDMode:YES];
}

- (void)toggleHapticsFromMenu {
    self.hapticsEnabled = !self.hapticsEnabled;
    [NSUserDefaults.standardUserDefaults setBool:self.hapticsEnabled forKey:DDPrefHapticsEnabled];
    if (self.hapticsEnabled) [self triggerHaptic];
    DDLogf(@"[HUD] Haptics %@", self.hapticsEnabled ? @"ON" : @"OFF");
}

- (void)trimMemFromMenu {
    DDTrimMemoryCaches(YES);
    self.pauseMenu.hidden = YES;
}

- (void)resumeFromMenu {
    self.pauseMenu.hidden = YES;
}

- (void)sendEscFromMenu {
    self.pauseMenu.hidden = YES;
    DDSDLSendKey(41, 1);
    DDSDLSendKey(41, 0);
}

// MARK: - Top Bar & Overlays

- (void)buildTopBar {
    UIScrollView *bar = [[UIScrollView alloc] initWithFrame:CGRectZero];
    bar.showsHorizontalScrollIndicator = NO;
    bar.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:bar];

    UIStackView *stack = [[UIStackView alloc] init];
    stack.axis = UILayoutConstraintAxisHorizontal;
    stack.spacing = 6;
    stack.alignment = UIStackViewAlignmentCenter;
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [bar addSubview:stack];

    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [bar.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:8],
        [bar.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-8],
        [bar.topAnchor constraintEqualToAnchor:safe.topAnchor constant:6],
        [bar.heightAnchor constraintEqualToConstant:34],
        [stack.leadingAnchor constraintEqualToAnchor:bar.contentLayoutGuide.leadingAnchor],
        [stack.trailingAnchor constraintEqualToAnchor:bar.contentLayoutGuide.trailingAnchor],
        [stack.topAnchor constraintEqualToAnchor:bar.contentLayoutGuide.topAnchor],
        [stack.bottomAnchor constraintEqualToAnchor:bar.contentLayoutGuide.bottomAnchor],
        [stack.heightAnchor constraintEqualToAnchor:bar.frameLayoutGuide.heightAnchor],
    ]];

    DDVirtualButton *(^pill)(NSString *, int, void (^)(void)) = ^(NSString *t, int sc, void (^tap)(void)) {
        DDVirtualButton *b = [[DDVirtualButton alloc] initWithTitle:t scancode:sc mouseButton:0];
        b.layer.cornerRadius = 10;
        b.titleLabel.font = [UIFont systemFontOfSize:11 weight:UIFontWeightBold];
        b.onTap = tap;
        [b.widthAnchor constraintGreaterThanOrEqualToConstant:44].active = YES;
        [b.heightAnchor constraintEqualToConstant:28].active = YES;
        [stack addArrangedSubview:b];
        return b;
    };

    __weak typeof(self) weakSelf = self;
    pill(@"ESC", 41, nil);
    pill(@"MENU", 0, ^{
        weakSelf.pauseMenu.hidden = !weakSelf.pauseMenu.hidden;
    });
    pill(@"CHAT", 0, ^{
        DDSDLSendKey(23, 1);
        DDSDLSendKey(23, 0);
        [weakSelf.kbField becomeFirstResponder];
    });
    pill(@"KB", 0, ^{
        if (weakSelf.kbField.isFirstResponder) [weakSelf.kbField resignFirstResponder];
        else [weakSelf.kbField becomeFirstResponder];
    });
    pill(@"F3", 60, nil);
    pill(@"F5", 62, nil);
    pill(@"TAB", 43, nil);
    pill(@"HUD", 0, ^{
        weakSelf.controlsVisible = !weakSelf.controlsVisible;
        [weakSelf applyControlAppearance];
    });
    pill(@"LOG", 0, ^{
        weakSelf.logDrawer.hidden = !weakSelf.logDrawer.hidden;
        [weakSelf onLogUpdated];
    });

    self.ramPill = [[UILabel alloc] init];
    self.ramPill.font = [UIFont monospacedSystemFontOfSize:10 weight:UIFontWeightMedium];
    self.ramPill.textColor = [UIColor colorWithWhite:0.92 alpha:0.88];
    self.ramPill.backgroundColor = [UIColor colorWithWhite:0.06 alpha:0.55];
    self.ramPill.layer.cornerRadius = 8;
    self.ramPill.clipsToBounds = YES;
    self.ramPill.text = @" RAM -- ";
    [stack addArrangedSubview:self.ramPill];
}

- (void)buildLogDrawer {
    self.logDrawer = [[UIView alloc] initWithFrame:CGRectZero];
    self.logDrawer.translatesAutoresizingMaskIntoConstraints = NO;
    self.logDrawer.backgroundColor = [UIColor colorWithWhite:0.04 alpha:0.88];
    self.logDrawer.layer.cornerRadius = 12;
    self.logDrawer.layer.borderWidth = 1;
    self.logDrawer.layer.borderColor = DDOutlineColor().CGColor;
    self.logDrawer.hidden = YES;
    [self.view addSubview:self.logDrawer];

    self.logDrawerText = [[UITextView alloc] initWithFrame:CGRectZero];
    self.logDrawerText.translatesAutoresizingMaskIntoConstraints = NO;
    self.logDrawerText.backgroundColor = UIColor.clearColor;
    self.logDrawerText.textColor = [UIColor colorWithWhite:0.9 alpha:1.0];
    self.logDrawerText.font = [UIFont monospacedSystemFontOfSize:10.5 weight:UIFontWeightRegular];
    self.logDrawerText.editable = NO;
    [self.logDrawer addSubview:self.logDrawerText];

    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [self.logDrawer.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:12],
        [self.logDrawer.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-12],
        [self.logDrawer.topAnchor constraintEqualToAnchor:safe.topAnchor constant:46],
        [self.logDrawer.bottomAnchor constraintEqualToAnchor:safe.bottomAnchor constant:-12],
        [self.logDrawerText.leadingAnchor constraintEqualToAnchor:self.logDrawer.leadingAnchor constant:8],
        [self.logDrawerText.trailingAnchor constraintEqualToAnchor:self.logDrawer.trailingAnchor constant:-8],
        [self.logDrawerText.topAnchor constraintEqualToAnchor:self.logDrawer.topAnchor constant:8],
        [self.logDrawerText.bottomAnchor constraintEqualToAnchor:self.logDrawer.bottomAnchor constant:-8],
    ]];
}

- (void)buildBootOverlay {
    self.bootOverlay = [[UIView alloc] initWithFrame:self.view.bounds];
    self.bootOverlay.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.bootOverlay.backgroundColor = DDBgColor();
    [self.view addSubview:self.bootOverlay];

    UIStackView *col = [[UIStackView alloc] init];
    col.axis = UILayoutConstraintAxisVertical;
    col.spacing = 10;
    col.translatesAutoresizingMaskIntoConstraints = NO;
    [self.bootOverlay addSubview:col];

    self.bootTitle = [[UILabel alloc] init];
    self.bootTitle.text = [NSString stringWithFormat:@"Đang khởi chạy Minecraft %@ (%@)",
                           self.versionId, self.backend.uppercaseString];
    self.bootTitle.textColor = DDTextPrimary();
    self.bootTitle.font = [UIFont systemFontOfSize:18 weight:UIFontWeightBold];
    [col addArrangedSubview:self.bootTitle];

    self.bootStatus = [[UILabel alloc] init];
    self.bootStatus.text = @"Đang chuẩn bị SDL3 và nạp Java 25...";
    self.bootStatus.textColor = DDTextSecondary();
    self.bootStatus.font = [UIFont systemFontOfSize:13 weight:UIFontWeightMedium];
    self.bootStatus.numberOfLines = 0;
    [col addArrangedSubview:self.bootStatus];

    self.bootLogView = [[UITextView alloc] init];
    self.bootLogView.backgroundColor = DDSurfaceLow();
    self.bootLogView.textColor = [UIColor colorWithWhite:0.88 alpha:1.0];
    self.bootLogView.font = [UIFont monospacedSystemFontOfSize:10.5 weight:UIFontWeightRegular];
    self.bootLogView.editable = NO;
    self.bootLogView.layer.cornerRadius = 10;
    [col addArrangedSubview:self.bootLogView];

    self.bootCloseBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    [self.bootCloseBtn setTitle:@"Quay lại launcher (mở lại app để chơi tiếp)" forState:UIControlStateNormal];
    [self.bootCloseBtn setTitleColor:DDOnAccentColor() forState:UIControlStateNormal];
    self.bootCloseBtn.backgroundColor = DDAccentColor();
    self.bootCloseBtn.layer.cornerRadius = 10;
    self.bootCloseBtn.titleLabel.font = [UIFont systemFontOfSize:14 weight:UIFontWeightSemibold];
    self.bootCloseBtn.hidden = YES;
    [self.bootCloseBtn addTarget:self action:@selector(closeTapped) forControlEvents:UIControlEventTouchUpInside];
    [self.bootCloseBtn.heightAnchor constraintEqualToConstant:40].active = YES;
    [col addArrangedSubview:self.bootCloseBtn];

    UILayoutGuide *safe = self.bootOverlay.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [col.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:20],
        [col.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-20],
        [col.topAnchor constraintEqualToAnchor:safe.topAnchor constant:20],
        [col.bottomAnchor constraintEqualToAnchor:safe.bottomAnchor constant:-20],
    ]];
}

// MARK: - MFi / Xbox / PlayStation Controller (GameController.framework)

- (void)setupGameControllers {
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(controllerConnected:)
                                               name:GCControllerDidConnectNotification object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(controllerDisconnected:)
                                               name:GCControllerDidDisconnectNotification object:nil];
    if (GCController.controllers.firstObject) {
        [self bindController:GCController.controllers.firstObject];
    }
}

- (void)controllerConnected:(NSNotification *)note {
    GCController *c = note.object;
    if ([c isKindOfClass:[GCController class]]) {
        [self bindController:c];
    }
}

- (void)controllerDisconnected:(NSNotification *)note {
    if (note.object == self.activeGamepad) {
        self.activeGamepad = nil;
        [self.gamepadLink invalidate];
        self.gamepadLink = nil;
        DDSDLResetModifiers();
        DDLogf(@"[Gamepad] Disconnected");
    }
}

- (void)bindController:(GCController *)c {
    GCExtendedGamepad *gp = c.extendedGamepad;
    if (!gp) return;
    self.activeGamepad = c;
    DDLogf(@"[Gamepad] Connected: %@", c.vendorName ?: @"Controller");
    __weak typeof(self) weakSelf = self;

    gp.buttonA.pressedChangedHandler = ^(GCControllerButtonInput *b, float v, BOOL pressed) {
        DDSDLSendKey(44, pressed ? 1 : 0); // Space (Jump)
    };
    gp.buttonB.pressedChangedHandler = ^(GCControllerButtonInput *b, float v, BOOL pressed) {
        DDSDLSendKey(DDSDLIsMouseGrabbed() ? 225 : 41, pressed ? 1 : 0); // Sneak or Esc
    };
    gp.buttonX.pressedChangedHandler = ^(GCControllerButtonInput *b, float v, BOOL pressed) {
        DDSDLSendKey(20, pressed ? 1 : 0); // Q (Drop)
    };
    gp.buttonY.pressedChangedHandler = ^(GCControllerButtonInput *b, float v, BOOL pressed) {
        DDSDLSendKey(8, pressed ? 1 : 0); // E (Inventory)
    };
    gp.leftShoulder.pressedChangedHandler = ^(GCControllerButtonInput *b, float v, BOOL pressed) {
        if (pressed) DDSDLSendWheel(0, 1.0);
    };
    gp.rightShoulder.pressedChangedHandler = ^(GCControllerButtonInput *b, float v, BOOL pressed) {
        if (pressed) DDSDLSendWheel(0, -1.0);
    };
    gp.buttonMenu.pressedChangedHandler = ^(GCControllerButtonInput *b, float v, BOOL pressed) {
        DDSDLSendKey(41, pressed ? 1 : 0); // Esc
    };
    gp.leftThumbstickButton.pressedChangedHandler = ^(GCControllerButtonInput *b, float v, BOOL pressed) {
        DDSDLSendKey(224, pressed ? 1 : 0); // Sprint
    };
    gp.dpad.up.pressedChangedHandler = ^(GCControllerButtonInput *b, float v, BOOL pressed) {
        DDSDLSendKey(62, pressed ? 1 : 0); // F5
    };
    gp.dpad.down.pressedChangedHandler = ^(GCControllerButtonInput *b, float v, BOOL pressed) {
        DDSDLSendKey(9, pressed ? 1 : 0); // F (swap offhand)
    };
    gp.dpad.left.pressedChangedHandler = ^(GCControllerButtonInput *b, float v, BOOL pressed) {
        DDSDLSendKey(60, pressed ? 1 : 0); // F3
    };
    gp.dpad.right.pressedChangedHandler = ^(GCControllerButtonInput *b, float v, BOOL pressed) {
        if (pressed) {
            dispatch_async(dispatch_get_main_queue(), ^{
                DDSDLSendKey(23, 1);
                DDSDLSendKey(23, 0);
                [weakSelf.kbField becomeFirstResponder];
            });
        }
    };

    if (!self.gamepadLink) {
        self.gamepadLink = [CADisplayLink displayLinkWithTarget:self selector:@selector(pollGamepadAxes)];
        [self.gamepadLink addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
    }
}

static void DDSyncBoolKey(BOOL *state, BOOL next, int scancode) {
    if (*state == next) return;
    *state = next;
    DDSDLSendKey(scancode, next ? 1 : 0);
}

- (void)pollGamepadAxes {
    GCExtendedGamepad *gp = self.activeGamepad.extendedGamepad;
    if (!gp || !self.bootOverlay.hidden) return;
    float lx = gp.leftThumbstick.xAxis.value;
    float ly = gp.leftThumbstick.yAxis.value;
    DDSyncBoolKey(&_gpW, ly > 0.35f, 26);
    DDSyncBoolKey(&_gpS, ly < -0.35f, 22);
    DDSyncBoolKey(&_gpD, lx > 0.35f, 7);
    DDSyncBoolKey(&_gpA, lx < -0.35f, 4);

    BOOL atk = gp.rightTrigger.value > 0.4f;
    if (atk != self.gpAtk) { self.gpAtk = atk; DDSDLSendMouseButton(1, atk); }
    BOOL use = gp.leftTrigger.value > 0.4f;
    if (use != self.gpUse) { self.gpUse = use; DDSDLSendMouseButton(3, use); }

    float rx = gp.rightThumbstick.xAxis.value;
    float ry = gp.rightThumbstick.yAxis.value;
    if (fabsf(rx) > 0.14f || fabsf(ry) > 0.14f) {
        CGFloat mult = MAX(0.4, MIN(3.0, self.touchSurface.sensitivity)) * 12.0;
        DDSDLSendCursorDelta(rx * fabsf(rx) * mult, -ry * fabsf(ry) * mult);
    }
}

// MARK: - Polling & SDL Window Adoption

- (void)startPollTimer {
    __weak typeof(self) weakSelf = self;
    self.pollTimer = [NSTimer scheduledTimerWithTimeInterval:0.25 repeats:YES block:^(NSTimer *t) {
        [weakSelf pollTick];
    }];
}

- (void)pollTick {
    self.pollTicks++;
    [self adoptSDLWindow];
    if (self.pollTicks % 4 == 0) {
        NSInteger used = DDMemoryFootprintMB();
        NSInteger avail = DDAvailableMemoryMB();
        self.ramPill.text = [NSString stringWithFormat:@" %ldM · còn %ldM ", (long)used, (long)avail];
        self.ramPill.textColor = (avail > 0 && avail < 350) ? DDErrorColor() : [UIColor colorWithWhite:0.92 alpha:0.88];
    }
}

- (void)adoptSDLWindow {
    UIWindow *hostWindow = self.view.window;
    if (!hostWindow) return;
    NSMutableArray<UIWindow *> *allWindows = [NSMutableArray array];
    for (UIScene *sc in UIApplication.sharedApplication.connectedScenes) {
        if ([sc isKindOfClass:[UIWindowScene class]]) {
            [allWindows addObjectsFromArray:((UIWindowScene *)sc).windows];
        }
    }
    for (UIWindow *w in allWindows) {
        if (w == hostWindow) continue;
        UIViewController *rvc = w.rootViewController;
        if (!rvc) continue;
        NSString *cls = NSStringFromClass(rvc.class);
        if (![cls isEqualToString:@"SDL_uikitviewcontroller"]) continue;
        UIView *sdlView = rvc.view;
        if (!sdlView) continue;

        if (sdlView.superview != self.surfaceHost) {
            DDLogf(@"[SDL3] Adopting %@ view into surfaceHost (bounds=%.0fx%.0f)",
                   cls, self.surfaceHost.bounds.size.width, self.surfaceHost.bounds.size.height);
            [sdlView removeFromSuperview];
            sdlView.frame = self.surfaceHost.bounds;
            sdlView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
            sdlView.userInteractionEnabled = NO;
            [self.surfaceHost insertSubview:sdlView atIndex:0];
            self.adoptedSDLView = sdlView;
            [self requestLandscapeIfNeeded];
        } else if (!CGRectEqualToRect(sdlView.frame, self.surfaceHost.bounds)) {
            sdlView.frame = self.surfaceHost.bounds;
        }
        if (!w.hidden) {
            w.hidden = YES;
            [hostWindow makeKeyAndVisible];
        }
        if (!self.bootOverlay.hidden) {
            self.bootOverlay.hidden = YES;
        }
        break;
    }
}

- (void)onLogUpdated {
    NSString *snap = DDCurrentLogSnapshot();
    if (!self.bootOverlay.hidden) {
        self.bootLogView.text = snap;
        if (snap.length > 0) {
            [self.bootLogView scrollRangeToVisible:NSMakeRange(snap.length - 1, 1)];
        }
    }
    if (!self.logDrawer.hidden) {
        self.logDrawerText.text = snap;
        if (snap.length > 0) {
            [self.logDrawerText scrollRangeToVisible:NSMakeRange(snap.length - 1, 1)];
        }
    }
}

- (void)onGameDidExit:(NSNotification *)note {
    NSInteger code = [note.object integerValue];
    DDCrashAnalysis *crash = DDAnalyzeLogText(DDCurrentLogSnapshot());
    NSString *msg;
    if (code == 0 && !crash) {
        msg = @"Game đã thoát bình thường (mã 0). Do giới hạn OpenJDK (1 JVM mỗi tiến trình), hãy vuốt đóng app và mở lại khi muốn chơi phiên mới.";
        self.bootTitle.text = @"Đã thoát Minecraft";
        self.bootStatus.textColor = DDSuccessColor();
    } else if (crash) {
        msg = [NSString stringWithFormat:@"%@ (mã %ld)\n→ %@", crash.title, (long)code, crash.suggestion];
        self.bootTitle.text = @"Game đã dừng";
        self.bootStatus.textColor = DDErrorColor();
    } else {
        msg = [NSString stringWithFormat:@"Tiến trình JVM đã kết thúc (mã %ld). Kiểm tra log bên dưới.", (long)code];
        self.bootTitle.text = @"Game đã dừng";
        self.bootStatus.textColor = DDErrorColor();
    }
    self.bootOverlay.hidden = NO;
    self.bootStatus.text = msg;
    self.bootCloseBtn.hidden = NO;
    [self onLogUpdated];
}

- (void)showFailure:(NSString *)msg {
    self.bootOverlay.hidden = NO;
    self.bootTitle.text = @"Game đã dừng";
    self.bootStatus.text = msg;
    self.bootStatus.textColor = DDErrorColor();
    self.bootCloseBtn.hidden = NO;
    [self onLogUpdated];
}

- (void)closeTapped {
    [self.pollTimer invalidate];
    self.pollTimer = nil;
    [self.gamepadLink invalidate];
    self.gamepadLink = nil;
    [self dismissViewControllerAnimated:YES completion:nil];
}

// MARK: - Software Keyboard

- (BOOL)textField:(UITextField *)textField shouldChangeCharactersInRange:(NSRange)range replacementString:(NSString *)string {
    if (string.length > 0) {
        DDSDLSendText(string);
    }
    return NO;
}

- (BOOL)textFieldShouldReturn:(UITextField *)textField {
    DDSDLSendKey(40, 1);
    DDSDLSendKey(40, 0);
    [textField resignFirstResponder];
    return NO;
}

// MARK: - Hardware Keyboard (UIKeyboardHIDUsage matches SDL3 scancodes 1:1)

- (void)pressesBegan:(NSSet<UIPress *> *)presses withEvent:(UIPressesEvent *)event {
    BOOL handled = NO;
    for (UIPress *p in presses) {
        if (p.key && p.key.keyCode > 0) {
            handled |= DDSDLSendKey((int)p.key.keyCode, 1);
            if (p.key.characters.length > 0 && !DDSDLIsMouseGrabbed()) {
                unichar c = [p.key.characters characterAtIndex:0];
                if (c >= 0x20) DDSDLSendText(p.key.characters);
            }
        }
    }
    if (!handled) [super pressesBegan:presses withEvent:event];
}

- (void)pressesEnded:(NSSet<UIPress *> *)presses withEvent:(UIPressesEvent *)event {
    BOOL handled = NO;
    for (UIPress *p in presses) {
        if (p.key && p.key.keyCode > 0) {
            handled |= DDSDLSendKey((int)p.key.keyCode, 0);
        }
    }
    if (!handled) [super pressesEnded:presses withEvent:event];
}

- (void)pressesCancelled:(NSSet<UIPress *> *)presses withEvent:(UIPressesEvent *)event {
    DDSDLResetModifiers();
    [super pressesCancelled:presses withEvent:event];
}

@end
