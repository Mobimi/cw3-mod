#import "CW3FluentUI.h"
#import <objc/runtime.h>
#import <math.h>

static inline UIColor *FLUColor(CGFloat r, CGFloat g, CGFloat b, CGFloat a) {
    return [UIColor colorWithRed:r / 255.0 green:g / 255.0 blue:b / 255.0 alpha:a];
}

static CGFloat FLUTextHeight(NSString *text, UIFont *font, CGFloat width) {
    if (text.length == 0 || width <= 4.0) return 0.0;
    NSDictionary *attrs = @{NSFontAttributeName: font};
    CGRect r = [text boundingRectWithSize:CGSizeMake(width, CGFLOAT_MAX)
                                  options:NSStringDrawingUsesLineFragmentOrigin | NSStringDrawingUsesFontLeading
                               attributes:attrs
                                  context:nil];
    return ceil(r.size.height);
}

#pragma mark - CW3FluentTheme

@interface CW3FluentTheme ()
@property (nonatomic, copy, readwrite) NSString *name;
@property (nonatomic, assign, readwrite) BOOL isLight;
@property (nonatomic, strong, readwrite) UIColor *accent;
@property (nonatomic, strong, readwrite) UIColor *acrylicMain;
@property (nonatomic, strong, readwrite) UIColor *acrylicBorder;
@property (nonatomic, strong, readwrite) UIColor *gradientTop;
@property (nonatomic, strong, readwrite) UIColor *gradientBottom;
@property (nonatomic, strong, readwrite) UIColor *titleBarLine;
@property (nonatomic, strong, readwrite) UIColor *sidebarBg;
@property (nonatomic, strong, readwrite) UIColor *tabActiveBg;
@property (nonatomic, strong, readwrite) UIColor *elementBg;
@property (nonatomic, strong, readwrite) UIColor *elementBorder;
@property (nonatomic, strong, readwrite) UIColor *toggleOffTrack;
@property (nonatomic, strong, readwrite) UIColor *toggleOffBorder;
@property (nonatomic, strong, readwrite) UIColor *toggleThumbOff;
@property (nonatomic, strong, readwrite) UIColor *toggleThumbOn;
@property (nonatomic, strong, readwrite) UIColor *sliderRail;
@property (nonatomic, strong, readwrite) UIColor *text;
@property (nonatomic, strong, readwrite) UIColor *subText;
@property (nonatomic, strong, readwrite) UIColor *consoleBg;
@property (nonatomic, strong, readwrite) UIColor *consoleText;
@end

@implementation CW3FluentTheme

+ (NSArray<NSString *> *)allThemeNames {
    return @[@"Dark", @"Darker", @"Amethyst", @"Aqua", @"Rose", @"Light"];
}

+ (instancetype)themeAtIndex:(NSInteger)index {
    if (index < 0 || index > 5) index = 0;
    CW3FluentTheme *t = [[CW3FluentTheme alloc] init];
    switch (index) {
        case 0: // Dark (exact src/Themes/Dark.lua)
            t.name = @"Dark";
            t.isLight = NO;
            t.accent = FLUColor(96, 205, 255, 1.0);
            t.acrylicMain = FLUColor(60, 60, 60, 0.90);
            t.acrylicBorder = FLUColor(90, 90, 90, 0.85);
            t.gradientTop = FLUColor(40, 40, 40, 0.92);
            t.gradientBottom = FLUColor(34, 34, 38, 0.95);
            t.titleBarLine = FLUColor(75, 75, 75, 0.70);
            t.sidebarBg = FLUColor(28, 28, 32, 0.42);
            t.tabActiveBg = FLUColor(120, 120, 120, 0.22);
            t.elementBg = FLUColor(120, 120, 120, 0.13);
            t.elementBorder = FLUColor(90, 90, 90, 0.30);
            t.toggleOffTrack = FLUColor(120, 120, 120, 0.16);
            t.toggleOffBorder = FLUColor(150, 150, 150, 0.55);
            t.toggleThumbOff = FLUColor(210, 210, 210, 0.90);
            t.toggleThumbOn = FLUColor(12, 16, 22, 1.0);
            t.sliderRail = FLUColor(120, 120, 120, 0.42);
            t.text = FLUColor(240, 240, 240, 1.0);
            t.subText = FLUColor(170, 170, 170, 1.0);
            t.consoleBg = FLUColor(16, 16, 20, 0.78);
            t.consoleText = FLUColor(190, 240, 205, 1.0);
            break;
        case 1: // Darker (exact src/Themes/Darker.lua)
            t.name = @"Darker";
            t.isLight = NO;
            t.accent = FLUColor(72, 138, 182, 1.0);
            t.acrylicMain = FLUColor(30, 30, 30, 0.94);
            t.acrylicBorder = FLUColor(60, 60, 60, 0.85);
            t.gradientTop = FLUColor(25, 25, 25, 0.96);
            t.gradientBottom = FLUColor(15, 15, 15, 0.97);
            t.titleBarLine = FLUColor(65, 65, 65, 0.65);
            t.sidebarBg = FLUColor(12, 12, 14, 0.50);
            t.tabActiveBg = FLUColor(100, 100, 100, 0.22);
            t.elementBg = FLUColor(70, 70, 70, 0.20);
            t.elementBorder = FLUColor(60, 60, 60, 0.40);
            t.toggleOffTrack = FLUColor(90, 90, 90, 0.18);
            t.toggleOffBorder = FLUColor(120, 120, 120, 0.55);
            t.toggleThumbOff = FLUColor(190, 190, 190, 0.90);
            t.toggleThumbOn = FLUColor(245, 248, 250, 1.0);
            t.sliderRail = FLUColor(100, 100, 100, 0.40);
            t.text = FLUColor(240, 240, 240, 1.0);
            t.subText = FLUColor(170, 170, 170, 1.0);
            t.consoleBg = FLUColor(8, 8, 10, 0.85);
            t.consoleText = FLUColor(180, 232, 200, 1.0);
            break;
        case 2: // Amethyst (src/Themes/Amethyst.lua)
            t.name = @"Amethyst";
            t.isLight = NO;
            t.accent = FLUColor(138, 99, 224, 1.0);
            t.acrylicMain = FLUColor(20, 20, 20, 0.90);
            t.acrylicBorder = FLUColor(110, 90, 130, 0.85);
            t.gradientTop = FLUColor(85, 57, 139, 0.90);
            t.gradientBottom = FLUColor(40, 25, 65, 0.95);
            t.titleBarLine = FLUColor(95, 75, 110, 0.72);
            t.sidebarBg = FLUColor(28, 18, 46, 0.45);
            t.tabActiveBg = FLUColor(160, 140, 180, 0.22);
            t.elementBg = FLUColor(140, 120, 160, 0.14);
            t.elementBorder = FLUColor(140, 120, 165, 0.28);
            t.toggleOffTrack = FLUColor(140, 120, 160, 0.16);
            t.toggleOffBorder = FLUColor(170, 150, 195, 0.55);
            t.toggleThumbOff = FLUColor(220, 205, 240, 0.90);
            t.toggleThumbOn = FLUColor(255, 255, 255, 1.0);
            t.sliderRail = FLUColor(140, 120, 160, 0.40);
            t.text = FLUColor(240, 240, 240, 1.0);
            t.subText = FLUColor(195, 185, 215, 1.0);
            t.consoleBg = FLUColor(18, 12, 30, 0.80);
            t.consoleText = FLUColor(215, 205, 255, 1.0);
            break;
        case 3: // Aqua (src/Themes/Aqua.lua)
            t.name = @"Aqua";
            t.isLight = NO;
            t.accent = FLUColor(60, 185, 185, 1.0);
            t.acrylicMain = FLUColor(20, 20, 20, 0.90);
            t.acrylicBorder = FLUColor(50, 100, 100, 0.85);
            t.gradientTop = FLUColor(48, 118, 118, 0.92);
            t.gradientBottom = FLUColor(28, 62, 62, 0.95);
            t.titleBarLine = FLUColor(60, 120, 120, 0.72);
            t.sidebarBg = FLUColor(18, 42, 42, 0.46);
            t.tabActiveBg = FLUColor(140, 180, 180, 0.22);
            t.elementBg = FLUColor(110, 160, 160, 0.16);
            t.elementBorder = FLUColor(100, 155, 155, 0.28);
            t.toggleOffTrack = FLUColor(110, 160, 160, 0.18);
            t.toggleOffBorder = FLUColor(135, 195, 195, 0.55);
            t.toggleThumbOff = FLUColor(210, 238, 238, 0.92);
            t.toggleThumbOn = FLUColor(10, 28, 28, 1.0);
            t.sliderRail = FLUColor(110, 160, 160, 0.40);
            t.text = FLUColor(240, 240, 240, 1.0);
            t.subText = FLUColor(180, 210, 210, 1.0);
            t.consoleBg = FLUColor(10, 24, 24, 0.80);
            t.consoleText = FLUColor(180, 245, 235, 1.0);
            break;
        case 4: // Rose (src/Themes/Rose.lua)
            t.name = @"Rose";
            t.isLight = NO;
            t.accent = FLUColor(215, 75, 115, 1.0);
            t.acrylicMain = FLUColor(40, 40, 40, 0.90);
            t.acrylicBorder = FLUColor(130, 90, 110, 0.85);
            t.gradientTop = FLUColor(140, 42, 96, 0.90);
            t.gradientBottom = FLUColor(98, 30, 48, 0.95);
            t.titleBarLine = FLUColor(140, 85, 105, 0.72);
            t.sidebarBg = FLUColor(60, 18, 34, 0.46);
            t.tabActiveBg = FLUColor(180, 140, 160, 0.24);
            t.elementBg = FLUColor(200, 120, 170, 0.14);
            t.elementBorder = FLUColor(190, 115, 150, 0.28);
            t.toggleOffTrack = FLUColor(200, 120, 170, 0.16);
            t.toggleOffBorder = FLUColor(215, 155, 185, 0.55);
            t.toggleThumbOff = FLUColor(240, 215, 225, 0.92);
            t.toggleThumbOn = FLUColor(255, 255, 255, 1.0);
            t.sliderRail = FLUColor(200, 120, 170, 0.40);
            t.text = FLUColor(240, 240, 240, 1.0);
            t.subText = FLUColor(215, 190, 200, 1.0);
            t.consoleBg = FLUColor(34, 10, 20, 0.80);
            t.consoleText = FLUColor(255, 212, 226, 1.0);
            break;
        default: // Light (src/Themes/Light.lua)
            t.name = @"Light";
            t.isLight = YES;
            t.accent = FLUColor(0, 103, 192, 1.0);
            t.acrylicMain = FLUColor(235, 235, 235, 0.93);
            t.acrylicBorder = FLUColor(160, 160, 160, 0.85);
            t.gradientTop = FLUColor(248, 248, 248, 0.95);
            t.gradientBottom = FLUColor(236, 238, 242, 0.96);
            t.titleBarLine = FLUColor(180, 180, 180, 0.70);
            t.sidebarBg = FLUColor(222, 225, 232, 0.55);
            t.tabActiveBg = FLUColor(0, 0, 0, 0.08);
            t.elementBg = FLUColor(255, 255, 255, 0.82);
            t.elementBorder = FLUColor(195, 195, 195, 0.70);
            t.toggleOffTrack = FLUColor(200, 200, 200, 0.40);
            t.toggleOffBorder = FLUColor(110, 110, 110, 0.65);
            t.toggleThumbOff = FLUColor(60, 60, 60, 0.90);
            t.toggleThumbOn = FLUColor(255, 255, 255, 1.0);
            t.sliderRail = FLUColor(120, 120, 120, 0.35);
            t.text = FLUColor(18, 18, 18, 1.0);
            t.subText = FLUColor(75, 75, 75, 1.0);
            t.consoleBg = FLUColor(242, 244, 248, 0.92);
            t.consoleText = FLUColor(20, 52, 34, 1.0);
            break;
    }
    return t;
}

