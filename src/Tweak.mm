#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import "CW3Logger.h"
#import "CW3Config.h"
#import "CW3Hooks.h"
#import "CW3MenuUI.h"
#import "DS3PanelUI.h"
#import "DS3Exploits.h"
#import "DS3Link.h"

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

static BOOL cw3_hookClassMethod(const char *className, SEL sel, IMP newImp, IMP *outOrig, NSString *detail) {
    Class cls = objc_getClass(className);
    if (!cls) return NO;
    Method m = class_getClassMethod(cls, sel);
    if (!m) return NO;
    IMP orig = method_setImplementation(m, newImp);
    if (outOrig) *outOrig = orig;
    [[CW3Logger shared] recordHook:[NSString stringWithFormat:@"+%s::%@", className, NSStringFromSelector(sel)]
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
            [[DS3PanelUI shared] attachToWindow:win];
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

// 2. bzGameMainView::mainLoop (Instant Mana + GameSpeed + Combat/Turret/Army Tick)
static void (*orig_mainLoop)(id, SEL) = nullptr;
static void hook_mainLoop(id self, SEL _cmd) {
    [[CW3Hooks shared] onMainLoopBeforeTick:self];
    if (orig_mainLoop) orig_mainLoop(self, _cmd);
    [[CW3Hooks shared] onMainLoopAfterTick:self];
}

// 3. bzAniSprite::update: (Skip Animation — fast direct ivar lookup for `loop` at +0x2c)
static ptrdiff_t g_aniLoopIvarOff = -1;
static void (*orig_aniUpdate)(id, SEL, float) = nullptr;
static void hook_aniUpdate(id self, SEL _cmd, float dt) {
    if ([CW3Config shared].skipAnimation) {
        if (g_aniLoopIvarOff < 0) {
            Ivar iv = class_getInstanceVariable(object_getClass(self), "loop");
            g_aniLoopIvarOff = iv ? ivar_getOffset(iv) : 0x2c;
        }
        bool isLoop = *(bool *)((uintptr_t)(__bridge void *)self + (uintptr_t)g_aniLoopIvarOff);
        if (!isLoop) {
            if (orig_aniUpdate) orig_aniUpdate(self, _cmd, 999.0f);
            return;
        }
    }
    if (orig_aniUpdate) orig_aniUpdate(self, _cmd, dt);
}

// 4. ClinetConnector::Send:length: & OnError
static void (*orig_sockSend)(id, SEL, const void *, int) = nullptr;
static void hook_sockSend(id self, SEL _cmd, const void *buf, int len) {
    [[DS3Exploits shared] noteOutgoingPacket:self bytes:buf length:len];
    if ([CW3Config shared].verboseNetLog) {
        if (buf && len > 0) {
            const uint8_t *b = (const uint8_t *)buf;
            int n = len < 12 ? len : 12;
            NSMutableString *hex = [NSMutableString stringWithCapacity:n * 3];
            for (int i = 0; i < n; i++) [hex appendFormat:@"%02x ", b[i]];
            CW3LogNet(@"SOCK", @"Send(len=%d): %@", len, hex);
        } else {
            CW3LogNet(@"SOCK", @"Send(len=%d)", len);
        }
    }
    if (orig_sockSend) orig_sockSend(self, _cmd, buf, len);
}

static void (*orig_sockError)(id, SEL) = nullptr;
static void hook_sockError(id self, SEL _cmd) {
    CW3LogErr(@"SOCK", @"ClinetConnector::OnError triggered");
    if (orig_sockError) orig_sockError(self, _cmd);
}

// 4b. +[NSJSONSerialization dataWithJSONObject:options:error:] (outgoing request capture).
// The game speaks JSON over HTTP (ClinetConnector::Send is dead code), so this is the
// only place that sees every request body the client is about to send.
static id (*orig_jsonData)(id, SEL, id, NSJSONWritingOptions, NSError **) = nullptr;
static id hook_jsonData(id self, SEL _cmd, id obj, NSJSONWritingOptions opt, NSError **error) {
    id data = orig_jsonData ? orig_jsonData(self, _cmd, obj, opt, error) : nil;
    if (data && [obj isKindOfClass:[NSDictionary class]]) {
        @try {
            [[DS3Exploits shared] noteOutgoingDict:(NSDictionary *)obj bytes:(NSData *)data];
        } @catch (NSException *ignored) {}
    }
    return data;
}

// 5. +[NSJSONSerialization JSONObjectWithData:options:error:] (Server reward response X-ray logger)
static id (*orig_jsonObject)(id, SEL, NSData *, NSJSONReadingOptions, NSError **) = nullptr;
static __thread BOOL t_inJsonHook = NO;
static id hook_jsonObject(id self, SEL _cmd, NSData *data, NSJSONReadingOptions opt, NSError **error) {
    id obj = orig_jsonObject ? orig_jsonObject(self, _cmd, data, opt, error) : nil;
    if (t_inJsonHook || ![obj isKindOfClass:[NSDictionary class]]) return obj;
    t_inJsonHook = YES;
    @try {
        NSDictionary *raw = (NSDictionary *)obj;
        // Track real balances before the display-only wallet/daily rewrite poisons diagnostics.
        [[DS3Exploits shared] noteServerDict:raw];
        obj = [[DS3Exploits shared] rewriteServerDict:raw];
        NSDictionary *d = (NSDictionary *)obj;
        if (d[@"result"] || d[@"money"] || d[@"gold"] || d[@"crystal"] || d[@"crytal"] || d[@"redcry"] ||
            d[@"piece"] || d[@"rwdtype"] || d[@"game"] || d[@"floor"] || d[@"getmoney"] ||
            d[@"p_crystal"] || d[@"score"] || d[@"score1"] || d[@"input_gold"] ||
            d[@"epoint"] || d[@"npoint"] || d[@"hpoint"] || d[@"qstpoint"]) {
            NSMutableString *summary = [NSMutableString string];
            if (d[@"result"])         [summary appendFormat:@"result=%@ ", d[@"result"]];
            if (d[@"gold"])           [summary appendFormat:@"gold=%@ ", d[@"gold"]];
            if (d[@"input_gold"])     [summary appendFormat:@"inGold=%@ ", d[@"input_gold"]];
            if (d[@"goldup"])         [summary appendFormat:@"goldUp=%@ ", d[@"goldup"]];
            if (d[@"input_playtime"]) [summary appendFormat:@"inTime=%@ ", d[@"input_playtime"]];
            if (d[@"input_stage"])    [summary appendFormat:@"inStg=%@ ", d[@"input_stage"]];
            if (d[@"getmoney"])       [summary appendFormat:@"getmoney=%@ ", d[@"getmoney"]];
            if (d[@"money"])          [summary appendFormat:@"money=%@ ", d[@"money"]];
            if (d[@"crystal"] || d[@"crytal"]) [summary appendFormat:@"crystal=%@ ", d[@"crystal"] ?: d[@"crytal"]];
            if (d[@"redcry"])         [summary appendFormat:@"purple=%@ ", d[@"redcry"]];
            if (d[@"epoint"] || d[@"npoint"] || d[@"hpoint"])
                [summary appendFormat:@"daily=[%@,%@,%@] ", d[@"epoint"] ?: @0, d[@"npoint"] ?: @0, d[@"hpoint"] ?: @0];
            if (d[@"qstpoint"])        [summary appendFormat:@"questPt=%@ ", d[@"qstpoint"]];
            if (d[@"p_money"])        [summary appendFormat:@"p_money=%@ ", d[@"p_money"]];
            if (d[@"p_crystal"])      [summary appendFormat:@"p_cry=%@ ", d[@"p_crystal"]];
            if (d[@"score"])          [summary appendFormat:@"score=%@ ", d[@"score"]];
            if (d[@"score1"])         [summary appendFormat:@"scores=[%@,%@,%@,%@,%@,%@] ", d[@"score1"], d[@"score2"] ?: @0, d[@"score3"] ?: @0, d[@"score4"] ?: @0, d[@"score5"] ?: @0, d[@"score6"] ?: @0];
            if (d[@"floor"])          [summary appendFormat:@"floor=%@/%@ ", d[@"floor"], d[@"poss_floor"] ?: @"?"];
            if (d[@"piece"]) {
                NSString *ps = [NSString stringWithFormat:@"%@", d[@"piece"]];
                if (ps.length > 48) {
                    NSArray<NSString *> *parts = [ps componentsSeparatedByString:@","];
                    NSInteger sum = 0, nz = 0;
                    for (NSString *p in parts) {
                        NSInteger v = [p integerValue];
                        if (v > 0) { sum += v; nz++; }
                    }
                    [summary appendFormat:@"pieces=%ld(slots:%ld) ", (long)sum, (long)nz];
                } else {
                    [summary appendFormat:@"piece=%@ ", ps];
                }
            }
            if (d[@"rwdtype"])    [summary appendFormat:@"rwd=%@:%@ ", d[@"rwdtype"], d[@"rwvalue"]];
            if (d[@"isgold"])     [summary appendFormat:@"isgold=%@ ", d[@"isgold"]];
            if (d[@"ismed"])      [summary appendFormat:@"ismed=%@ ", d[@"ismed"]];
            if (d[@"clist"]) {
                NSString *cs = [NSString stringWithFormat:@"%@", d[@"clist"]];
                [summary appendFormat:@"clistLen=%lu ", (unsigned long)cs.length];
            }
            if (d[@"game"] && [d[@"game"] isKindOfClass:[NSDictionary class]]) {
                NSDictionary *g = d[@"game"];
                if (g[@"money"])   [summary appendFormat:@"game.money=%@ ", g[@"money"]];
                if (g[@"crystal"]) [summary appendFormat:@"game.cry=%@ ", g[@"crystal"]];
            } else if (d[@"game"]) {
                NSString *gs = [NSString stringWithFormat:@"%@", d[@"game"]];
                if (gs.length > 140) gs = [gs substringToIndex:140];
                [summary appendFormat:@"game=%@ ", gs];
            }
            if (summary.length == 0 || [CW3Config shared].verboseNetLog) {
                NSString *raw = data ? [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] : @"";
                if (raw.length > 220) raw = [raw substringToIndex:220];
                [summary appendFormat:@"raw=%@", raw];
            }
            CW3LogNet(@"SVR", @"%@", summary);
        }
    } @catch (NSException *ignored) {}
    t_inJsonHook = NO;
    return obj;
}

__attribute__((constructor))
static void cw3client_init(void) {
    @autoreleasepool {
        [[CW3Logger shared] setup];
        [[CW3Config shared] load];
        [[DS3Link shared] start];   // local MCP link: HTTP on 8791 + UDP beacon 8792

        cw3_hookMethod("BrickKeeperAppDelegate", @selector(applicationDidFinishLaunching:),
                       (IMP)hook_didFinishLaunching, (IMP *)&orig_didFinishLaunching, @"Menu attach");
        cw3_hookMethod("bzGameMainView", @selector(mainLoop),
                       (IMP)hook_mainLoop, (IMP *)&orig_mainLoop, @"GameSpeed + Combat/Turret tick");
        cw3_hookMethod("bzAniSprite", @selector(update:),
                       (IMP)hook_aniUpdate, (IMP *)&orig_aniUpdate, @"Skip Animation (fast ivar)");
        cw3_hookMethod("ClinetConnector", @selector(Send:length:),
                       (IMP)hook_sockSend, (IMP *)&orig_sockSend, @"Socket Send logger");
        cw3_hookMethod("ClinetConnector", @selector(OnError),
                       (IMP)hook_sockError, (IMP *)&orig_sockError, @"Socket Error logger");
        cw3_hookClassMethod("NSJSONSerialization", @selector(JSONObjectWithData:options:error:),
                            (IMP)hook_jsonObject, (IMP *)&orig_jsonObject, @"Server JSON reward logger");
        cw3_hookClassMethod("NSJSONSerialization", @selector(dataWithJSONObject:options:error:),
                            (IMP)hook_jsonData, (IMP *)&orig_jsonData, @"Outgoing request capture");

        [[NSNotificationCenter defaultCenter] addObserverForName:UIApplicationDidBecomeActiveNotification
                                                          object:nil
                                                           queue:[NSOperationQueue mainQueue]
                                                      usingBlock:^(NSNotification * _Nonnull note) {
            attachMenuIfPossible([UIApplication sharedApplication].delegate);
        }];

        CW3LogInfo(@"CTOR", @"CW3Client v3.0 ULTIMATE (No-Substrate Pure ObjC) initialized");
    }
}
