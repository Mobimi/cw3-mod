#pragma once
#import <UIKit/UIKit.h>

typedef NS_ENUM(NSInteger, CW3FluentButtonStyle) {
    CW3FluentButtonStylePrimary = 0,
    CW3FluentButtonStyleSecondary,
    CW3FluentButtonStyleSuccess,
    CW3FluentButtonStyleWarning,
    CW3FluentButtonStyleDanger
};

/// Exact theme palette ported from Mobimi/Fluent-quality-and-optimized (src/Themes/*.lua).
@interface CW3FluentTheme : NSObject

@property (nonatomic, copy, readonly) NSString *name;
@property (nonatomic, assign, readonly) BOOL isLight;
@property (nonatomic, strong, readonly) UIColor *accent;
@property (nonatomic, strong, readonly) UIColor *acrylicMain;
@property (nonatomic, strong, readonly) UIColor *acrylicBorder;
@property (nonatomic, strong, readonly) UIColor *gradientTop;
@property (nonatomic, strong, readonly) UIColor *gradientBottom;
@property (nonatomic, strong, readonly) UIColor *titleBarLine;
@property (nonatomic, strong, readonly) UIColor *sidebarBg;
@property (nonatomic, strong, readonly) UIColor *tabActiveBg;
@property (nonatomic, strong, readonly) UIColor *elementBg;
@property (nonatomic, strong, readonly) UIColor *elementBorder;
@property (nonatomic, strong, readonly) UIColor *toggleOffTrack;
@property (nonatomic, strong, readonly) UIColor *toggleOffBorder;
@property (nonatomic, strong, readonly) UIColor *toggleThumbOff;
@property (nonatomic, strong, readonly) UIColor *toggleThumbOn;
@property (nonatomic, strong, readonly) UIColor *sliderRail;
@property (nonatomic, strong, readonly) UIColor *text;
@property (nonatomic, strong, readonly) UIColor *subText;
@property (nonatomic, strong, readonly) UIColor *consoleBg;
@property (nonatomic, strong, readonly) UIColor *consoleText;

+ (NSArray<NSString *> *)allThemeNames;
+ (instancetype)themeAtIndex:(NSInteger)index;

@end

/// Custom Fluent pill toggle matching src/Elements/Toggle.lua (38x20 rounded pill + spring thumb).
@interface CW3FluentToggleSwitch : UIControl

@property (nonatomic, assign, getter=isOn) BOOL on;
- (void)setOn:(BOOL)on animated:(BOOL)animated;
- (void)applyTheme:(CW3FluentTheme *)theme;

@end

@class CW3FluentPage;

/// Sidebar tab item descriptor for CW3FluentWindow.
@interface CW3FluentTabItem : NSObject

@property (nonatomic, copy) NSString *glyph;
@property (nonatomic, copy) NSString *title;
@property (nonatomic, copy) void (^builder)(CW3FluentPage *page);

+ (instancetype)itemWithGlyph:(NSString *)glyph
                        title:(NSString *)title
                      builder:(void (^)(CW3FluentPage *page))builder;

@end

/// Scrollable right-hand content builder exposing Fluent UI components.
@interface CW3FluentPage : NSObject

@property (nonatomic, strong, readonly) UIScrollView *scrollView;
@property (nonatomic, strong, readonly) CW3FluentTheme *theme;
@property (nonatomic, assign, readonly) CGFloat width;
@property (nonatomic, assign) CGFloat cursorY;

- (instancetype)initWithScrollView:(UIScrollView *)scrollView theme:(CW3FluentTheme *)theme;

- (void)addSection:(NSString *)title subtitle:(NSString *)subtitle;
- (UILabel *)addParagraph:(NSString *)title body:(NSString *)body mono:(BOOL)mono;
- (UITextView *)addTextConsole:(NSString *)initialText height:(CGFloat)height;
- (CW3FluentToggleSwitch *)addToggle:(NSString *)title
                                desc:(NSString *)desc
                               value:(BOOL)value
                            onChange:(void (^)(BOOL on))onChange;