@end

#pragma mark - CW3FluentToggleSwitch

@implementation CW3FluentToggleSwitch {
    UIView *_track;
    UIView *_thumb;
    CW3FluentTheme *_theme;
}

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:CGRectMake(frame.origin.x, frame.origin.y, 38.0, 20.0)];
    if (!self) return nil;
    _track = [[UIView alloc] initWithFrame:self.bounds];
    _track.layer.cornerRadius = 10.0;
    _track.layer.borderWidth = 1.0;
    _track.userInteractionEnabled = NO;
    [self addSubview:_track];

    _thumb = [[UIView alloc] initWithFrame:CGRectMake(3.0, 3.0, 14.0, 14.0)];
    _thumb.layer.cornerRadius = 7.0;
    _thumb.userInteractionEnabled = NO;
    [self addSubview:_thumb];

    [self addTarget:self action:@selector(handleTap) forControlEvents:UIControlEventTouchUpInside];
    self.accessibilityTraits = UIAccessibilityTraitButton;
    return self;
}

- (void)handleTap {
    [self setOn:!_on animated:YES];
    [self sendActionsForControlEvents:UIControlEventValueChanged];
}

- (void)setOn:(BOOL)on {
    [self setOn:on animated:NO];
}

- (void)setOn:(BOOL)on animated:(BOOL)animated {
    _on = on;
    void (^apply)(void) = ^{
        if (self->_theme) {
            if (self->_on) {
                self->_track.backgroundColor = self->_theme.accent;
                self->_track.layer.borderColor = self->_theme.accent.CGColor;
                self->_thumb.backgroundColor = self->_theme.toggleThumbOn;
            } else {
                self->_track.backgroundColor = self->_theme.toggleOffTrack;
                self->_track.layer.borderColor = self->_theme.toggleOffBorder.CGColor;
                self->_thumb.backgroundColor = self->_theme.toggleThumbOff;
            }
        }
        CGFloat x = self->_on ? (38.0 - 14.0 - 3.0) : 3.0;
        self->_thumb.frame = CGRectMake(x, 3.0, 14.0, 14.0);
    };
    if (animated) {
        [UIView animateWithDuration:0.22
                              delay:0
             usingSpringWithDamping:0.80
              initialSpringVelocity:0.4
                            options:UIViewAnimationOptionBeginFromCurrentState
                         animations:apply
                         completion:nil];
    } else {
        apply();
    }
    self.accessibilityValue = on ? @"Bật" : @"Tắt";
}

- (void)applyTheme:(CW3FluentTheme *)theme {
    _theme = theme;
    [self setOn:_on animated:NO];
}

@end

#pragma mark - CW3FluentTabItem

@implementation CW3FluentTabItem

+ (instancetype)itemWithGlyph:(NSString *)glyph
                        title:(NSString *)title
                      builder:(void (^)(CW3FluentPage *page))builder {
    CW3FluentTabItem *it = [[CW3FluentTabItem alloc] init];
    it.glyph = glyph ?: @"•";
    it.title = title ?: @"";
    it.builder = builder;
    return it;
}

@end

#pragma mark - CW3FluentPage

static const char *kFluentActionKey = "cw3.fluent.action";
static const char *kFluentInputMinKey = "cw3.fluent.inMin";
static const char *kFluentInputMaxKey = "cw3.fluent.inMax";
static const char *kFluentInputDecimalKey = "cw3.fluent.inDec";
static const char *kFluentToggleKey = "cw3.fluent.toggle";
static const char *kFluentPickerBtnsKey = "cw3.fluent.pickerBtns";
static const char *kFluentPickerThemeKey = "cw3.fluent.pickerTheme";

static NSString *FLUFormatEditableNumber(double value, double minVal, double maxVal, BOOL allowDecimal) {
    double v = isfinite(value) ? value : (isfinite(minVal) ? minVal : 0.0);
    if (isfinite(minVal) && v < minVal) v = minVal;
    if (isfinite(maxVal) && v > maxVal) v = maxVal;
    if (!allowDecimal) {
        return [NSString stringWithFormat:@"%lld", (long long)llround(v)];
    }
    NSString *s = [NSString stringWithFormat:@"%.2f", v];
    while ([s containsString:@"."] && ([s hasSuffix:@"0"] || [s hasSuffix:@"."])) {
        BOOL wasDot = [s hasSuffix:@"."];
        s = [s substringToIndex:s.length - 1];
        if (wasDot) break;
    }
    return s;
}

