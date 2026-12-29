#import "DS3PanelUI.h"
#import "CW3MenuUI.h"
#import "DS3Exploits.h"

// Compatibility shim: all DS3 controls were merged into the unified Fluent menu
// inside CW3MenuUI. Only the background exploit loop is started here so Tweak.mm
// keeps working with zero duplicate floating buttons or panels.
@implementation DS3PanelUI

+ (instancetype)shared {
    static DS3PanelUI *inst;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ inst = [[DS3PanelUI alloc] init]; });
    return inst;
}

- (void)attachToWindow:(UIWindow *)window {
    (void)window;
    [[DS3Exploits shared] start];
}

- (void)openPanel {
    [[CW3MenuUI shared] setMenuOpen:YES];
}

- (void)closePanel {
    [[CW3MenuUI shared] setMenuOpen:NO];
}

- (void)refreshIfVisible {
    // CW3MenuUI refreshes visible telemetry automatically.
}

@end
