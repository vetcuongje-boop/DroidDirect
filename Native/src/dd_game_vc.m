#import "dd_common.h"

#import <QuartzCore/QuartzCore.h>
#include <math.h>

// Hidden text field forwarding software keyboard input to SDL3 without leaving the game.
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

// Translucent touch pad button supporting press/release and optional toggle mode.
@interface DDVirtualButton : UIControl
@property (nonatomic, copy) NSString *labelText;
@property (nonatomic, assign) int scancode;     // >0 for keyboard HID scancode
@property (nonatomic, assign) int mouseButton;  // 1=left, 2=middle, 3=right
@property (nonatomic, assign) BOOL toggleMode;
@property (nonatomic, assign) BOOL toggledOn;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, copy, nullable) void (^onTap)(void);
@end

@implementation DDVirtualButton

- (instancetype)initWithTitle:(NSString *)title scancode:(int)scancode mouseButton:(int)mouseButton {
    self = [super initWithFrame:CGRectZero];
    if (self) {
        _labelText = [title copy];
        _scancode = scancode;
        _mouseButton = mouseButton;
        self.backgroundColor = [UIColor colorWithWhite:0.08 alpha:0.48];
        self.layer.cornerRadius = 12;
        self.layer.borderWidth = 1.0;
        self.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.22].CGColor;
        self.clipsToBounds = YES;

        _titleLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _titleLabel.text = title;
        _titleLabel.textColor = [UIColor colorWithWhite:0.96 alpha:0.92];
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
        self.backgroundColor = [DDAccentColor() colorWithAlphaComponent:0.55];
        self.layer.borderColor = DDAccentColor().CGColor;
    } else {
        self.backgroundColor = [UIColor colorWithWhite:0.08 alpha:0.48];
        self.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.22].CGColor;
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
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(420 * NSEC_PER_MSEC)),
                       dispatch_get_main_queue(), ^{
            __strong typeof(weakSelf) s = weakSelf;
            if (!s || s->_touchToken != token || !s->_activeTouch || s->_movedFar || !s->_startedGrabbed) return;
            s->_holdingMine = YES;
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
@property (nonatomic, copy) NSString *backend;
@property (nonatomic, strong) DDAccount *account;
@property (nonatomic, strong) UIView *surfaceHost;
@property (nonatomic, strong) DDTouchSurfaceView *touchSurface;
@property (nonatomic, strong) UIView *controlsContainer;
@property (nonatomic, strong) UIView *bootOverlay;
@property (nonatomic, strong) UILabel *bootTitle;
@property (nonatomic, strong) UILabel *bootStatus;
@property (nonatomic, strong) UITextView *bootLogView;
@property (nonatomic, strong) UIButton *bootCloseBtn;
@property (nonatomic, strong) UIView *logDrawer;
@property (nonatomic, strong) UITextView *logDrawerText;
@property (nonatomic, strong) UILabel *ramPill;
@property (nonatomic, strong) DDKeyInputField *kbField;
@property (nonatomic, strong) NSTimer *pollTimer;
@property (nonatomic, weak) UIView *adoptedSDLView;
@property (nonatomic, assign) BOOL launchStarted;
@property (nonatomic, assign) BOOL controlsVisible;
@property (nonatomic, assign) NSInteger pollTicks;
@end

@implementation DDGameViewController

- (instancetype)initWithVersion:(NSString *)versionId backend:(NSString *)backend account:(DDAccount *)account {
    self = [super initWithNibName:nil bundle:nil];
    if (self) {
        _versionId = [versionId copy];
        _backend = [backend copy];
        _account = account ?: [DDAccount demoAccount];
        NSUserDefaults *ud = NSUserDefaults.standardUserDefaults;
        _controlsVisible = ([ud objectForKey:DDPrefShowControls] == nil) ? YES : [ud boolForKey:DDPrefShowControls];
        self.modalPresentationStyle = UIModalPresentationFullScreen;
    }
    return self;
}

- (void)dealloc {
    [_pollTimer invalidate];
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

    // 4. Virtual controls + top bar.
    [self buildControls];
    [self buildTopBar];
    [self buildLogDrawer];
    [self buildBootOverlay];

    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(onLogUpdated)
                                               name:DDLogUpdatedNotification object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(onGameDidExit:)
                                               name:DDGameDidExitNotification object:nil];
    [self onLogUpdated];
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    if (@available(iOS 16.0, *)) {
        UIWindowScene *scene = self.view.window.windowScene;
        if (scene) {
            UIWindowSceneGeometryPreferencesIOS *prefs =
                [[UIWindowSceneGeometryPreferencesIOS alloc] initWithInterfaceOrientations:UIInterfaceOrientationMaskLandscape];
            [scene requestGeometryUpdateWithPreferences:prefs errorHandler:^(NSError *err) {
                DDLogf(@"[UI] Landscape orientation request note: %@", err.localizedDescription);
            }];
        }
        [self setNeedsUpdateOfSupportedInterfaceOrientations];
    }
    if (!self.launchStarted) {
        self.launchStarted = YES;
        [self startPollTimer];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(150 * NSEC_PER_MSEC)),
                       dispatch_get_main_queue(), ^{
            NSError *err = nil;
            if (!DDLaunchMinecraft(self.versionId, self.account, self.backend, &err)) {
                [self showFailure:err.localizedDescription ?: @"Không thể khởi chạy Minecraft."];
            } else {
                self.bootStatus.text = @"JVM 25 đang khởi động · Đang chờ cửa sổ SDL3 / MoltenVK...";
            }
        });
    }
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    if (self.adoptedSDLView && self.adoptedSDLView.superview == self.surfaceHost) {
        self.adoptedSDLView.frame = self.surfaceHost.bounds;
    }
}