static double FLUParseNumber(NSString *raw, double minVal, double maxVal, BOOL allowDecimal, BOOL *validOut) {
    if (validOut) *validOut = NO;
    if (!raw) return minVal;
    NSString *s = [raw stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    s = [s stringByReplacingOccurrencesOfString:@" " withString:@""];
    s = [s stringByReplacingOccurrencesOfString:@"_" withString:@""];
    if (allowDecimal) {
        BOOL hasComma = [s containsString:@","];
        BOOL hasDot = [s containsString:@"."];
        if (hasComma && hasDot) {
            s = [s stringByReplacingOccurrencesOfString:@"," withString:@""];
        } else if (hasComma) {
            s = [s stringByReplacingOccurrencesOfString:@"," withString:@"."];
        }
    } else {
        s = [s stringByReplacingOccurrencesOfString:@"," withString:@""];
    }
    if (s.length == 0 || [s isEqualToString:@"-"] || [s isEqualToString:@"."] || [s isEqualToString:@"-."]) {
        return minVal;
    }
    const char *cstr = s.UTF8String;
    if (!cstr || cstr[0] == '\0') return minVal;
    char *end = NULL;
    double parsed = 0.0;
    if (allowDecimal) {
        parsed = strtod(cstr, &end);
        if (end == cstr || *end != '\0' || !isfinite(parsed)) return minVal;
    } else {
        long long iv = strtoll(cstr, &end, 10);
        if (end == cstr || *end != '\0') return minVal;
        parsed = (double)iv;
    }
    if (validOut) *validOut = YES;
    if (isfinite(minVal) && parsed < minVal) parsed = minVal;
    if (isfinite(maxVal) && parsed > maxVal) parsed = maxVal;
    return parsed;
}

static UIView *FLUFindFirstResponder(UIView *root) {
    if (!root) return nil;
    if (root.isFirstResponder) return root;
    for (UIView *sub in root.subviews) {
        UIView *hit = FLUFindFirstResponder(sub);
        if (hit) return hit;
    }
    return nil;
}

@interface CW3FluentPage ()
@property (nonatomic, strong, readwrite) UIScrollView *scrollView;
@property (nonatomic, strong, readwrite) CW3FluentTheme *theme;
@property (nonatomic, assign, readwrite) CGFloat width;
@end

@implementation CW3FluentPage

- (instancetype)initWithScrollView:(UIScrollView *)scrollView theme:(CW3FluentTheme *)theme {
    self = [super init];
    if (!self) return nil;
    _scrollView = scrollView;
    _theme = theme;
    _width = MAX(180.0, scrollView.bounds.size.width);
    _cursorY = 8.0;
    return self;
}

+ (NSString *)formatValue:(double)value step:(double)step unit:(NSString *)unit {
    NSString *num = nil;
    if (step > 0.0 && step < 1.0) {
        num = [NSString stringWithFormat:@"%.1f", value];
    } else {
        static NSNumberFormatter *fmt = nil;
        static dispatch_once_t once;
        dispatch_once(&once, ^{
            fmt = [[NSNumberFormatter alloc] init];
            fmt.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
            fmt.numberStyle = NSNumberFormatterDecimalStyle;
            fmt.usesGroupingSeparator = YES;
            fmt.maximumFractionDigits = 0;
            fmt.minimumFractionDigits = 0;
        });
        num = [fmt stringFromNumber:@((long long)llround(value))] ?: [NSString stringWithFormat:@"%lld", (long long)llround(value)];
    }
    if (unit.length > 0) return [num stringByAppendingString:unit];
    return num;
}

- (UIView *)makeCardWithHeight:(CGFloat)height {
    UIView *card = [[UIView alloc] initWithFrame:CGRectMake(8.0, _cursorY, _width - 16.0, height)];
    card.backgroundColor = _theme.elementBg;
    card.layer.cornerRadius = 7.0;
    card.layer.borderWidth = 0.8;
    card.layer.borderColor = _theme.elementBorder.CGColor;
    [_scrollView addSubview:card];
    return card;
}

- (UIColor *)buttonFillForStyle:(CW3FluentButtonStyle)style {
    switch (style) {
        case CW3FluentButtonStylePrimary:   return [_theme.accent colorWithAlphaComponent:_theme.isLight ? 0.94 : 0.88];
        case CW3FluentButtonStyleSuccess:   return FLUColor(34, 152, 92, 0.92);
        case CW3FluentButtonStyleWarning:   return FLUColor(202, 126, 26, 0.92);
        case CW3FluentButtonStyleDanger:    return FLUColor(196, 54, 66, 0.92);
        default:                            return _theme.elementBg;
    }
}

- (UIColor *)buttonTitleColorForStyle:(CW3FluentButtonStyle)style {
    if (style == CW3FluentButtonStyleSecondary) return _theme.text;
    if (style == CW3FluentButtonStylePrimary && !_theme.isLight) {
        // Light accents like Dark (96,205,255) & Aqua (60,185,185) read best with dark ink.
        CGFloat r = 0, g = 0, b = 0, a = 0;
        [_theme.accent getRed:&r green:&g blue:&b alpha:&a];
        CGFloat lum = 0.299 * r + 0.587 * g + 0.114 * b;
        return lum > 0.60 ? FLUColor(12, 18, 26, 1.0) : [UIColor whiteColor];
    }
    return [UIColor whiteColor];
}

- (void)addSection:(NSString *)title subtitle:(NSString *)subtitle {
    CGFloat innerW = _width - 16.0;
    if (_cursorY > 10.0) _cursorY += 6.0;

    UIView *bar = [[UIView alloc] initWithFrame:CGRectMake(8.0, _cursorY + 3.0, 3.0, 12.0)];
    bar.backgroundColor = _theme.accent;
    bar.layer.cornerRadius = 1.5;
    [_scrollView addSubview:bar];

    UIFont *tFont = [UIFont boldSystemFontOfSize:12.0];
    CGFloat th = MAX(16.0, FLUTextHeight(title, tFont, innerW - 10.0));
    UILabel *lbl = [[UILabel alloc] initWithFrame:CGRectMake(16.0, _cursorY, innerW - 10.0, th)];
    lbl.text = title;
    lbl.font = tFont;
    lbl.textColor = _theme.text;
    lbl.numberOfLines = 0;
    [_scrollView addSubview:lbl];
    _cursorY += th + 1.0;

    if (subtitle.length > 0) {
        UIFont *sFont = [UIFont systemFontOfSize:10.0];
        CGFloat sh = FLUTextHeight(subtitle, sFont, innerW - 8.0);
        UILabel *sub = [[UILabel alloc] initWithFrame:CGRectMake(10.0, _cursorY, innerW - 8.0, sh)];
        sub.text = subtitle;
        sub.font = sFont;
        sub.textColor = _theme.subText;
        sub.numberOfLines = 0;
        [_scrollView addSubview:sub];
        _cursorY += sh + 3.0;
    } else {
        _cursorY += 3.0;
    }
}

- (UILabel *)addParagraph:(NSString *)title body:(NSString *)body mono:(BOOL)mono {
    CGFloat cardW = _width - 16.0;
    CGFloat innerW = cardW - 20.0;
    CGFloat topPad = 8.0;
    UIFont *tFont = [UIFont boldSystemFontOfSize:11.5];
    UIFont *bFont = mono
        ? ([UIFont fontWithName:@"Menlo" size:9.8] ?: [UIFont systemFontOfSize:10.0])
        : [UIFont systemFontOfSize:10.5];

    CGFloat th = title.length ? FLUTextHeight(title, tFont, innerW) : 0.0;
    CGFloat bh = body.length ? FLUTextHeight(body, bFont, innerW) : 14.0;
    CGFloat h = topPad * 2.0 + th + (th > 0 ? 3.0 : 0.0) + bh;
    UIView *card = [self makeCardWithHeight:MAX(30.0, h)];

    CGFloat cy = topPad;
    if (title.length > 0) {
        UILabel *tl = [[UILabel alloc] initWithFrame:CGRectMake(10.0, cy, innerW, th)];
        tl.text = title;
        tl.font = tFont;
        tl.textColor = _theme.text;
        tl.numberOfLines = 0;
        [card addSubview:tl];
        cy += th + 3.0;
    }
    UILabel *bl = [[UILabel alloc] initWithFrame:CGRectMake(10.0, cy, innerW, MAX(14.0, bh))];
    bl.text = body ?: @"";
    bl.font = bFont;
    bl.textColor = mono ? _theme.consoleText : _theme.subText;
    bl.numberOfLines = 0;
    [card addSubview:bl];

    _cursorY += CGRectGetHeight(card.frame) + 5.0;
    return bl;
}

- (UITextView *)addTextConsole:(NSString *)initialText height:(CGFloat)height {
    CGFloat cardW = _width - 16.0;
    UITextView *tv = [[UITextView alloc] initWithFrame:CGRectMake(8.0, _cursorY, cardW, MAX(44.0, height))];
    tv.editable = NO;
    tv.selectable = YES;
    tv.backgroundColor = _theme.consoleBg;
    tv.textColor = _theme.consoleText;
    tv.font = [UIFont fontWithName:@"Menlo" size:9.8] ?: [UIFont systemFontOfSize:10.0];
    tv.layer.cornerRadius = 7.0;
    tv.layer.borderWidth = 0.8;
    tv.layer.borderColor = _theme.elementBorder.CGColor;
    tv.textContainerInset = UIEdgeInsetsMake(6, 6, 6, 6);
    tv.text = initialText ?: @"";
    [_scrollView addSubview:tv];
    _cursorY += CGRectGetHeight(tv.frame) + 5.0;
    return tv;
}

- (CW3FluentToggleSwitch *)addToggle:(NSString *)title
                                desc:(NSString *)desc
                               value:(BOOL)value
                            onChange:(void (^)(BOOL on))onChange {
    CGFloat cardW = _width - 16.0;
    CGFloat textW = cardW - 64.0;
    UIFont *tFont = [UIFont systemFontOfSize:12.0 weight:UIFontWeightMedium];
    UIFont *dFont = [UIFont systemFontOfSize:10.0];
    CGFloat th = MAX(16.0, FLUTextHeight(title, tFont, textW));
    CGFloat dh = desc.length ? FLUTextHeight(desc, dFont, textW) : 0.0;
    CGFloat h = MAX(36.0, 14.0 + th + (dh > 0 ? (2.0 + dh) : 0.0));

    UIView *card = [self makeCardWithHeight:h];

    CGFloat labelStartY = (h - (th + (dh > 0 ? (2.0 + dh) : 0.0))) * 0.5;
    UILabel *tl = [[UILabel alloc] initWithFrame:CGRectMake(10.0, labelStartY, textW, th)];
    tl.text = title;
    tl.font = tFont;
    tl.textColor = _theme.text;
    tl.numberOfLines = 0;
    [card addSubview:tl];

    if (dh > 0) {
        UILabel *dl = [[UILabel alloc] initWithFrame:CGRectMake(10.0, labelStartY + th + 2.0, textW, dh)];
        dl.text = desc;
        dl.font = dFont;
        dl.textColor = _theme.subText;
        dl.numberOfLines = 0;
        [card addSubview:dl];
    }

    CW3FluentToggleSwitch *sw = [[CW3FluentToggleSwitch alloc] initWithFrame:CGRectMake(cardW - 48.0, (h - 20.0) * 0.5, 38.0, 20.0)];
    [sw applyTheme:_theme];
    [sw setOn:value animated:NO];
    [sw addTarget:self action:@selector(handleToggleChanged:) forControlEvents:UIControlEventValueChanged];
    if (onChange) {
        objc_setAssociatedObject(sw, kFluentActionKey, [onChange copy], OBJC_ASSOCIATION_COPY_NONATOMIC);
    }

    // Invisible full-row tap target underneath the switch so tapping title/desc also toggles.
    UIButton *hit = [UIButton buttonWithType:UIButtonTypeCustom];
    hit.frame = CGRectMake(0, 0, cardW - 50.0, h);
    hit.backgroundColor = [UIColor clearColor];
    [hit addTarget:self action:@selector(handleToggleRowTap:) forControlEvents:UIControlEventTouchUpInside];
    objc_setAssociatedObject(hit, kFluentToggleKey, sw, OBJC_ASSOCIATION_ASSIGN);
    [card addSubview:hit];
    [card addSubview:sw];

    _cursorY += h + 4.5;
    return sw;
}

- (void)handleToggleChanged:(CW3FluentToggleSwitch *)sw {
    void (^cb)(BOOL) = objc_getAssociatedObject(sw, kFluentActionKey);
    if (cb) cb(sw.isOn);
}

- (void)handleToggleRowTap:(UIButton *)btn {
    CW3FluentToggleSwitch *sw = objc_getAssociatedObject(btn, kFluentToggleKey);
    if (!sw) return;
    [sw setOn:!sw.isOn animated:YES];
    [self handleToggleChanged:sw];
}

- (UITextField *)addNumberInput:(NSString *)title
                           desc:(NSString *)desc
                            min:(double)minVal
                            max:(double)maxVal
                   allowDecimal:(BOOL)allowDecimal
                          value:(double)value
                           unit:(NSString *)unit
                       onChange:(void (^)(double value))onChange {
    return [self addNumberInput:title
                           desc:desc
                            min:minVal
                            max:maxVal
                   allowDecimal:allowDecimal
                          value:value
                           unit:unit
                    actionTitle:nil
                    actionStyle:CW3FluentButtonStylePrimary
                       onChange:onChange
                       onAction:nil];
}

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
                       onAction:(void (^)(double value))onAction {
    CGFloat cardW = _width - 16.0;
    CGFloat innerW = cardW - 20.0;
    UIFont *tFont = [UIFont systemFontOfSize:11.6 weight:UIFontWeightMedium];
    UIFont *dFont = [UIFont systemFontOfSize:9.8];

    NSString *rangeText = isfinite(maxVal)
        ? [NSString stringWithFormat:@"%@ .. %@",
           [CW3FluentPage formatValue:minVal step:(allowDecimal ? 0.1 : 1.0) unit:nil],
           [CW3FluentPage formatValue:maxVal step:(allowDecimal ? 0.1 : 1.0) unit:nil]]
        : [NSString stringWithFormat:@"≥ %@ (tùy ý)",
           [CW3FluentPage formatValue:minVal step:(allowDecimal ? 0.1 : 1.0) unit:nil]];
    CGFloat th = MAX(15.0, FLUTextHeight(title, tFont, innerW));
    CGFloat dh = desc.length ? FLUTextHeight(desc, dFont, innerW) : 0.0;
    CGFloat h = 7.0 + th + (dh > 0 ? (2.0 + dh) : 0.0) + 5.0 + 30.0 + 7.0;

    UIView *card = [self makeCardWithHeight:h];

    UILabel *tl = [[UILabel alloc] initWithFrame:CGRectMake(10.0, 7.0, innerW, th)];
    tl.text = title;
    tl.font = tFont;
    tl.textColor = _theme.text;
    tl.numberOfLines = 0;
    [card addSubview:tl];

    CGFloat fy = 7.0 + th + 2.0;
    if (dh > 0) {
        UILabel *dl = [[UILabel alloc] initWithFrame:CGRectMake(10.0, fy, innerW, dh)];
        dl.text = desc;
        dl.font = dFont;
        dl.textColor = _theme.subText;
        dl.numberOfLines = 0;
        [card addSubview:dl];
        fy += dh + 3.0;
    } else {
        fy += 3.0;
    }

    BOOL hasAction = (actionTitle.length > 0 && onAction != nil);
    CGFloat btnW = 0.0;
    if (hasAction) {
        CGFloat measured = ceil([actionTitle sizeWithAttributes:@{NSFontAttributeName: [UIFont boldSystemFontOfSize:11.0]}].width) + 22.0;
        btnW = MIN(92.0, MAX(62.0, measured));
    }
    CGFloat fieldW = hasAction ? MAX(80.0, innerW - btnW - 6.0) : innerW;

    UITextField *tf = [[UITextField alloc] initWithFrame:CGRectMake(10.0, fy, fieldW, 30.0)];
    tf.backgroundColor = _theme.consoleBg;
    tf.textColor = _theme.text;
    tf.tintColor = _theme.accent;
    tf.layer.cornerRadius = 6.0;
    tf.layer.borderWidth = 1.0;
    tf.layer.borderColor = _theme.elementBorder.CGColor;
    tf.font = [UIFont monospacedDigitSystemFontOfSize:12.0 weight:UIFontWeightSemibold];
    tf.text = FLUFormatEditableNumber(value, minVal, maxVal, allowDecimal);
    tf.attributedPlaceholder = [[NSAttributedString alloc]
                                initWithString:rangeText
                                attributes:@{NSForegroundColorAttributeName: [_theme.subText colorWithAlphaComponent:0.55]}];
    tf.clearButtonMode = UITextFieldViewModeWhileEditing;
    tf.autocorrectionType = UITextAutocorrectionTypeNo;
    tf.autocapitalizationType = UITextAutocapitalizationTypeNone;
    tf.returnKeyType = UIReturnKeyDone;
    if (minVal < 0) {
        tf.keyboardType = UIKeyboardTypeNumbersAndPunctuation;
    } else if (allowDecimal) {
        tf.keyboardType = UIKeyboardTypeDecimalPad;
    } else {
        tf.keyboardType = UIKeyboardTypeNumberPad;
    }

    UIView *leftPad = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 8.0, 30.0)];
    tf.leftView = leftPad;
    tf.leftViewMode = UITextFieldViewModeAlways;

    if (unit.length > 0) {
        UIFont *uFont = [UIFont systemFontOfSize:10.5 weight:UIFontWeightMedium];
        CGFloat uw = ceil([unit sizeWithAttributes:@{NSFontAttributeName: uFont}].width) + 12.0;
        UILabel *ul = [[UILabel alloc] initWithFrame:CGRectMake(0, 0, uw, 30.0)];
        ul.text = unit;
        ul.font = uFont;
        ul.textColor = _theme.subText;
        ul.textAlignment = NSTextAlignmentCenter;
        tf.rightView = ul;
        tf.rightViewMode = UITextFieldViewModeAlways;
    }

    UIToolbar *bar = [[UIToolbar alloc] initWithFrame:CGRectMake(0, 0, 320.0, 38.0)];
    bar.barStyle = _theme.isLight ? UIBarStyleDefault : UIBarStyleBlack;
    bar.tintColor = _theme.accent;
    UIBarButtonItem *flex = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemFlexibleSpace target:nil action:nil];
    UIBarButtonItem *done = [[UIBarButtonItem alloc] initWithTitle:@"Xong" style:UIBarButtonItemStyleDone target:tf action:@selector(resignFirstResponder)];
    bar.items = @[flex, done];
    tf.inputAccessoryView = bar;

    objc_setAssociatedObject(tf, kFluentInputMinKey, @(minVal), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(tf, kFluentInputMaxKey, @(maxVal), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(tf, kFluentInputDecimalKey, @(allowDecimal), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (onChange) {
        objc_setAssociatedObject(tf, kFluentActionKey, [onChange copy], OBJC_ASSOCIATION_COPY_NONATOMIC);
    }

    [tf addTarget:self action:@selector(handleNumberInputChanged:) forControlEvents:UIControlEventEditingChanged];
    [tf addTarget:self action:@selector(handleNumberInputEnded:) forControlEvents:UIControlEventEditingDidEnd];
    [tf addTarget:self action:@selector(handleNumberInputReturn:) forControlEvents:UIControlEventEditingDidEndOnExit];
    [card addSubview:tf];

    if (hasAction) {
        UIButton *btn = [UIButton buttonWithType:UIButtonTypeSystem];
        btn.frame = CGRectMake(10.0 + fieldW + 6.0, fy, btnW, 30.0);
        btn.backgroundColor = [self buttonFillForStyle:actionStyle];
        btn.layer.cornerRadius = 6.0;
        btn.layer.borderWidth = 0.8;
        btn.layer.borderColor = (actionStyle == CW3FluentButtonStyleSecondary ? _theme.elementBorder : [UIColor colorWithWhite:1 alpha:0.18]).CGColor;
        [btn setTitle:actionTitle forState:UIControlStateNormal];
        [btn setTitleColor:[self buttonTitleColorForStyle:actionStyle] forState:UIControlStateNormal];
        btn.titleLabel.font = [UIFont boldSystemFontOfSize:11.0];
        btn.titleLabel.adjustsFontSizeToFitWidth = YES;
        btn.titleLabel.minimumScaleFactor = 0.78;
        __weak UITextField *weakTf = tf;
        void (^tapBlock)(void) = ^{
            UITextField *field = weakTf;
            if (!field) return;
            [field resignFirstResponder];
            BOOL valid = NO;
            double v = FLUParseNumber(field.text, minVal, maxVal, allowDecimal, &valid);
            if (!valid) v = minVal;
            field.text = FLUFormatEditableNumber(v, minVal, maxVal, allowDecimal);
            void (^chg)(double) = objc_getAssociatedObject(field, kFluentActionKey);
            if (chg) chg(v);
            onAction(v);
        };
        objc_setAssociatedObject(btn, kFluentActionKey, [tapBlock copy], OBJC_ASSOCIATION_COPY_NONATOMIC);
        [btn addTarget:self action:@selector(handleButtonAction:) forControlEvents:UIControlEventTouchUpInside];
        [card addSubview:btn];
    }

    _cursorY += h + 4.5;
    return tf;
}

- (void)handleNumberInputChanged:(UITextField *)tf {
    double minVal = [objc_getAssociatedObject(tf, kFluentInputMinKey) doubleValue];
    double maxVal = [objc_getAssociatedObject(tf, kFluentInputMaxKey) doubleValue];
    BOOL allowDecimal = [objc_getAssociatedObject(tf, kFluentInputDecimalKey) boolValue];
    BOOL valid = NO;
    double v = FLUParseNumber(tf.text, minVal, maxVal, allowDecimal, &valid);
    if (!valid) return;
    void (^cb)(double) = objc_getAssociatedObject(tf, kFluentActionKey);
    if (cb) cb(v);
}

- (void)handleNumberInputEnded:(UITextField *)tf {
    double minVal = [objc_getAssociatedObject(tf, kFluentInputMinKey) doubleValue];
    double maxVal = [objc_getAssociatedObject(tf, kFluentInputMaxKey) doubleValue];
    BOOL allowDecimal = [objc_getAssociatedObject(tf, kFluentInputDecimalKey) boolValue];
    BOOL valid = NO;
    double v = FLUParseNumber(tf.text, minVal, maxVal, allowDecimal, &valid);
    if (!valid) v = minVal;
    tf.text = FLUFormatEditableNumber(v, minVal, maxVal, allowDecimal);
    void (^cb)(double) = objc_getAssociatedObject(tf, kFluentActionKey);
    if (cb) cb(v);
}

- (void)handleNumberInputReturn:(UITextField *)tf {
    [tf resignFirstResponder];
}

- (void)addPicker:(NSString *)title
             desc:(NSString *)desc
          options:(NSArray<NSString *> *)options
    selectedIndex:(NSInteger)selectedIndex
         onChange:(void (^)(NSInteger index))onChange {
    if (options.count == 0) return;
    CGFloat cardW = _width - 16.0;
    UIFont *tFont = [UIFont systemFontOfSize:11.8 weight:UIFontWeightMedium];
    UIFont *dFont = [UIFont systemFontOfSize:9.8];
    CGFloat th = MAX(15.0, FLUTextHeight(title, tFont, cardW - 20.0));
    CGFloat dh = desc.length ? FLUTextHeight(desc, dFont, cardW - 20.0) : 0.0;
    CGFloat h = 8.0 + th + (dh > 0 ? (2.0 + dh) : 0.0) + 32.0 + 6.0;

    UIView *card = [self makeCardWithHeight:h];
    UILabel *tl = [[UILabel alloc] initWithFrame:CGRectMake(10.0, 7.0, cardW - 20.0, th)];
    tl.text = title;
    tl.font = tFont;
    tl.textColor = _theme.text;
    tl.numberOfLines = 0;
    [card addSubview:tl];

    CGFloat py = 7.0 + th + 4.0;
    if (dh > 0) {
        UILabel *dl = [[UILabel alloc] initWithFrame:CGRectMake(10.0, py - 2.0, cardW - 20.0, dh)];
        dl.text = desc;
        dl.font = dFont;
        dl.textColor = _theme.subText;
        dl.numberOfLines = 0;
        [card addSubview:dl];
        py += dh + 2.0;
    }

    UIScrollView *strip = [[UIScrollView alloc] initWithFrame:CGRectMake(10.0, py, cardW - 20.0, 28.0)];
    strip.showsHorizontalScrollIndicator = NO;
    strip.alwaysBounceHorizontal = NO;
    strip.delaysContentTouches = NO;
    [card addSubview:strip];

    UIFont *oFont = [UIFont boldSystemFontOfSize:10.5];
    CGFloat gap = 5.0;
    CGFloat totalW = gap * (CGFloat)(options.count - 1);
    NSMutableArray<NSNumber *> *widths = [NSMutableArray arrayWithCapacity:options.count];
    for (NSString *opt in options) {
        CGFloat ow = ceil([opt sizeWithAttributes:@{NSFontAttributeName: oFont}].width) + 18.0;
        ow = MAX(42.0, ow);
        [widths addObject:@(ow)];
        totalW += ow;
    }
    BOOL stretch = (totalW < strip.bounds.size.width);
    CGFloat equalW = stretch ? ((strip.bounds.size.width - gap * (CGFloat)(options.count - 1)) / (CGFloat)options.count) : 0.0;

    NSMutableArray<UIButton *> *btns = [NSMutableArray arrayWithCapacity:options.count];
    CGFloat x = 0.0;
    for (NSInteger i = 0; i < (NSInteger)options.count; i++) {
        CGFloat bw = stretch ? MAX(equalW, [widths[i] doubleValue]) : [widths[i] doubleValue];
        if (stretch && totalW > strip.bounds.size.width * 0.85) bw = [widths[i] doubleValue];
        UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
        b.frame = CGRectMake(x, 0.0, bw, 27.0);
        b.tag = i;
        b.layer.cornerRadius = 6.0;
        b.layer.borderWidth = 0.7;
        [b setTitle:options[i] forState:UIControlStateNormal];
        b.titleLabel.font = oFont;
        [self stylePickerButton:b selected:(i == selectedIndex)];
        [b addTarget:self action:@selector(handlePickerTap:) forControlEvents:UIControlEventTouchUpInside];
        [btns addObject:b];
        [strip addSubview:b];
        x += bw + gap;
    }
    strip.contentSize = CGSizeMake(MAX(strip.bounds.size.width, x - gap), 27.0);

    if (onChange) objc_setAssociatedObject(strip, kFluentActionKey, [onChange copy], OBJC_ASSOCIATION_COPY_NONATOMIC);
    objc_setAssociatedObject(strip, kFluentPickerBtnsKey, btns, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(strip, kFluentPickerThemeKey, _theme, OBJC_ASSOCIATION_RETAIN_NONATOMIC);

    _cursorY += h + 4.5;
}

- (void)stylePickerButton:(UIButton *)b selected:(BOOL)selected {
    if (selected) {
        b.backgroundColor = [self buttonFillForStyle:CW3FluentButtonStylePrimary];
        b.layer.borderColor = _theme.accent.CGColor;
        [b setTitleColor:[self buttonTitleColorForStyle:CW3FluentButtonStylePrimary] forState:UIControlStateNormal];
    } else {
        b.backgroundColor = _theme.tabActiveBg;
        b.layer.borderColor = _theme.elementBorder.CGColor;
        [b setTitleColor:_theme.text forState:UIControlStateNormal];
    }
}

- (void)handlePickerTap:(UIButton *)b {
    UIScrollView *strip = (UIScrollView *)b.superview;
    if (![strip isKindOfClass:[UIScrollView class]]) return;
    NSArray<UIButton *> *btns = objc_getAssociatedObject(strip, kFluentPickerBtnsKey);
    for (UIButton *item in btns) {
        [self stylePickerButton:item selected:(item == b)];
    }
    void (^cb)(NSInteger) = objc_getAssociatedObject(strip, kFluentActionKey);
    if (cb) cb(b.tag);
}

- (UIButton *)addButton:(NSString *)title
                   desc:(NSString *)desc
                  style:(CW3FluentButtonStyle)style
                  onTap:(void (^)(void))onTap {
    CGFloat cardW = _width - 16.0;
    if (desc.length == 0) {
        UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
        b.frame = CGRectMake(8.0, _cursorY, cardW, 34.0);
        b.backgroundColor = [self buttonFillForStyle:style];
        b.layer.cornerRadius = 7.0;
        b.layer.borderWidth = 0.8;
        b.layer.borderColor = (style == CW3FluentButtonStyleSecondary ? _theme.elementBorder : [UIColor colorWithWhite:1 alpha:0.18]).CGColor;
        [b setTitle:title forState:UIControlStateNormal];
        [b setTitleColor:[self buttonTitleColorForStyle:style] forState:UIControlStateNormal];
        b.titleLabel.font = [UIFont boldSystemFontOfSize:11.5];
        b.titleLabel.adjustsFontSizeToFitWidth = YES;
        b.titleLabel.minimumScaleFactor = 0.78;
        [b addTarget:self action:@selector(handleButtonAction:) forControlEvents:UIControlEventTouchUpInside];
        if (onTap) objc_setAssociatedObject(b, kFluentActionKey, [onTap copy], OBJC_ASSOCIATION_COPY_NONATOMIC);
        [_scrollView addSubview:b];
        _cursorY += 39.0;
        return b;
    }

    UIFont *tFont = [UIFont boldSystemFontOfSize:11.5];
    UIFont *dFont = [UIFont systemFontOfSize:9.8];
    CGFloat th = FLUTextHeight(title, tFont, cardW - 44.0);
    CGFloat dh = FLUTextHeight(desc, dFont, cardW - 44.0);
    CGFloat h = MAX(42.0, 14.0 + th + 2.0 + dh);
    UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom];
    b.frame = CGRectMake(8.0, _cursorY, cardW, h);
    b.backgroundColor = [self buttonFillForStyle:style];
    b.layer.cornerRadius = 7.0;
    b.layer.borderWidth = 0.8;
    b.layer.borderColor = (style == CW3FluentButtonStyleSecondary ? _theme.elementBorder : [UIColor colorWithWhite:1 alpha:0.18]).CGColor;
    UIColor *fg = [self buttonTitleColorForStyle:style];

    UILabel *tl = [[UILabel alloc] initWithFrame:CGRectMake(10.0, 7.0, cardW - 38.0, th)];
    tl.text = title;
    tl.font = tFont;
    tl.textColor = fg;
    tl.numberOfLines = 0;
    tl.userInteractionEnabled = NO;
    [b addSubview:tl];

    UILabel *dl = [[UILabel alloc] initWithFrame:CGRectMake(10.0, 9.0 + th, cardW - 38.0, dh)];
    dl.text = desc;
    dl.font = dFont;
    dl.textColor = (style == CW3FluentButtonStyleSecondary) ? _theme.subText : [fg colorWithAlphaComponent:0.85];
    dl.numberOfLines = 0;
    dl.userInteractionEnabled = NO;
    [b addSubview:dl];

    UILabel *chev = [[UILabel alloc] initWithFrame:CGRectMake(cardW - 24.0, (h - 20.0) * 0.5, 16.0, 20.0)];
    chev.text = @"›";
    chev.font = [UIFont boldSystemFontOfSize:17.0];
    chev.textColor = [fg colorWithAlphaComponent:0.75];
    chev.textAlignment = NSTextAlignmentRight;
    chev.userInteractionEnabled = NO;
    [b addSubview:chev];

    [b addTarget:self action:@selector(handleButtonAction:) forControlEvents:UIControlEventTouchUpInside];
    if (onTap) objc_setAssociatedObject(b, kFluentActionKey, [onTap copy], OBJC_ASSOCIATION_COPY_NONATOMIC);
    [_scrollView addSubview:b];
    _cursorY += h + 4.5;
    return b;
}

- (void)addButtonRow:(NSArray<NSString *> *)titles
              styles:(NSArray<NSNumber *> *)styles
             actions:(NSArray<void (^)(void)> *)actions {
    if (titles.count == 0) return;
    CGFloat cardW = _width - 16.0;
    CGFloat gap = 6.0;
    CGFloat bw = MAX(24.0, (cardW - gap * (CGFloat)(titles.count - 1)) / (CGFloat)titles.count);
    for (NSInteger i = 0; i < (NSInteger)titles.count; i++) {
        CW3FluentButtonStyle st = (i < (NSInteger)styles.count)
            ? (CW3FluentButtonStyle)[styles[i] integerValue]
            : CW3FluentButtonStyleSecondary;
        UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
        b.frame = CGRectMake(8.0 + i * (bw + gap), _cursorY, bw, 32.0);
        b.backgroundColor = [self buttonFillForStyle:st];
        b.layer.cornerRadius = 7.0;
        b.layer.borderWidth = 0.8;
        b.layer.borderColor = (st == CW3FluentButtonStyleSecondary ? _theme.elementBorder : [UIColor colorWithWhite:1 alpha:0.18]).CGColor;
        [b setTitle:titles[i] forState:UIControlStateNormal];
        [b setTitleColor:[self buttonTitleColorForStyle:st] forState:UIControlStateNormal];
        b.titleLabel.font = [UIFont boldSystemFontOfSize:10.5];
        b.titleLabel.adjustsFontSizeToFitWidth = YES;
        b.titleLabel.minimumScaleFactor = 0.72;
        b.titleLabel.numberOfLines = 1;
        if (i < (NSInteger)actions.count && actions[i]) {
            objc_setAssociatedObject(b, kFluentActionKey, [actions[i] copy], OBJC_ASSOCIATION_COPY_NONATOMIC);
        }
        [b addTarget:self action:@selector(handleButtonAction:) forControlEvents:UIControlEventTouchUpInside];
        [_scrollView addSubview:b];
    }
    _cursorY += 37.0;
}

- (void)handleButtonAction:(UIButton *)b {
    void (^cb)(void) = objc_getAssociatedObject(b, kFluentActionKey);
    if (cb) cb();
}

- (void)addCustomView:(UIView *)view height:(CGFloat)height {
    if (!view) return;
    view.frame = CGRectMake(8.0, _cursorY, _width - 16.0, height);
    [_scrollView addSubview:view];
    _cursorY += height + 5.0;
}

- (void)finalizeLayout {
    _scrollView.contentSize = CGSizeMake(_width, _cursorY + 14.0);
}

@end

#pragma mark - CW3FluentWindow

@implementation CW3FluentWindow {
    UIVisualEffectView *_blurView;
    CAGradientLayer *_gradientLayer;
    UIView *_titleBar;
    UIView *_titleLine;
    UILabel *_titleLabel;
    UILabel *_modeBadge;
    UIButton *_minBtn;
    UIButton *_closeBtn;
    UIScrollView *_sidebar;
    UIView *_sidebarDivider;
    UIView *_tabIndicator;
    NSMutableArray<UIButton *> *_tabButtons;
    NSArray<CW3FluentTabItem *> *_tabs;
    NSInteger _selectedTabIndex;
    CW3FluentPage *_activePage;
    CW3FluentTheme *_theme;
    BOOL _acrylicEnabled;
    CGRect _lastHostBounds;
    UIEdgeInsets _lastSafeInsets;
    BOOL _positioned;
    UIScrollView *_contentScroll;
    NSString *_lastModeText;
    BOOL _lastInBattle;
}

- (instancetype)initWithTitle:(NSString *)title
                         tabs:(NSArray<CW3FluentTabItem *> *)tabs
                        theme:(CW3FluentTheme *)theme
                      acrylic:(BOOL)acrylic {
    self = [super initWithFrame:CGRectMake(0, 0, 520, 320)];
    if (!self) return nil;
    _tabs = [tabs copy];
    _theme = theme ?: [CW3FluentTheme themeAtIndex:0];
    _acrylicEnabled = acrylic;
    _selectedTabIndex = 0;
    _tabButtons = [NSMutableArray array];

    self.layer.cornerRadius = 12.0;
    self.clipsToBounds = YES;
    self.layer.borderWidth = 1.0;

    // Blur backdrop (real iOS material acrylic)
    _blurView = [[UIVisualEffectView alloc] initWithFrame:self.bounds];
    _blurView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self addSubview:_blurView];

    // Fluent gradient tint overlay matching AcrylicGradient from Themes/*.lua
    _gradientLayer = [CAGradientLayer layer];
    _gradientLayer.startPoint = CGPointMake(0.0, 0.0);
    _gradientLayer.endPoint = CGPointMake(1.0, 1.0);
    [self.layer insertSublayer:_gradientLayer above:_blurView.layer];

    // TitleBar (draggable)
    _titleBar = [[UIView alloc] initWithFrame:CGRectZero];
    UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(handleDrag:)];
    pan.cancelsTouchesInView = NO;
    [_titleBar addGestureRecognizer:pan];
    [self addSubview:_titleBar];

    _titleLabel = [[UILabel alloc] initWithFrame:CGRectZero];
    _titleLabel.text = title;
    _titleLabel.font = [UIFont boldSystemFontOfSize:13.0];
    [_titleBar addSubview:_titleLabel];

    _modeBadge = [[UILabel alloc] initWithFrame:CGRectZero];
    _modeBadge.font = [UIFont boldSystemFontOfSize:9.5];
    _modeBadge.textAlignment = NSTextAlignmentCenter;
    _modeBadge.layer.cornerRadius = 8.0;
    _modeBadge.layer.masksToBounds = YES;
    _modeBadge.text = @"  Chờ  ";
    [_titleBar addSubview:_modeBadge];

    _minBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    [_minBtn setTitle:@"—" forState:UIControlStateNormal];
    _minBtn.titleLabel.font = [UIFont boldSystemFontOfSize:13.0];
    _minBtn.layer.cornerRadius = 7.0;
    [_minBtn addTarget:self action:@selector(handleMinimize) forControlEvents:UIControlEventTouchUpInside];
    [_titleBar addSubview:_minBtn];

    _closeBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    [_closeBtn setTitle:@"✕" forState:UIControlStateNormal];
    _closeBtn.titleLabel.font = [UIFont boldSystemFontOfSize:13.0];
    _closeBtn.layer.cornerRadius = 7.0;
    [_closeBtn addTarget:self action:@selector(handleClose) forControlEvents:UIControlEventTouchUpInside];
    [_titleBar addSubview:_closeBtn];

    _titleLine = [[UIView alloc] initWithFrame:CGRectZero];
    [self addSubview:_titleLine];

    // Left sidebar tab rail
    _sidebar = [[UIScrollView alloc] initWithFrame:CGRectZero];
    _sidebar.showsVerticalScrollIndicator = NO;
    _sidebar.alwaysBounceVertical = YES;
    _sidebar.delaysContentTouches = NO;
    [self addSubview:_sidebar];

    _sidebarDivider = [[UIView alloc] initWithFrame:CGRectZero];
    [self addSubview:_sidebarDivider];

    // Fluent signature vertical active indicator pill
    _tabIndicator = [[UIView alloc] initWithFrame:CGRectMake(3.0, 14.0, 3.0, 16.0)];
    _tabIndicator.layer.cornerRadius = 1.5;
    [_sidebar addSubview:_tabIndicator];

    for (NSInteger i = 0; i < (NSInteger)_tabs.count; i++) {
        CW3FluentTabItem *it = _tabs[i];
        UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom];
        b.tag = i;
        b.layer.cornerRadius = 6.0;
        b.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeft;
        b.titleEdgeInsets = UIEdgeInsetsMake(0, 11, 0, 4);
        [b setTitle:[NSString stringWithFormat:@"%@  %@", it.glyph, it.title] forState:UIControlStateNormal];
        b.titleLabel.font = [UIFont systemFontOfSize:10.8 weight:UIFontWeightSemibold];
        b.titleLabel.adjustsFontSizeToFitWidth = YES;
        b.titleLabel.minimumScaleFactor = 0.78;
        [b addTarget:self action:@selector(handleTabTap:) forControlEvents:UIControlEventTouchUpInside];
        [_tabButtons addObject:b];
        [_sidebar addSubview:b];
    }

    // Content scroll view
    _contentScroll = [[UIScrollView alloc] initWithFrame:CGRectZero];
    _contentScroll.showsVerticalScrollIndicator = YES;
    _contentScroll.alwaysBounceVertical = YES;
    _contentScroll.delaysContentTouches = NO;
    _contentScroll.canCancelContentTouches = YES;
    _contentScroll.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
    [self addSubview:_contentScroll];

    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(handleKeyboardWillShow:)
                                                 name:UIKeyboardWillShowNotification
                                               object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(handleKeyboardWillHide:)
                                                 name:UIKeyboardWillHideNotification
                                               object:nil];

    [self applyTheme:_theme acrylic:_acrylicEnabled];
    return self;
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)handleKeyboardWillShow:(NSNotification *)note {
    if (self.hidden || !self.window) return;
    NSValue *val = note.userInfo[UIKeyboardFrameEndUserInfoKey];
    if (!val) return;
    CGRect kbWindow = [self.window convertRect:val.CGRectValue fromWindow:nil];
    CGRect scrollWindow = [self.window convertRect:_contentScroll.bounds fromView:_contentScroll];
    CGRect overlap = CGRectIntersection(scrollWindow, kbWindow);
    CGFloat bottomInset = CGRectIsNull(overlap) ? 0.0 : (overlap.size.height + 16.0);
    UIEdgeInsets inset = _contentScroll.contentInset;
    inset.bottom = bottomInset;
    _contentScroll.contentInset = inset;
    _contentScroll.scrollIndicatorInsets = inset;

    UIView *responder = FLUFindFirstResponder(_contentScroll);
    if (responder) {
        CGRect target = [_contentScroll convertRect:responder.bounds fromView:responder];
        [_contentScroll scrollRectToVisible:CGRectInset(target, 0, -14.0) animated:YES];
    }
}

