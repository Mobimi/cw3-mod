#pragma once
#import <UIKit/UIKit.h>

/// DeepSeek Mod CW3 — standalone panel.
/// Adds one draggable floating button to the host window; tapping it slides the
/// DS3 panel in from the right. Nothing in CW3MenuUI is modified.
@interface DS3PanelUI : NSObject

+ (instancetype)shared;

- (void)attachToWindow:(UIWindow *)window;
- (void)openPanel;
- (void)closePanel;
- (void)refreshIfVisible;

@end
