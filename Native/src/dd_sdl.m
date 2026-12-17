#import "dd_common.h"

#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#include <dlfcn.h>
#include <math.h>
#include <string.h>
#include <time.h>

#define DD_SDL_INIT_VIDEO 0x00000020u

enum {
    DD_SDL_KEY_DOWN     = 0x300,
    DD_SDL_KEY_UP       = 0x301,
    DD_SDL_TEXT_INPUT   = 0x303,
    DD_SDL_MOUSE_MOTION = 0x400,
    DD_SDL_BUTTON_DOWN  = 0x401,
    DD_SDL_BUTTON_UP    = 0x402,
    DD_SDL_MOUSE_WHEEL  = 0x403,
};

// SDL3 3.4 ABI event union (128 bytes).
typedef union {
    uint32_t type;
    struct {
        uint32_t type, reserved;
        uint64_t timestamp;
        uint32_t windowID, which;
        int32_t scancode;
        uint32_t key;
        uint16_t mod, raw;
        bool down, repeat;
    } key;
    struct {
        uint32_t type, reserved;
        uint64_t timestamp;
        uint32_t windowID;
        const char *text;
    } text;
    struct {
        uint32_t type, reserved;
        uint64_t timestamp;
        uint32_t windowID, which, state;
        float x, y, xrel, yrel;
    } motion;
    struct {
        uint32_t type, reserved;
        uint64_t timestamp;
        uint32_t windowID, which;
        uint8_t button;
        bool down;
        uint8_t clicks, padding;
        float x, y;
    } button;
    struct {
        uint32_t type, reserved;
        uint64_t timestamp;
        uint32_t windowID, which;
        float x, y;
        int32_t direction;
        float mouse_x, mouse_y;
        int32_t integer_x, integer_y;
    } wheel;
    uint8_t padding[128];
} DDSDLEvent;

static struct {
    void        *handle;
    int        (*GetVersion)(void);
    const char*(*GetError)(void);
    void       (*SetMainReady)(void);
    bool       (*Init)(uint32_t);
    const char*(*GetCurrentVideoDriver)(void);
    bool       (*PushEvent)(DDSDLEvent *);
    void      *(*GetKeyboardFocus)(void);
    void     **(*GetWindows)(int *);
    void       (*free_fn)(void *);
    uint32_t   (*GetWindowID)(void *);
    bool       (*GetWindowSize)(void *, int *, int *);
    bool       (*GetWindowRelativeMouseMode)(void *);
    void       (*WarpMouseInWindow)(void *, float, float);
    uint32_t   (*GetKeyFromScancode)(int32_t, uint16_t, bool);
    void       (*SetModState)(uint16_t);
} gSDL;

static void *gCachedWindow = NULL;
static uint16_t gSDLMods = 0;
static float gLastCursorX = 0.0f;
static float gLastCursorY = 0.0f;
static BOOL gKeyboardPatched = NO;

static uint64_t DDSDLNowNS(void) {
    return clock_gettime_nsec_np(CLOCK_UPTIME_RAW);
}

static void DDSDLSuppressAutoKeyboard(void) {
    if (gKeyboardPatched) return;
    // SDL_ENABLE_SCREEN_KEYBOARD=0 alone does not prevent UIKit from popping the
    // software keyboard when Minecraft focuses a text field (e.g. world search).
    // Attach an empty inputView to SDL's hidden UITextField so hardware keyboard
    // input still works while the on-screen keyboard is toggled explicitly.
    Class vc = NSClassFromString(@"SDL_uikitviewcontroller");
    SEL sel = NSSelectorFromString(@"startTextInput");
    Method method = vc ? class_getInstanceMethod(vc, sel) : NULL;
    Ivar ivar = vc ? class_getInstanceVariable(vc, "textField") : NULL;
    if (!method || !ivar) {
        DDLogf(@"[SDL3] Auto-keyboard hook skipped (class=%p method=%p ivar=%p)", vc, method, ivar);
        return;
    }
    bool (*orig)(id, SEL) = (bool (*)(id, SEL))method_getImplementation(method);
    IMP replacement = imp_implementationWithBlock(^bool(id selfObj) {
        UITextField *field = object_getIvar(selfObj, ivar);
        if ([field isKindOfClass:[UITextField class]] && !field.inputView) {
            field.inputView = [[UIView alloc] initWithFrame:CGRectZero];
        }
        return orig(selfObj, sel);
    });
    method_setImplementation(method, replacement);
    gKeyboardPatched = YES;
    DDLogf(@"[SDL3] Installed auto-keyboard suppression on SDL_uikitviewcontroller");
}