- (void)handleKeyboardWillHide:(NSNotification *)note {
    (void)note;
    UIEdgeInsets inset = _contentScroll.contentInset;
    inset.bottom = 0.0;
    _contentScroll.contentInset = inset;
    _contentScroll.scrollIndicatorInsets = inset;
}

- (UIBlurEffectStyle)blurStyleForTheme:(CW3FluentTheme *)theme {
    if (@available(iOS 13.0, *)) {
        return theme.isLight ? UIBlurEffectStyleSystemChromeMaterialLight : UIBlurEffectStyleSystemChromeMaterialDark;
    }
    return theme.isLight ? UIBlurEffectStyleLight : UIBlurEffectStyleDark;
}

- (void)applyTheme:(CW3FluentTheme *)theme acrylic:(BOOL)acrylic {
    _theme = theme ?: [CW3FluentTheme themeAtIndex:0];
    _acrylicEnabled = acrylic;

    self.layer.borderColor = _theme.acrylicBorder.CGColor;
    _blurView.hidden = !_acrylicEnabled;
    if (_acrylicEnabled) {
        _blurView.effect = [UIBlurEffect effectWithStyle:[self blurStyleForTheme:_theme]];
        _gradientLayer.colors = @[
            (id)[_theme.gradientTop colorWithAlphaComponent:_theme.isLight ? 0.76 : 0.74].CGColor,
            (id)[_theme.gradientBottom colorWithAlphaComponent:_theme.isLight ? 0.84 : 0.82].CGColor
        ];
    } else {
        _gradientLayer.colors = @[
            (id)[_theme.gradientTop colorWithAlphaComponent:0.97].CGColor,
            (id)[_theme.gradientBottom colorWithAlphaComponent:0.98].CGColor
        ];
    }

    _titleLabel.textColor = _theme.text;
    _titleLine.backgroundColor = _theme.titleBarLine;
    _sidebar.backgroundColor = _theme.sidebarBg;
    _sidebarDivider.backgroundColor = _theme.titleBarLine;
    _tabIndicator.backgroundColor = _theme.accent;
    [_minBtn setTitleColor:_theme.subText forState:UIControlStateNormal];
    [_closeBtn setTitleColor:_theme.subText forState:UIControlStateNormal];
    _minBtn.backgroundColor = _theme.tabActiveBg;
    _closeBtn.backgroundColor = _theme.tabActiveBg;

    [self updateModeBadge:_lastModeText ?: @"Chờ" inBattle:_lastInBattle];
    [self refreshTabVisualsAnimated:NO];
    [self rebuildActiveTabPreserveScroll:YES];
}