- (void)buildControls {
    self.controlsContainer = [[DDPassthroughView alloc] initWithFrame:CGRectZero];
    self.controlsContainer.translatesAutoresizingMaskIntoConstraints = NO;
    self.controlsContainer.backgroundColor = UIColor.clearColor;
    self.controlsContainer.userInteractionEnabled = YES;
    self.controlsContainer.hidden = !self.controlsVisible;
    [self.view addSubview:self.controlsContainer];
    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [self.controlsContainer.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor],
        [self.controlsContainer.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor],
        [self.controlsContainer.topAnchor constraintEqualToAnchor:safe.topAnchor constant:44],
        [self.controlsContainer.bottomAnchor constraintEqualToAnchor:safe.bottomAnchor],
    ]];

    // Left D-pad
    UIView *dpad = [[DDPassthroughView alloc] initWithFrame:CGRectZero];
    dpad.translatesAutoresizingMaskIntoConstraints = NO;
    [self.controlsContainer addSubview:dpad];
    CGFloat sz = 52, gap = 6;
    [NSLayoutConstraint activateConstraints:@[
        [dpad.leadingAnchor constraintEqualToAnchor:self.controlsContainer.leadingAnchor constant:12],
        [dpad.bottomAnchor constraintEqualToAnchor:self.controlsContainer.bottomAnchor constant:-12],
        [dpad.widthAnchor constraintEqualToConstant:sz * 3 + gap * 2],
        [dpad.heightAnchor constraintEqualToConstant:sz * 3 + gap * 2],
    ]];

    void (^place)(UIView *, DDVirtualButton *, int, int) = ^(UIView *parent, DDVirtualButton *b, int col, int row) {
        b.translatesAutoresizingMaskIntoConstraints = NO;
        [parent addSubview:b];
        [NSLayoutConstraint activateConstraints:@[
            [b.leadingAnchor constraintEqualToAnchor:parent.leadingAnchor constant:col * (sz + gap)],
            [b.topAnchor constraintEqualToAnchor:parent.topAnchor constant:row * (sz + gap)],
            [b.widthAnchor constraintEqualToConstant:sz],
            [b.heightAnchor constraintEqualToConstant:sz],
        ]];
    };

    place(dpad, [[DDVirtualButton alloc] initWithTitle:@"W" scancode:26 mouseButton:0], 1, 0);
    place(dpad, [[DDVirtualButton alloc] initWithTitle:@"A" scancode:4 mouseButton:0], 0, 1);
    DDVirtualButton *sneak = [[DDVirtualButton alloc] initWithTitle:@"SNK" scancode:225 mouseButton:0];
    sneak.toggleMode = YES;
    place(dpad, sneak, 1, 1);
    place(dpad, [[DDVirtualButton alloc] initWithTitle:@"D" scancode:7 mouseButton:0], 2, 1);
    place(dpad, [[DDVirtualButton alloc] initWithTitle:@"S" scancode:22 mouseButton:0], 1, 2);
    DDVirtualButton *sprint = [[DDVirtualButton alloc] initWithTitle:@"RUN" scancode:224 mouseButton:0];
    sprint.toggleMode = YES;
    place(dpad, sprint, 0, 0);

    // Right action pad
    UIView *rpad = [[DDPassthroughView alloc] initWithFrame:CGRectZero];
    rpad.translatesAutoresizingMaskIntoConstraints = NO;
    [self.controlsContainer addSubview:rpad];
    [NSLayoutConstraint activateConstraints:@[
        [rpad.trailingAnchor constraintEqualToAnchor:self.controlsContainer.trailingAnchor constant:-12],
        [rpad.bottomAnchor constraintEqualToAnchor:self.controlsContainer.bottomAnchor constant:-12],
        [rpad.widthAnchor constraintEqualToConstant:sz * 3 + gap * 2],
        [rpad.heightAnchor constraintEqualToConstant:sz * 3 + gap * 2],
    ]];
    place(rpad, [[DDVirtualButton alloc] initWithTitle:@"ATK" scancode:0 mouseButton:1], 0, 1);
    place(rpad, [[DDVirtualButton alloc] initWithTitle:@"USE" scancode:0 mouseButton:3], 2, 1);
    place(rpad, [[DDVirtualButton alloc] initWithTitle:@"JMP" scancode:44 mouseButton:0], 1, 2);
    place(rpad, [[DDVirtualButton alloc] initWithTitle:@"INV" scancode:8 mouseButton:0], 1, 0);
    place(rpad, [[DDVirtualButton alloc] initWithTitle:@"Q" scancode:20 mouseButton:0], 2, 2);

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
        hb.titleLabel.font = [UIFont monospacedDigitSystemFontOfSize:11 weight:UIFontWeightMedium];
        [hotbar addArrangedSubview:hb];
    }
    [self.controlsContainer addSubview:hotbar];
    [NSLayoutConstraint activateConstraints:@[
        [hotbar.centerXAnchor constraintEqualToAnchor:self.controlsContainer.centerXAnchor],
        [hotbar.bottomAnchor constraintEqualToAnchor:self.controlsContainer.bottomAnchor constant:-8],
        [hotbar.heightAnchor constraintEqualToConstant:30],
        [hotbar.widthAnchor constraintEqualToConstant:290],
    ]];
}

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
        weakSelf.controlsContainer.hidden = !weakSelf.controlsVisible;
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
    [self.bootCloseBtn setTitle:@"Quay lại launcher" forState:UIControlStateNormal];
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

// Allow taps on empty areas of controlsContainer to pass through to touchSurface.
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
            DDLogf(@"[SDL3] Adopting %@ view into surfaceHost", cls);
            [sdlView removeFromSuperview];
            sdlView.frame = self.surfaceHost.bounds;
            sdlView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
            sdlView.userInteractionEnabled = NO;
            [self.surfaceHost insertSubview:sdlView atIndex:0];
            self.adoptedSDLView = sdlView;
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
    [self showFailure:[NSString stringWithFormat:@"Tiến trình JVM đã kết thúc (mã %ld). Kiểm tra log bên dưới.", (long)code]];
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