static void DDSDLBindSymbols(void *h) {
#define DD_SYM(field, name) gSDL.field = (__typeof__(gSDL.field))dlsym(h, name)
    DD_SYM(GetVersion, "SDL_GetVersion");
    DD_SYM(GetError, "SDL_GetError");
    DD_SYM(SetMainReady, "SDL_SetMainReady");
    DD_SYM(Init, "SDL_Init");
    DD_SYM(GetCurrentVideoDriver, "SDL_GetCurrentVideoDriver");
    DD_SYM(GetKeyboardFocus, "SDL_GetKeyboardFocus");
    DD_SYM(GetWindows, "SDL_GetWindows");
    DD_SYM(free_fn, "SDL_free");
    DD_SYM(GetWindowID, "SDL_GetWindowID");
    DD_SYM(GetWindowSize, "SDL_GetWindowSize");
    DD_SYM(GetWindowRelativeMouseMode, "SDL_GetWindowRelativeMouseMode");
    DD_SYM(WarpMouseInWindow, "SDL_WarpMouseInWindow");
    DD_SYM(GetKeyFromScancode, "SDL_GetKeyFromScancode");
    DD_SYM(SetModState, "SDL_SetModState");
    DD_SYM(PushEvent, "SDL_PushEvent");
#undef DD_SYM
}

BOOL DDSDLBootstrap(BOOL initVideoNow) {
    NSString *fw = DDResolvedFrameworksDir();
    if (!fw.length) {
        DDLogf(@"[SDL3] Frameworks directory missing");
        return NO;
    }
    NSString *path = [fw stringByAppendingPathComponent:@"libSDL3.dylib"];
    if (![NSFileManager.defaultManager fileExistsAtPath:path]) {
        DDLogf(@"[SDL3] Missing %@", path);
        return NO;
    }
    if (!gSDL.handle) {
        void *h = dlopen(path.UTF8String, RTLD_NOW | RTLD_LOCAL);
        if (!h) {
            DDLogf(@"[SDL3] dlopen failed: %s", dlerror() ?: "unknown");
            return NO;
        }
        gSDL.handle = h;
        DDSDLBindSymbols(h);
        DDSDLSuppressAutoKeyboard();
        if (gSDL.SetMainReady) {
            gSDL.SetMainReady();
            DDLogf(@"[SDL3] Loaded %@ and called SDL_SetMainReady()", DDSDLVersionString());
        } else {
            DDLogf(@"[SDL3] WARN: SDL_SetMainReady symbol missing");
        }
    }

    if (initVideoNow && gSDL.Init) {
        __block BOOL ok = NO;
        void (^run)(void) = ^{
            if (gSDL.Init(DD_SDL_INIT_VIDEO)) {
                const char *drv = gSDL.GetCurrentVideoDriver ? gSDL.GetCurrentVideoDriver() : "?";
                DDLogf(@"[SDL3] SDL_Init(VIDEO) OK (driver=%s)", drv ?: "?");
                ok = YES;
            } else {
                const char *err = gSDL.GetError ? gSDL.GetError() : "?";
                DDLogf(@"[SDL3] SDL_Init(VIDEO) failed: %s", err ?: "?");
            }
        };
        if (NSThread.isMainThread) {
            run();
        } else {
            dispatch_sync(dispatch_get_main_queue(), run);
        }
        return ok;
    }
    return YES;
}