- (void)layoutForHostBounds:(CGRect)hostBounds safeInsets:(UIEdgeInsets)insets {
    _lastHostBounds = hostBounds;
    _lastSafeInsets = insets;

    CGFloat safeW = MAX(260.0, hostBounds.size.width - insets.left - insets.right);
    CGFloat safeH = MAX(240.0, hostBounds.size.height - insets.top - insets.bottom);
    BOOL landscape = (safeW >= safeH);

    CGFloat pw = landscape ? MIN(600.0, safeW - 24.0) : MIN(374.0, safeW - 18.0);
    CGFloat ph = landscape ? MIN(348.0, safeH - 18.0) : MIN(540.0, safeH - 30.0);
    CGPoint center = _positioned ? self.center : CGPointMake(
        hostBounds.origin.x + insets.left + safeW * 0.5,
        hostBounds.origin.y + insets.top + safeH * 0.5
    );
    self.bounds = CGRectMake(0, 0, pw, ph);
    self.center = center;
    _positioned = YES;
    [self clampToHostBounds:hostBounds safeInsets:insets];

    _gradientLayer.frame = self.bounds;
    _blurView.frame = self.bounds;

    CGFloat headerH = 38.0;
    _titleBar.frame = CGRectMake(0, 0, pw, headerH);
    _titleLine.frame = CGRectMake(0, headerH, pw, 0.8);

    CGFloat btnW = 30.0, btnH = 26.0;
    _closeBtn.frame = CGRectMake(pw - btnW - 8.0, 6.0, btnW, btnH);
    _minBtn.frame = CGRectMake(CGRectGetMinX(_closeBtn.frame) - btnW - 5.0, 6.0, btnW, btnH);

    CGFloat titleMaxW = 104.0;
    _titleLabel.frame = CGRectMake(12.0, 0.0, titleMaxW, headerH);

    CGFloat badgeX = 114.0;
    CGFloat badgeMaxW = MAX(60.0, CGRectGetMinX(_minBtn.frame) - badgeX - 10.0);
    _modeBadge.frame = CGRectMake(badgeX, 10.0, MIN(170.0, badgeMaxW), 18.0);

    CGFloat sideW = landscape ? 124.0 : 102.0;
    CGFloat bodyY = headerH + 0.8;
    CGFloat bodyH = MAX(80.0, ph - bodyY);
    _sidebar.frame = CGRectMake(0.0, bodyY, sideW, bodyH);
    _sidebarDivider.frame = CGRectMake(sideW, bodyY, 0.8, bodyH);
    _contentScroll.frame = CGRectMake(sideW + 0.8, bodyY, MAX(120.0, pw - sideW - 0.8), bodyH);

    CGFloat ty = 6.0;
    for (UIButton *b in _tabButtons) {
        b.frame = CGRectMake(5.0, ty, sideW - 10.0, 31.0);
        ty += 34.0;
    }
    _sidebar.contentSize = CGSizeMake(sideW, ty + 6.0);
    [_sidebar bringSubviewToFront:_tabIndicator];
    [self refreshTabVisualsAnimated:NO];
}

