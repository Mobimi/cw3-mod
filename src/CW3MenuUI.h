#pragma once
#import <UIKit/UIKit.h>

@interface CW3MenuUI : NSObject

+ (instancetype)shared;

/// Attach floating pill & overlay panel to the active key window.
- (void)attachToWindow:(UIWindow *)window;

/// Toggle the main menu panel open/closed.
- (void)toggleMenu;

/// Explicitly open or close the main menu panel.
- (void)setMenuOpen:(BOOL)open;

@end