NSString *DDSDLVersionString(void) {
    if (!gSDL.GetVersion) {
        NSString *fw = DDResolvedFrameworksDir();
        NSString *path = fw ? [fw stringByAppendingPathComponent:@"libSDL3.dylib"] : nil;
        if (!path || ![NSFileManager.defaultManager fileExistsAtPath:path]) {
            return @"not bundled";
        }
        return @"bundled (unloaded)";
    }
    int v = gSDL.GetVersion();
    return [NSString stringWithFormat:@"%d.%d.%d", v / 1000000, (v / 1000) % 1000, v % 1000];
}

static void *DDSDLActiveWindow(void) {
    if (!gSDL.PushEvent) {
        NSString *fw = DDResolvedFrameworksDir();
        if (!fw) return NULL;
        NSString *path = [fw stringByAppendingPathComponent:@"libSDL3.dylib"];
        void *h = dlopen(path.UTF8String, RTLD_NOLOAD | RTLD_LAZY);
        if (!h) return NULL;
        gSDL.handle = h;
        DDSDLBindSymbols(h);
        if (!gSDL.PushEvent) return NULL;
    }
    if (gSDL.GetKeyboardFocus) {
        void *focus = gSDL.GetKeyboardFocus();
        if (focus) gCachedWindow = focus;
    }
    if (gCachedWindow && gSDL.GetWindowID && gSDL.GetWindowID(gCachedWindow) != 0) {
        return gCachedWindow;
    }
    gCachedWindow = NULL;
    if (gSDL.GetWindows) {
        int count = 0;
        void **list = gSDL.GetWindows(&count);
        if (list && count > 0) {
            gCachedWindow = list[0];
        }
        if (list && gSDL.free_fn) gSDL.free_fn(list);
    }
    return (gCachedWindow && gSDL.GetWindowID && gSDL.GetWindowID(gCachedWindow) != 0) ? gCachedWindow : NULL;
}

BOOL DDSDLIsWindowReady(void) {
    return DDSDLActiveWindow() != NULL;
}

BOOL DDSDLIsMouseGrabbed(void) {
    void *w = DDSDLActiveWindow();
    if (!w || !gSDL.GetWindowRelativeMouseMode) return NO;
    return gSDL.GetWindowRelativeMouseMode(w) ? YES : NO;
}

BOOL DDSDLGetWindowSize(int *outW, int *outH) {
    void *w = DDSDLActiveWindow();
    if (!w || !gSDL.GetWindowSize) return NO;
    int ww = 0, wh = 0;
    if (!gSDL.GetWindowSize(w, &ww, &wh) || ww <= 0 || wh <= 0) return NO;
    if (outW) *outW = ww;
    if (outH) *outH = wh;
    return YES;
}

void DDSDLResetModifiers(void) {
    gSDLMods = 0;
    if (gSDL.SetModState) gSDL.SetModState(0);
}

BOOL DDSDLSendKey(int scancode, int action) {
    void *w = DDSDLActiveWindow();
    if (!w || scancode <= 0) return NO;
    bool down = (action != 0);

    static const uint16_t kModBits[8] = {
        0x0040, 0x0001, 0x0100, 0x0400, // LCtrl LShift LAlt LGui
        0x0080, 0x0002, 0x0200, 0x0800, // RCtrl RShift RAlt RGui
    };
    if (scancode >= 224 && scancode <= 231) {
        uint16_t bit = kModBits[scancode - 224];
        gSDLMods = down ? (uint16_t)(gSDLMods | bit) : (uint16_t)(gSDLMods & ~bit);
        if (gSDL.SetModState) gSDL.SetModState(gSDLMods);
    }

    DDSDLEvent e;
    memset(&e, 0, sizeof(e));
    e.key.type = down ? DD_SDL_KEY_DOWN : DD_SDL_KEY_UP;
    e.key.timestamp = DDSDLNowNS();
    e.key.windowID = gSDL.GetWindowID(w);
    e.key.scancode = scancode;
    e.key.key = gSDL.GetKeyFromScancode ? gSDL.GetKeyFromScancode(scancode, gSDLMods, true) : (uint32_t)scancode;
    e.key.mod = gSDLMods;
    e.key.down = down;
    e.key.repeat = (action == 2);
    return gSDL.PushEvent(&e) ? YES : NO;
}