- (void)clampToHostBounds:(CGRect)hostBounds safeInsets:(UIEdgeInsets)insets {
    if (hostBounds.size.width <= 0 || hostBounds.size.height <= 0) return;
    CGFloat minX = hostBounds.origin.x + insets.left + self.bounds.size.width * 0.5;
    CGFloat maxX = hostBounds.origin.x + hostBounds.size.width - insets.right - self.bounds.size.width * 0.5;
    CGFloat minY = hostBounds.origin.y + insets.top + self.bounds.size.height * 0.5;
    CGFloat maxY = hostBounds.origin.y + hostBounds.size.height - insets.bottom - self.bounds.size.height * 0.5;
    CGPoint c = self.center;
    c.x = (maxX < minX) ? CGRectGetMidX(hostBounds) : MIN(MAX(c.x, minX), maxX);
    c.y = (maxY < minY) ? CGRectGetMidY(hostBounds) : MIN(MAX(c.y, minY), maxY);
    self.center = c;
}

- (void)updateModeBadge:(NSString *)modeName inBattle:(BOOL)inBattle {
    _lastModeText = modeName ?: @"Chờ";
    _lastInBattle = inBattle;
    NSString *dot = inBattle ? @"● " : @"○ ";
    _modeBadge.text = [NSString stringWithFormat:@" %@%@ ", dot, _lastModeText];
    _modeBadge.textColor = inBattle ? FLUColor(115, 245, 165, 1.0) : _theme.subText;
    _modeBadge.backgroundColor = inBattle
        ? FLUColor(28, 128, 72, _theme.isLight ? 0.25 : 0.35)
        : _theme.tabActiveBg;
    if (_theme.isLight && inBattle) {
        _modeBadge.textColor = FLUColor(16, 118, 56, 1.0);
    }
}