- (UITextField *)addNumberInput:(NSString *)title
                           desc:(NSString *)desc
                            min:(double)minVal
                            max:(double)maxVal
                   allowDecimal:(BOOL)allowDecimal
                          value:(double)value
                           unit:(NSString *)unit
                       onChange:(void (^)(double value))onChange;
- (UITextField *)addNumberInput:(NSString *)title
                           desc:(NSString *)desc
                            min:(double)minVal
                            max:(double)maxVal
                   allowDecimal:(BOOL)allowDecimal
                          value:(double)value
                           unit:(NSString *)unit
                    actionTitle:(NSString *)actionTitle
                    actionStyle:(CW3FluentButtonStyle)actionStyle
                       onChange:(void (^)(double value))onChange
                       onAction:(void (^)(double value))onAction;
- (void)addPicker:(NSString *)title
             desc:(NSString *)desc
          options:(NSArray<NSString *> *)options
    selectedIndex:(NSInteger)selectedIndex
         onChange:(void (^)(NSInteger index))onChange;
- (UIButton *)addButton:(NSString *)title
                   desc:(NSString *)desc
                  style:(CW3FluentButtonStyle)style
                  onTap:(void (^)(void))onTap;
- (void)addButtonRow:(NSArray<NSString *> *)titles
              styles:(NSArray<NSNumber *> *)styles
             actions:(NSArray<void (^)(void)> *)actions;
- (void)addCustomView:(UIView *)view height:(CGFloat)height;
- (void)finalizeLayout;

/// Shared number formatter (en_US grouping, integers or 1 decimal).
+ (NSString *)formatValue:(double)value step:(double)step unit:(NSString *)unit;

@end

/// Acrylic Fluent window shell with draggable title bar, left sidebar tab rail,
/// animated vertical active indicator, responsive portrait/landscape sizing, and toasts.
@interface CW3FluentWindow : UIView

@property (nonatomic, strong, readonly) CW3FluentTheme *theme;
@property (nonatomic, assign, readonly) BOOL acrylicEnabled;
@property (nonatomic, assign, readonly) NSInteger selectedTabIndex;
@property (nonatomic, strong, readonly) UIScrollView *contentScroll;
@property (nonatomic, copy) void (^onCloseRequested)(void);
@property (nonatomic, copy) void (^onMinimizeRequested)(void);
@property (nonatomic, copy) void (^onTabChanged)(NSInteger index);
@property (nonatomic, copy) void (^onPositionChanged)(CGPoint center);

- (instancetype)initWithTitle:(NSString *)title
                         tabs:(NSArray<CW3FluentTabItem *> *)tabs
                        theme:(CW3FluentTheme *)theme
                      acrylic:(BOOL)acrylic;

- (void)layoutForHostBounds:(CGRect)hostBounds safeInsets:(UIEdgeInsets)insets;
- (void)clampToHostBounds:(CGRect)hostBounds safeInsets:(UIEdgeInsets)insets;
- (void)applyTheme:(CW3FluentTheme *)theme acrylic:(BOOL)acrylic;
- (void)updateModeBadge:(NSString *)modeName inBattle:(BOOL)inBattle;
- (void)selectTabIndex:(NSInteger)index preserveScroll:(BOOL)preserveScroll;
- (void)rebuildActiveTabPreserveScroll:(BOOL)preserveScroll;

/// Lightweight non-blocking Fluent acrylic toast banner attached to `window`.
+ (void)showToast:(NSString *)title
           detail:(NSString *)detail
          isError:(BOOL)isError
            theme:(CW3FluentTheme *)theme
         inWindow:(UIWindow *)window;

/// Native numeric prompt dialog for exact values (cmd216 row id, exact gold/score/floor).
+ (void)promptNumberInWindow:(UIWindow *)window
                       title:(NSString *)title
                     message:(NSString *)message
                defaultValue:(NSString *)defaultValue
                   onConfirm:(void (^)(NSString *rawText))onConfirm;

@end
