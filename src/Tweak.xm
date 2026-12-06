#import <UIKit/UIKit.h>
#import "CW3Logger.h"
#import "CW3Config.h"
#import "CW3Hooks.h"
#import "CW3MenuUI.h"

@interface BrickKeeperAppDelegate : NSObject
@end

@interface bzAniSprite : NSObject
@end

@interface ClinetConnector : NSObject
@end

// ============================================================================
// 1. App Launch -> Attach Floating Menu Overlay
// ============================================================================
%hook BrickKeeperAppDelegate

- (void)applicationDidFinishLaunching:(UIApplication *)application {
    %orig;
    CW3LogHook(@"APP", @"BrickKeeperAppDelegate::applicationDidFinishLaunching:");
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        UIWindow *win = [self valueForKey:@"window"];
        if (!win) {
            win = [UIApplication sharedApplication].keyWindow;
        }
        [[CW3MenuUI shared] attachToWindow:win];
    });
}

%end

// ============================================================================
// 2. Skip Animation -> Accelerate non-looping bzAniSprite updates
// ============================================================================
%hook bzAniSprite

- (void)update:(float)dt {
    if ([CW3Config shared].skipAnimation) {
        BOOL loop = NO;
        @try {
            loop = [[self valueForKey:@"loop"] boolValue];
        } @catch (NSException *ignored) { (void)ignored; }
        if (!loop) {
            %orig(999.0f);
            return;
        }
    }
    %orig(dt);
}

%end

// ============================================================================
// 3. Network Diagnostics -> Log ClinetConnector traffic when Verbose Net Log is ON
// ============================================================================
%hook ClinetConnector

- (void)Send:(const void *)buf length:(int)len {
    if ([CW3Config shared].verboseNetLog) {
        CW3LogNet(@"SOCK", @"ClinetConnector::Send(len=%d)", len);
    }
    %orig(buf, len);
}

- (void)OnError {
    CW3LogErr(@"SOCK", @"ClinetConnector::OnError triggered");
    %orig;
}

%end

// ============================================================================
// 4. Constructor -> Initialize Logger (Documents/logs/), Config, and Native Hooks
// ============================================================================
%ctor {
    @autoreleasepool {
        [[CW3Logger shared] setup];
        [[CW3Config shared] load];
        [[CW3Hooks shared] installNativeHooks];
        [[CW3Logger shared] recordHook:@"ObjC:BrickKeeperAppDelegate" address:0 ok:YES detail:@"Menu attach"];
        [[CW3Logger shared] recordHook:@"ObjC:bzAniSprite::update:" address:0 ok:YES detail:@"Skip Animation"];
        [[CW3Logger shared] recordHook:@"ObjC:ClinetConnector" address:0 ok:YES detail:@"Socket Error/Net logger"];
        CW3LogInfo(@"CTOR", @"CW3Client initialized cleanly");
    }
}