- (void)refreshTabVisualsAnimated:(BOOL)animated {
    UIButton *active = nil;
    for (NSInteger i = 0; i < (NSInteger)_tabButtons.count; i++) {
        UIButton *b = _tabButtons[i];
        BOOL on = (i == _selectedTabIndex);
        b.backgroundColor = on ? _theme.tabActiveBg : [UIColor clearColor];
        [b setTitleColor:(on ? _theme.text : _theme.subText) forState:UIControlStateNormal];
        if (on) active = b;
    }
    if (active) {
        CGRect target = CGRectMake(3.0, CGRectGetMidY(active.frame) - 8.0, 3.0, 16.0);
        if (animated) {
            [UIView animateWithDuration:0.22
                                  delay:0
                 usingSpringWithDamping:0.82
                  initialSpringVelocity:0.35
                                options:UIViewAnimationOptionBeginFromCurrentState
                             animations:^{ self->_tabIndicator.frame = target; }
                             completion:nil];
        } else {
            _tabIndicator.frame = target;
        }
        [_sidebar scrollRectToVisible:CGRectInset(active.frame, 0, -6) animated:animated];
    }
}

- (void)handleTabTap:(UIButton *)sender {
    [self selectTabIndex:sender.tag preserveScroll:NO];
}

- (void)selectTabIndex:(NSInteger)index preserveScroll:(BOOL)preserveScroll {
    if (index < 0 || index >= (NSInteger)_tabs.count) return;
    [self endEditing:YES];
    _selectedTabIndex = index;
    [self refreshTabVisualsAnimated:YES];
    [self rebuildActiveTabPreserveScroll:preserveScroll];
    if (self.onTabChanged) self.onTabChanged(index);
}

