#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import "CW3Logger.h"
#import "CW3Config.h"
#import "CW3Hooks.h"
#import "CW3MenuUI.h"

// ============================================================================
// Pure Objective-C runtime swizzling (Zero CydiaSubstrate / Works on ESign & JB)
// ============================================================================

static BOOL cw3_hookMethod(const char *className, SEL sel, IMP newImp, IMP *outOrig, NSString *detail) {
    Class cls = objc_getClass(className);
    if (!cls) {
        [[CW3Logger shared] recordHook:[NSString stringWithFormat:@"%s::%@", className, NSStringFromSelector(sel)]
                               address:0
                                    ok:NO
                                detail:@"Class not found"];
        return NO;
    }
    Method m = class_getInstanceMethod(cls, sel);
    if (!m) {
        [[CW3Logger shared] recordHook:[NSString stringWithFormat:@"%s::%@", className, NSStringFromSelector(sel)]
                               address:0
                                    ok:NO
                                detail:@"Method not found"];
        return NO;
    }
    IMP orig = method_setImplementation(m, newImp);
    if (outOrig) *outOrig = orig;
    [[CW3Logger shared] recordHook:[NSString stringWithFormat:@"%s::%@", className, NSStringFromSelector(sel)]
                           address:(uintptr_t)orig
                                ok:(orig != nullptr)
                            detail:detail];
    return orig != nullptr;
}

static void attachMenuIfPossible(id appDelegate) {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        UIWindow *win = nil;
        if (appDelegate) {
            @try { win = [appDelegate valueForKey:@"window"]; } @catch (NSException *ignored) {}
        }
        if (!win) {
            win = [UIApplication sharedApplication].keyWindow;
        }
        if (!win) {
            for (UIWindow *w in [UIApplication sharedApplication].windows) {
                if (w.isKeyWindow || !w.hidden) { win = w; break; }
            }
        }
        if (win) {
            [[CW3MenuUI shared] attachToWindow:win];
        } else {
            CW3LogWarn(@"UI", @"Window not ready yet; will retry on DidBecomeActive");
        }
    });
}

// 1. BrickKeeperAppDelegate::applicationDidFinishLaunching:
static void (*orig_didFinishLaunching)(id, SEL, UIApplication *) = nullptr;
static void hook_didFinishLaunching(id self, SEL _cmd, UIApplication *application) {
    if (orig_didFinishLaunching) orig_didFinishLaunching(self, _cmd, application);
    CW3LogHook(@"APP", @"BrickKeeperAppDelegate::applicationDidFinishLaunching:");
    attachMenuIfPossible(self);
}

// 2. bzGameMainView::mainLoop (Instant Mana + GameSpeed + Combat Tick)
static void (*orig_mainLoop)(id, SEL) = nullptr;
static void hook_mainLoop(id self, SEL _cmd) {
    [[CW3Hooks shared] onMainLoopBeforeTick:self];
    if (orig_mainLoop) orig_mainLoop(self, _cmd);
    [[CW3Hooks shared] onMainLoopAfterTick:self];
}

// 3. bzAniSprite::update: (Skip Animation)
static void (*orig_aniUpdate)(id, SEL, float) = nullptr;
static void hook_aniUpdate(id self, SEL _cmd, float dt) {
    if ([CW3Config shared].skipAnimation) {
        BOOL loop = NO;
        @try { loop = [[self valueForKey:@"loop"] boolValue]; } @catch (NSException *ignored) {}
        if (!loop) {
            if (orig_aniUpdate) orig_aniUpdate(self, _cmd, 999.0f);
            return;
        }
    }
    if (orig_aniUpdate) orig_aniUpdate(self, _cmd, dt);
}

// 4. ClinetConnector::Send:length: & OnError
static void (*orig_sockSend)(id, SEL, const void *, int) = nullptr;
static void hook_sockSend(id self, SEL _cmd, const void *buf, int len) {
    if ([CW3Config shared].verboseNetLog) {
        CW3LogNet(@"SOCK", @"ClinetConnector::Send(len=%d)", len);
    }
    if (orig_sockSend) orig_sockSend(self, _cmd, buf, len);
}

static void (*orig_sockError)(id, SEL) = nullptr;
static void hook_sockError(id self, SEL _cmd) {
    CW3LogErr(@"SOCK", @"ClinetConnector::OnError triggered");
    if (orig_sockError) orig_sockError(self, _cmd);
}

__attribute__((constructor))
static void cw3client_init(void) {
    @autoreleasepool {
        [[CW3Logger shared] setup];
        [[CW3Config shared] load];

        cw3_hookMethod("BrickKeeperAppDelegate", @selector(applicationDidFinishLaunching:),
                       (IMP)hook_didFinishLaunching, (IMP *)&orig_didFinishLaunching, @"Menu attach");
        cw3_hookMethod("bzGameMainView", @selector(mainLoop),
                       (IMP)hook_mainLoop, (IMP *)&orig_mainLoop, @"GameSpeed + Combat tick");
        cw3_hookMethod("bzAniSprite", @selector(update:),
                       (IMP)hook_aniUpdate, (IMP *)&orig_aniUpdate, @"Skip Animation");
        cw3_hookMethod("ClinetConnector", @selector(Send:length:),
                       (IMP)hook_sockSend, (IMP *)&orig_sockSend, @"Socket Send logger");
        cw3_hookMethod("ClinetConnector", @selector(OnError),
                       (IMP)hook_sockError, (IMP *)&orig_sockError, @"Socket Error logger");

        // Fallback observer in case launch hook fired before dylib constructor
        [[NSNotificationCenter defaultCenter] addObserverForName:UIApplicationDidBecomeActiveNotification
                                                          object:nil
                                                           queue:[NSOperationQueue mainQueue]
                                                      usingBlock:^(NSNotification * _Nonnull note) {
            attachMenuIfPossible([UIApplication sharedApplication].delegate);
        }];

        CW3LogInfo(@"CTOR", @"CW3Client (No-Substrate Pure ObjC) initialized cleanly");
    }
}