BOOL DDSDLSendText(NSString *text) {
    void *w = DDSDLActiveWindow();
    if (!w || !text.length) return NO;

    // Ring buffer keeps UTF-8 pointers valid until the render thread polls SDL events.
    static char ring[256][64];
    static unsigned slot = 0;
    const char *utf8 = text.UTF8String;
    if (!utf8 || utf8[0] == '\0') return NO;
    char *dst = ring[slot++ % 256];
    strlcpy(dst, utf8, sizeof(ring[0]));

    DDSDLEvent e;
    memset(&e, 0, sizeof(e));
    e.text.type = DD_SDL_TEXT_INPUT;
    e.text.timestamp = DDSDLNowNS();
    e.text.windowID = gSDL.GetWindowID(w);
    e.text.text = dst;
    return gSDL.PushEvent(&e) ? YES : NO;
}

BOOL DDSDLSendMouseButton(int button, BOOL down) {
    void *w = DDSDLActiveWindow();
    if (!w || button < 1 || button > 5) return NO;

    DDSDLEvent e;
    memset(&e, 0, sizeof(e));
    e.button.type = down ? DD_SDL_BUTTON_DOWN : DD_SDL_BUTTON_UP;
    e.button.timestamp = DDSDLNowNS();
    e.button.windowID = gSDL.GetWindowID(w);
    e.button.button = (uint8_t)button;
    e.button.down = down ? true : false;
    e.button.clicks = 1;
    e.button.x = gLastCursorX;
    e.button.y = gLastCursorY;
    return gSDL.PushEvent(&e) ? YES : NO;
}

BOOL DDSDLSendCursorAbsolute(CGFloat normX, CGFloat normY) {
    void *w = DDSDLActiveWindow();
    if (!w) return NO;
    int ww = 0, wh = 0;
    if (!DDSDLGetWindowSize(&ww, &wh)) return NO;
    float x = (float)(fmax(0.0, fmin(1.0, normX)) * ww);
    float y = (float)(fmax(0.0, fmin(1.0, normY)) * wh);
    gLastCursorX = x;
    gLastCursorY = y;

    if (gSDL.WarpMouseInWindow) {
        gSDL.WarpMouseInWindow(w, x, y);
        return YES;
    }
    DDSDLEvent e;
    memset(&e, 0, sizeof(e));
    e.motion.type = DD_SDL_MOUSE_MOTION;
    e.motion.timestamp = DDSDLNowNS();
    e.motion.windowID = gSDL.GetWindowID(w);
    e.motion.x = x;
    e.motion.y = y;
    return gSDL.PushEvent(&e) ? YES : NO;
}

BOOL DDSDLSendCursorDelta(CGFloat dx, CGFloat dy) {
    void *w = DDSDLActiveWindow();
    if (!w) return NO;
    DDSDLEvent e;
    memset(&e, 0, sizeof(e));
    e.motion.type = DD_SDL_MOUSE_MOTION;
    e.motion.timestamp = DDSDLNowNS();
    e.motion.windowID = gSDL.GetWindowID(w);
    e.motion.xrel = (float)dx;
    e.motion.yrel = (float)dy;
    return gSDL.PushEvent(&e) ? YES : NO;
}

BOOL DDSDLSendWheel(CGFloat dx, CGFloat dy) {
    void *w = DDSDLActiveWindow();
    if (!w) return NO;
    DDSDLEvent e;
    memset(&e, 0, sizeof(e));
    e.wheel.type = DD_SDL_MOUSE_WHEEL;
    e.wheel.timestamp = DDSDLNowNS();
    e.wheel.windowID = gSDL.GetWindowID(w);
    e.wheel.x = (float)dx;
    e.wheel.y = (float)dy;
    e.wheel.mouse_x = gLastCursorX;
    e.wheel.mouse_y = gLastCursorY;
    e.wheel.integer_x = (int32_t)llround(dx);
    e.wheel.integer_y = (int32_t)llround(dy);
    return gSDL.PushEvent(&e) ? YES : NO;
}