- (void)rebuildActiveTabPreserveScroll:(BOOL)preserveScroll {
    CGPoint saved = preserveScroll ? _contentScroll.contentOffset : CGPointZero;
    _activePage = nil;
    for (UIView *sub in _contentScroll.subviews) [sub removeFromSuperview];
    if (_selectedTabIndex >= 0 && _selectedTabIndex < (NSInteger)_tabs.count) {
        CW3FluentTabItem *it = _tabs[_selectedTabIndex];
        CW3FluentPage *page = [[CW3FluentPage alloc] initWithScrollView:_contentScroll theme:_theme];
        _activePage = page;
        if (it.builder) it.builder(page);
        [page finalizeLayout];
    }
    CGFloat maxY = MAX(0.0, _contentScroll.contentSize.height - _contentScroll.bounds.size.height);
    _contentScroll.contentOffset = CGPointMake(0, MIN(MAX(0.0, saved.y), maxY));
}

- (void)handleDrag:(UIPanGestureRecognizer *)gr {
    if (!self.superview) return;
    if (gr.state == UIGestureRecognizerStateBegan || gr.state == UIGestureRecognizerStateChanged) {
        CGPoint d = [gr translationInView:self.superview];
        [gr setTranslation:CGPointZero inView:self.superview];
        self.center = CGPointMake(self.center.x + d.x, self.center.y + d.y);
        [self clampToHostBounds:_lastHostBounds safeInsets:_lastSafeInsets];
    } else if (gr.state == UIGestureRecognizerStateEnded || gr.state == UIGestureRecognizerStateCancelled) {
        if (self.onPositionChanged) self.onPositionChanged(self.center);
    }
}

- (void)handleMinimize {
    if (self.onMinimizeRequested) self.onMinimizeRequested();
}

- (void)handleClose {
    if (self.onCloseRequested) self.onCloseRequested();
}

+ (void)showToast:(NSString *)title
           detail:(NSString *)detail
          isError:(BOOL)isError
            theme:(CW3FluentTheme *)theme
         inWindow:(UIWindow *)window {
    if (!window) return;
    CW3FluentTheme *t = theme ?: [CW3FluentTheme themeAtIndex:0];
    UIEdgeInsets insets = window.safeAreaInsets;
    CGFloat w = MIN(290.0, window.bounds.size.width - insets.left - insets.right - 24.0);
    UIFont *tFont = [UIFont boldSystemFontOfSize:11.5];
    UIFont *dFont = [UIFont systemFontOfSize:10.0];
    CGFloat th = title.length ? FLUTextHeight(title, tFont, w - 26.0) : 0.0;
    CGFloat dh = detail.length ? FLUTextHeight(detail, dFont, w - 26.0) : 0.0;
    CGFloat h = 14.0 + th + (dh > 0 ? (2.0 + dh) : 0.0);

    static UIView *g_currentToast = nil;
    if (g_currentToast) {
        [g_currentToast removeFromSuperview];
        g_currentToast = nil;
    }

    UIView *toast = [[UIView alloc] initWithFrame:CGRectMake(
        window.bounds.size.width - insets.right - w - 12.0,
        insets.top + 10.0 - 12.0,
        w,
        h
    )];
    toast.backgroundColor = [t.gradientBottom colorWithAlphaComponent:0.94];
    toast.layer.cornerRadius = 9.0;
    toast.layer.borderWidth = 1.0;
    toast.layer.borderColor = (isError ? FLUColor(235, 86, 86, 0.90) : t.accent).CGColor;
    toast.alpha = 0.0;
    toast.userInteractionEnabled = NO;

    UIView *bar = [[UIView alloc] initWithFrame:CGRectMake(0, 6, 3.0, h - 12.0)];
    bar.backgroundColor = isError ? FLUColor(235, 86, 86, 1.0) : t.accent;
    bar.layer.cornerRadius = 1.5;
    [toast addSubview:bar];

    if (th > 0) {
        UILabel *tl = [[UILabel alloc] initWithFrame:CGRectMake(12.0, 7.0, w - 22.0, th)];
        tl.text = title;
        tl.font = tFont;
        tl.textColor = isError ? FLUColor(255, 130, 130, 1.0) : t.text;
        tl.numberOfLines = 0;
        [toast addSubview:tl];
    }
    if (dh > 0) {
        UILabel *dl = [[UILabel alloc] initWithFrame:CGRectMake(12.0, 7.0 + th + 2.0, w - 22.0, dh)];
        dl.text = detail;
        dl.font = dFont;
        dl.textColor = t.subText;
        dl.numberOfLines = 0;
        [toast addSubview:dl];
    }

    [window addSubview:toast];
    [window bringSubviewToFront:toast];
    g_currentToast = toast;

    [UIView animateWithDuration:0.22 animations:^{
        toast.alpha = 1.0;
        CGRect f = toast.frame;
        f.origin.y += 12.0;
        toast.frame = f;
    }];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.4 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (g_currentToast != toast) return;
        [UIView animateWithDuration:0.25 animations:^{
            toast.alpha = 0.0;
        } completion:^(BOOL finished) {
            [toast removeFromSuperview];
            if (g_currentToast == toast) g_currentToast = nil;
        }];
    });
}

+ (void)promptNumberInWindow:(UIWindow *)window
                       title:(NSString *)title
                     message:(NSString *)message
                defaultValue:(NSString *)defaultValue
                   onConfirm:(void (^)(NSString *rawText))onConfirm {
    UIViewController *vc = window.rootViewController;
    while (vc.presentedViewController) vc = vc.presentedViewController;
    if (!vc) return;

    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title
                                                                   message:message
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField * _Nonnull tf) {
        tf.keyboardType = UIKeyboardTypeNumbersAndPunctuation;
        tf.text = defaultValue ?: @"";
        tf.clearButtonMode = UITextFieldViewModeWhileEditing;
    }];
    [alert addAction:[UIAlertAction actionWithTitle:@"Hủy" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"Xác Nhận" style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull action) {
        NSString *txt = alert.textFields.firstObject.text ?: @"";
        if (onConfirm) onConfirm(txt);
    }]];
    [vc presentViewController:alert animated:YES completion:nil];
}

@end
