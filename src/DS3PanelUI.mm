#import "DS3PanelUI.h"
#import <objc/runtime.h>
#import "DS3Config.h"
#import "DS3Exploits.h"
#import "DS3Link.h"
#import "DS3Macro.h"
#import "CW3Hooks.h"
#import "CW3Logger.h"

static NSString *const kDS3FabX = @"ds3.fab.x";
static NSString *const kDS3FabY = @"ds3.fab.y";

typedef NS_ENUM(NSInteger, DS3Tab) {
    DS3TabAuto = 0,
    DS3TabGold,
    DS3TabDrops,
    DS3TabBypass,
    DS3TabNet,
    DS3TabDeep,
    DS3TabCount
};

@interface DS3PanelUI ()
- (void)refreshIfVisible;
- (void)rebuildTabContent;
- (NSString *)formatValue:(double)v step:(double)step;
@end

@implementation DS3PanelUI {
    UIWindow *_hostWindow;
    UIButton *_fab;
    UIView *_panel;
    UIScrollView *_tabBar;
    UIScrollView *_content;
    UILabel *_statusLabel;
    UILabel *_liveLabel;
    UILabel *_hud;
    UITextView *_netView;
    NSTimer *_uiTimer;
    NSInteger _tab;
    BOOL _isOpen;
    BOOL _isAnimating;
    NSMutableArray *_toggleSetters;
    NSMutableArray *_sliderSetters;
    NSTimer *_saveTimer;
    UILabel *_macroLabel;
    BOOL _panelDragging;
}

+ (instancetype)shared {
    static DS3PanelUI *inst;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ inst = [[DS3PanelUI alloc] init]; });
    return inst;
}

#pragma mark - attach

- (void)attachToWindow:(UIWindow *)window {
    if (!window || _fab) return;
    _hostWindow = window;
    CGSize scr = window.bounds.size;

    UIButton *fab = [UIButton buttonWithType:UIButtonTypeSystem];
    fab.frame = CGRectMake(scr.width - 64, scr.height * 0.32, 54, 34);
    fab.backgroundColor = [UIColor colorWithRed:0.32 green:0.16 blue:0.62 alpha:0.95];
    [fab setTitle:@"DS3" forState:UIControlStateNormal];
    [fab setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    fab.titleLabel.font = [UIFont boldSystemFontOfSize:14];
    fab.layer.cornerRadius = 10;
    fab.layer.borderWidth = 1.0;
    fab.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.35].CGColor;
    [fab addTarget:self action:@selector(togglePanelFromFab) forControlEvents:UIControlEventTouchUpInside];
    [fab addGestureRecognizer:[[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(handleFabPan:)]];
    [window addSubview:fab];
    _fab = fab;

    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    if ([ud objectForKey:kDS3FabX]) fab.center = CGPointMake([ud doubleForKey:kDS3FabX], [ud doubleForKey:kDS3FabY]);

    UILabel *hud = [[UILabel alloc] initWithFrame:CGRectMake(8, window.bounds.size.height - 26, window.bounds.size.width - 80, 18)];
    hud.font = [UIFont boldSystemFontOfSize:10.5];
    hud.textColor = [UIColor colorWithRed:0.75 green:0.70 blue:1.0 alpha:0.95];
    hud.backgroundColor = [UIColor colorWithWhite:0 alpha:0.35];
    hud.hidden = YES;
    [window addSubview:hud];
    _hud = hud;

    [self buildPanelWithWindow:window];
    [[DS3Exploits shared] start];
    CW3LogInfo(@"DS3", @"vàng/crystal panel attached");
}

- (void)handleFabPan:(UIPanGestureRecognizer *)gr {
    UIView *v = gr.view;
    UIView *bounds = v.superview;
    CGPoint t = [gr translationInView:bounds];
    CGPoint c = CGPointMake(v.center.x + t.x, v.center.y + t.y);
    CGFloat hw = v.bounds.size.width * 0.5, hh = v.bounds.size.height * 0.5;
    c.x = MAX(hw, MIN(c.x, bounds.bounds.size.width - hw));
    c.y = MAX(hh, MIN(c.y, bounds.bounds.size.height - hh));
    v.center = c;
    [gr setTranslation:CGPointZero inView:bounds];
    if (gr.state == UIGestureRecognizerStateEnded) {
        NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
        [ud setDouble:c.x forKey:kDS3FabX];
        [ud setDouble:c.y forKey:kDS3FabY];
        [ud synchronize];
    }
}

#pragma mark - shell

- (void)buildPanelWithWindow:(UIWindow *)window {
    // Compact card: never wider than 320pt, never taller than most of the screen.
    CGFloat w = MIN(320.0, window.bounds.size.width - 28.0);
    CGFloat h = MIN(window.bounds.size.height - 90.0, 520.0);

    UIView *panel = [[UIView alloc] initWithFrame:CGRectMake(window.bounds.size.width, 33, w, h)];
    panel.backgroundColor = [UIColor colorWithRed:0.045 green:0.055 blue:0.10 alpha:0.97];
    panel.layer.cornerRadius = 14;
    panel.layer.borderWidth = 1.0;
    panel.layer.borderColor = [UIColor colorWithRed:0.45 green:0.35 blue:0.95 alpha:0.55].CGColor;
    panel.hidden = YES;

    UILabel *title = [[UILabel alloc] initWithFrame:CGRectMake(14, 8, w - 60, 24)];
    title.text = @"DS3 — Vàng & Crystal";
    title.textColor = [UIColor colorWithRed:0.62 green:0.55 blue:1.0 alpha:1.0];
    title.font = [UIFont boldSystemFontOfSize:15];
    [panel addSubview:title];

    UIButton *close = [UIButton buttonWithType:UIButtonTypeSystem];
    close.frame = CGRectMake(w - 40, 5, 32, 30);
    [close setTitle:@"✕" forState:UIControlStateNormal];
    [close setTitleColor:[UIColor lightGrayColor] forState:UIControlStateNormal];
    [close addTarget:self action:@selector(closePanel) forControlEvents:UIControlEventTouchUpInside];
    [panel addSubview:close];

    _statusLabel = [[UILabel alloc] initWithFrame:CGRectMake(14, 32, w - 28, 16)];
    _statusLabel.textColor = [UIColor colorWithWhite:0.72 alpha:1.0];
    _statusLabel.font = [UIFont systemFontOfSize:10.5];
    _statusLabel.text = @"ready";
    [panel addSubview:_statusLabel];

    _tabBar = [[UIScrollView alloc] initWithFrame:CGRectMake(8, 52, w - 16, 32)];
    _tabBar.showsHorizontalScrollIndicator = NO;
    [panel addSubview:_tabBar];

    _content = [[UIScrollView alloc] initWithFrame:CGRectMake(10, 90, w - 20, h - 96)];
    _content.showsVerticalScrollIndicator = YES;
    [panel addSubview:_content];

    [window addSubview:panel];
    _panel = panel;

    UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(handlePanelPan:)];
    pan.cancelsTouchesInView = NO;   // keep the buttons/scroll working
    [panel addGestureRecognizer:pan];

    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    if ([defaults objectForKey:@"ds3_panel_y"]) {
        CGPoint saved = CGPointMake([defaults doubleForKey:@"ds3_panel_x"], [defaults doubleForKey:@"ds3_panel_y"]);
        if (saved.y > 0) panel.center = saved;
    }

    [self buildTabBar];
    _tab = DS3TabAuto;
    [self rebuildTabContent];

    __weak typeof(self) weakSelf = self;
    _uiTimer = [NSTimer scheduledTimerWithTimeInterval:0.6 repeats:YES block:^(NSTimer *t) {
        [weakSelf refreshIfVisible];
    }];
}

- (void)buildTabBar {
    NSArray<NSString *> *names = @[@"AUTO", @"GOLD", @"CRYSTAL", @"BYPASS", @"LOG", @"DEEP"];
    CGFloat x = 0;
    for (NSInteger i = 0; i < (NSInteger)names.count; i++) {
        UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
        b.tag = i;
        [b setTitle:names[i] forState:UIControlStateNormal];
        b.titleLabel.font = [UIFont boldSystemFontOfSize:10.5];
        CGSize size = [names[i] sizeWithAttributes:@{NSFontAttributeName: [UIFont boldSystemFontOfSize:10.5]}];
        CGFloat bw = MAX(58.0, size.width + 18.0);
        b.frame = CGRectMake(x, 0, bw, 30);
        b.layer.cornerRadius = 7;
        b.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.06];
        [b setTitleColor:[UIColor colorWithWhite:0.85 alpha:1.0] forState:UIControlStateNormal];
        [b addTarget:self action:@selector(onTabTapped:) forControlEvents:UIControlEventTouchUpInside];
        [_tabBar addSubview:b];
        x += bw + 6;
    }
    _tabBar.contentSize = CGSizeMake(x, 32);
}

- (void)onTabTapped:(UIButton *)sender { _tab = sender.tag; [self rebuildTabContent]; }

- (void)highlightTabs {
    for (UIView *v in _tabBar.subviews) {
        if (![v isKindOfClass:[UIButton class]]) continue;
        UIButton *b = (UIButton *)v;
        BOOL on = (b.tag == _tab);
        b.backgroundColor = on ? [UIColor colorWithRed:0.42 green:0.30 blue:0.82 alpha:0.95]
                               : [UIColor colorWithWhite:1.0 alpha:0.06];
        [b setTitleColor:(on ? [UIColor whiteColor] : [UIColor colorWithWhite:0.85 alpha:1.0])
                forState:UIControlStateNormal];
    }
}

- (void)togglePanelFromFab { if (_isOpen) [self closePanel]; else [self openPanel]; }

- (void)scheduleSave {
    [_saveTimer invalidate];
    __weak typeof(self) weakSelf = self;
    _saveTimer = [NSTimer scheduledTimerWithTimeInterval:0.6 repeats:NO block:^(NSTimer *t) {
        [weakSelf flushSave];
    }];
}

- (void)flushSave { [[DS3Config shared] save]; }

- (void)openPanel {
    if (_isOpen || _isAnimating || !_panel) return;
    _isOpen = YES;
    _isAnimating = YES;
    _panel.hidden = NO;
    [self rebuildTabContent];
    CGFloat y = _panel.center.y;
    CGFloat x = (_panel.superview.bounds.size.width - _panel.bounds.size.width) * 0.5;
    [UIView animateWithDuration:0.28 animations:^{
        self->_panel.frame = CGRectMake(x, y - self->_panel.bounds.size.height * 0.5,
                                        self->_panel.bounds.size.width, self->_panel.bounds.size.height);
    } completion:^(BOOL finished) {
        self->_isAnimating = NO;
        [self refreshIfVisible];
    }];
}

- (void)closePanel {
    if (!_isOpen || _isAnimating) return;
    _isAnimating = YES;
    CGFloat offX = _panel.superview.bounds.size.width;
    CGFloat y = _panel.frame.origin.y;
    [UIView animateWithDuration:0.24 animations:^{
        self->_panel.frame = CGRectMake(offX, y, self->_panel.bounds.size.width, self->_panel.bounds.size.height);
    } completion:^(BOOL finished) {
        self->_panel.hidden = YES;
        self->_isOpen = NO;
        self->_isAnimating = NO;
        [[DS3Config shared] save];
    }];
}

/// Drag the card by its header only, so the inner scroll view keeps working.
- (void)handlePanelPan:(UIPanGestureRecognizer *)gr {
    if (gr.state == UIGestureRecognizerStateBegan) {
        CGPoint p = [gr locationInView:_panel];
        _panelDragging = (p.y <= 44.0);
    }
    if (!_panelDragging || !_panel.superview) return;

    UIView *sup = _panel.superview;
    CGPoint t = [gr translationInView:sup];
    CGPoint c = CGPointMake(_panel.center.x + t.x, _panel.center.y + t.y);
    CGFloat hw = _panel.bounds.size.width * 0.5, hh = _panel.bounds.size.height * 0.5;
    c.x = MAX(hw, MIN(c.x, sup.bounds.size.width - hw));
    c.y = MAX(hh, MIN(c.y, sup.bounds.size.height - hh));
    _panel.center = c;
    [gr setTranslation:CGPointZero inView:sup];

    if (gr.state == UIGestureRecognizerStateEnded || gr.state == UIGestureRecognizerStateCancelled) {
        _panelDragging = NO;
        NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
        [ud setDouble:c.x forKey:@"ds3_panel_x"];
        [ud setDouble:c.y forKey:@"ds3_panel_y"];
        [ud synchronize];
    }
}

- (void)refreshIfVisible {
    DS3Exploits *ex = [DS3Exploits shared];
    CW3RuntimeSnapshot s = [[CW3Hooks shared] snapshot];

    _hud.hidden = !s.inBattle;
    if (s.inBattle) _hud.text = [ex hudLine];

    if (!_panel || _panel.hidden) return;
    _statusLabel.text = [NSString stringWithFormat:@"%@  ·  MCP %@", [ex statusLine], [[DS3Link shared] statusLine]];
    if (_macroLabel && _macroLabel.superview) _macroLabel.text = [[DS3Macro shared] statusLine];
    if (_tab == DS3TabNet && _netView) {
        NSArray<NSString *> *lines = [ex netLines];
        _netView.text = [lines componentsJoinedByString:@"\n"];
        if (_netView.text.length > 0) [_netView scrollRangeToVisible:NSMakeRange(_netView.text.length - 1, 1)];
    }
    if (_liveLabel) {
        _liveLabel.text = [NSString stringWithFormat:@"mode %d | gold %lld | Δ %+lld | green %lld | purple %lld",
                           s.battleMode, (long long)s.battleGold,
                           (long long)[ex lastMoneyDelta], (long long)[ex lastGreen], (long long)[ex lastPurple]];
    }
}

#pragma mark - builders

- (CGFloat)addSection:(NSString *)text y:(CGFloat)y {
    UILabel *lbl = [[UILabel alloc] initWithFrame:CGRectMake(2, y + 4, _content.bounds.size.width - 4, 18)];
    lbl.text = text;
    lbl.textColor = [UIColor colorWithRed:0.98 green:0.80 blue:0.36 alpha:1.0];
    lbl.font = [UIFont boldSystemFontOfSize:11.5];
    [_content addSubview:lbl];
    return y + 24;
}

- (CGFloat)addNote:(NSString *)text y:(CGFloat)y {
    CGFloat w = _content.bounds.size.width - 4;
    NSDictionary *attrs = @{NSFontAttributeName: [UIFont systemFontOfSize:10.5]};
    CGRect r = [text boundingRectWithSize:CGSizeMake(w, CGFLOAT_MAX) options:NSStringDrawingUsesLineFragmentOrigin attributes:attrs context:nil];
    UILabel *lbl = [[UILabel alloc] initWithFrame:CGRectMake(2, y, w, r.size.height + 2)];
    lbl.numberOfLines = 0;
    lbl.text = text;
    lbl.font = attrs[NSFontAttributeName];
    lbl.textColor = [UIColor colorWithWhite:0.62 alpha:1.0];
    [_content addSubview:lbl];
    return y + r.size.height + 8;
}

- (CGFloat)addTextBlock:(NSString *)text height:(CGFloat)h y:(CGFloat)y {
    UITextView *tv = [[UITextView alloc] initWithFrame:CGRectMake(2, y, _content.bounds.size.width - 4, h)];
    tv.editable = NO;
    tv.backgroundColor = [UIColor colorWithWhite:0.0 alpha:0.40];
    tv.textColor = [UIColor colorWithRed:0.70 green:0.88 blue:0.75 alpha:1.0];
    UIFont *mono = [UIFont fontWithName:@"Menlo" size:9.0];
    tv.font = mono ?: [UIFont systemFontOfSize:9.0];
    tv.layer.cornerRadius = 7;
    tv.text = text;
    [_content addSubview:tv];
    return y + h + 6;
}

- (CGFloat)addToggle:(NSString *)title value:(BOOL)value setter:(void (^)(BOOL))setter y:(CGFloat)y {
    CGFloat w = _content.bounds.size.width;
    UILabel *lbl = [[UILabel alloc] initWithFrame:CGRectMake(2, y + 2, w - 62, 22)];
    lbl.text = title;
    lbl.textColor = [UIColor colorWithWhite:0.93 alpha:1.0];
    lbl.font = [UIFont systemFontOfSize:12.0];
    [_content addSubview:lbl];

    UISwitch *sw = [[UISwitch alloc] initWithFrame:CGRectMake(w - 52, y - 2, 50, 30)];
    sw.on = value;
    sw.transform = CGAffineTransformMakeScale(0.72, 0.72);
    sw.tag = _toggleSetters.count;
    [_toggleSetters addObject:[setter copy]];
    [sw addTarget:self action:@selector(onToggle:) forControlEvents:UIControlEventValueChanged];
    [_content addSubview:sw];
    return y + 30;
}

- (CGFloat)addSlider:(NSString *)title min:(double)mn max:(double)mx value:(double)val
               step:(double)step setter:(void (^)(double))setter y:(CGFloat)y {
    CGFloat w = _content.bounds.size.width;
    UILabel *lbl = [[UILabel alloc] initWithFrame:CGRectMake(2, y, w - 96, 18)];
    lbl.text = title;
    lbl.textColor = [UIColor colorWithWhite:0.93 alpha:1.0];
    lbl.font = [UIFont systemFontOfSize:12.0];
    [_content addSubview:lbl];

    UILabel *valueLbl = [[UILabel alloc] initWithFrame:CGRectMake(w - 92, y, 90, 18)];
    valueLbl.textAlignment = NSTextAlignmentRight;
    valueLbl.textColor = [UIColor colorWithRed:0.55 green:0.85 blue:1.0 alpha:1.0];
    valueLbl.font = [UIFont boldSystemFontOfSize:11.0];
    valueLbl.text = [self formatValue:val step:step];
    [_content addSubview:valueLbl];

    UISlider *slider = [[UISlider alloc] initWithFrame:CGRectMake(2, y + 20, w - 4, 26)];
    slider.minimumValue = (float)mn;
    slider.maximumValue = (float)mx;
    slider.value = (float)val;
    slider.tag = _sliderSetters.count;
    void (^setBlock)(double) = [setter copy];
    [_content addSubview:slider];
    [_sliderSetters addObject:setBlock];
    objc_setAssociatedObject(slider, "ds3.valueLabel", valueLbl, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(slider, "ds3.step", @(step), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [slider addTarget:self action:@selector(onSlider:) forControlEvents:UIControlEventValueChanged];
    return y + 50;
}

- (NSString *)formatValue:(double)v step:(double)step {
    if (step >= 1.0) return [NSString stringWithFormat:@"%lld", (long long)llround(v)];
    return [NSString stringWithFormat:@"%.1f", v];
}

- (CGFloat)addButton:(NSString *)title color:(UIColor *)color action:(void (^)(void))action y:(CGFloat)y {
    CGFloat w = _content.bounds.size.width;
    UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
    b.frame = CGRectMake(2, y, w - 4, 32);
    [b setTitle:title forState:UIControlStateNormal];
    [b setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    b.titleLabel.font = [UIFont boldSystemFontOfSize:12.0];
    b.backgroundColor = color;
    b.layer.cornerRadius = 8;
    [b addTarget:self action:@selector(onButtonTapped:) forControlEvents:UIControlEventTouchUpInside];
    objc_setAssociatedObject(b, "ds3.action", [action copy], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [_content addSubview:b];
    return y + 38;
}

- (CGFloat)addButtonRow:(NSArray<NSString *> *)titles
                 colors:(NSArray<UIColor *> *)colors
                actions:(NSArray *)actions
                      y:(CGFloat)y {
    CGFloat w = _content.bounds.size.width;
    CGFloat gap = 6.0;
    CGFloat bw = (w - 4 - gap * (CGFloat)(titles.count - 1)) / (CGFloat)titles.count;
    for (NSInteger i = 0; i < (NSInteger)titles.count; i++) {
        UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
        b.frame = CGRectMake(2 + i * (bw + gap), y, bw, 30);
        [b setTitle:titles[i] forState:UIControlStateNormal];
        [b setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
        b.titleLabel.font = [UIFont boldSystemFontOfSize:11.0];
        b.backgroundColor = (i < (NSInteger)colors.count) ? colors[i] : [UIColor darkGrayColor];
        b.layer.cornerRadius = 7;
        if (i < (NSInteger)actions.count) objc_setAssociatedObject(b, "ds3.action", [actions[i] copy], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [b addTarget:self action:@selector(onButtonTapped:) forControlEvents:UIControlEventTouchUpInside];
        [_content addSubview:b];
    }
    return y + 36;
}

- (void)onToggle:(UISwitch *)sw {
    if (sw.tag < 0 || sw.tag >= (NSInteger)_toggleSetters.count) return;
    void (^setter)(BOOL) = _toggleSetters[sw.tag];
    if (setter) setter(sw.on);
    [self scheduleSave];
}

- (void)onSlider:(UISlider *)slider {
    double step = [objc_getAssociatedObject(slider, "ds3.step") doubleValue];
    double v = slider.value;
    if (step >= 1.0) v = round(v / step) * step;
    UILabel *lbl = objc_getAssociatedObject(slider, "ds3.valueLabel");
    lbl.text = [self formatValue:v step:step];
    if (slider.tag >= 0 && slider.tag < (NSInteger)_sliderSetters.count) {
        void (^setter)(double) = _sliderSetters[slider.tag];
        if (setter) setter(v);
    }
    [self scheduleSave];
}

- (void)onButtonTapped:(UIButton *)b {
    void (^action)(void) = objc_getAssociatedObject(b, "ds3.action");
    if (action) action();
    [self scheduleSave];
}

#pragma mark - tabs

- (void)rebuildTabContent {
    for (UIView *v in _content.subviews) [v removeFromSuperview];
    _toggleSetters = [NSMutableArray array];
    _sliderSetters = [NSMutableArray array];
    _liveLabel = nil;
    _netView = nil;
    [self highlightTabs];

    CGFloat y = 4;
    switch (_tab) {
        case DS3TabAuto:  y = [self buildAutoTab:y]; break;
        case DS3TabGold:  y = [self buildGoldTab:y]; break;
        case DS3TabDrops: y = [self buildCrystalTab:y]; break;
        case DS3TabBypass: y = [self buildBypassTab:y]; break;
        case DS3TabNet:   y = [self buildNetTab:y]; break;
        case DS3TabDeep:  y = [self buildDeepTab:y]; break;
        default: break;
    }
    _content.contentSize = CGSizeMake(_content.bounds.size.width, y + 20);
    [self refreshIfVisible];
}

#pragma mark - auto loop controls

- (CGFloat)addStepper:(NSString *)title key:(NSString *)key min:(NSInteger)mn max:(NSInteger)mx y:(CGFloat)y {
    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    NSInteger v = [ud integerForKey:key];
    if (v < mn) v = mn;
    if (v > mx) v = mx;
    CGFloat w = _content.bounds.size.width;
    UILabel *lbl = [[UILabel alloc] initWithFrame:CGRectMake(4, y, w - 124, 26)];
    lbl.text = [NSString stringWithFormat:@"%@: %ld", title, (long)v];
    lbl.font = [UIFont systemFontOfSize:11.5];
    lbl.textColor = [UIColor colorWithWhite:0.82 alpha:1.0];
    [_content addSubview:lbl];
    for (NSInteger i = 0; i < 2; i++) {
        UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
        b.frame = CGRectMake(w - 118 + i * 60, y, 56, 26);
        [b setTitle:(i == 0 ? @"−" : @"+") forState:UIControlStateNormal];
        [b setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
        b.titleLabel.font = [UIFont boldSystemFontOfSize:15];
        b.backgroundColor = [UIColor colorWithWhite:0.24 alpha:1.0];
        b.layer.cornerRadius = 8;
        b.tag = (i == 0 ? -1 : 1);
        b.accessibilityLabel = key;   // the handler reads the key back from here
        [b addTarget:self action:@selector(onStepperTapped:) forControlEvents:UIControlEventTouchUpInside];
        [_content addSubview:b];
    }
    return y + 31;
}

- (void)onStepperTapped:(UIButton *)b {
    NSString *key = b.accessibilityLabel;
    if (!key.length) return;
    NSInteger mx = 999;
    if ([key isEqualToString:@"ds3_loop_diff"]) mx = 5;
    else if ([key isEqualToString:@"ds3_loop_stage"]) mx = 300;
    else if ([key isEqualToString:@"ds3_loop_level"]) mx = 30;
    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    NSInteger v = [ud integerForKey:key] + b.tag;
    if (v < 1) v = 1;
    if (v > mx) v = mx;
    [ud setInteger:v forKey:key];
    [ud synchronize];
    [self rebuildTabContent];
}

- (CGFloat)buildAutoTab:(CGFloat)y {
    DS3Config *c = [DS3Config shared];
    DS3Exploits *ex = [DS3Exploits shared];
    __weak typeof(self) weakSelf = self;

    // ---- one-tap auto loop (macro record/replay) ----
    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    BOOL gunner = ([ud integerForKey:@"ds3_loop_mode"] == 0);
    UIColor *teal = [UIColor colorWithRed:0.10 green:0.45 blue:0.55 alpha:1.0];
    UIColor *violet = [UIColor colorWithRed:0.40 green:0.22 blue:0.70 alpha:1.0];
    UIColor *grey = [UIColor colorWithWhite:0.20 alpha:1.0];

    y = [self addSection:@"AUTO LOOP — GUNNER / MAP" y:y];
    y = [self addButtonRow:@[ gunner ? @"GUNNER ✓" : @"GUNNER", gunner ? @"MAP" : @"MAP ✓" ]
                     colors:@[ gunner ? violet : grey, gunner ? grey : violet ]
                    actions:@[^{ [ud setInteger:0 forKey:@"ds3_loop_mode"]; [weakSelf rebuildTabContent]; },
                              ^{ [ud setInteger:1 forKey:@"ds3_loop_mode"]; [weakSelf rebuildTabContent]; }]
                        y:y];
    y = [self addStepper:@"Difficulty" key:@"ds3_loop_diff" min:1 max:5 y:y];
    y = [self addStepper:@"Stage" key:@"ds3_loop_stage" min:1 max:300 y:y];
    y = [self addStepper:@"Level" key:@"ds3_loop_level" min:1 max:30 y:y];
    y = [self addNote:@"Gunner: vào 1 trận trước, HỌC NEXT, bấm next/retry ở bảng kết quả, rồi BẬT LOOP. Map: HỌC ENTRY khi đi từ menu vào màn, HỌC NEXT như trên. Difficulty/Stage/Level hiện chỉ ghi nhớ lựa chọn — chọn thật vẫn bằng tay lúc HỌC." y:y];
    y = [self addButtonRow:@[@"HỌC ENTRY", @"HỌC NEXT", @"DỪNG HỌC"]
                     colors:@[teal, violet, [UIColor colorWithRed:0.55 green:0.25 blue:0.20 alpha:1.0]]
                    actions:@[^{ [[DS3Macro shared] startLearning:0]; [weakSelf rebuildTabContent]; },
                              ^{ [[DS3Macro shared] startLearning:1]; [weakSelf rebuildTabContent]; },
                              ^{ [[DS3Macro shared] stopLearning]; [weakSelf rebuildTabContent]; }]
                        y:y];
    y = [self addButtonRow:@[@"CHẠY ENTRY", @"CHẠY NEXT"]
                     colors:@[teal, violet]
                    actions:@[^{ [[DS3Macro shared] replaySlot:0]; },
                              ^{ [[DS3Macro shared] replaySlot:1]; }]
                        y:y];
    y = [self addButtonRow:@[@"BẬT LOOP", @"TẮT LOOP", @"XOÁ"]
                     colors:@[violet, [UIColor darkGrayColor], [UIColor darkGrayColor]]
                    actions:@[^{ [[DS3Macro shared] setLoopOn:YES]; [weakSelf rebuildTabContent]; },
                              ^{ [[DS3Macro shared] setLoopOn:NO]; [weakSelf rebuildTabContent]; },
                              ^{ [[DS3Macro shared] clearSlot:0]; [[DS3Macro shared] clearSlot:1];
                                 [weakSelf rebuildTabContent]; }]
                        y:y];

    _macroLabel = [[UILabel alloc] initWithFrame:CGRectMake(2, y, _content.bounds.size.width - 4, 16)];
    _macroLabel.font = [UIFont systemFontOfSize:10.0];
    _macroLabel.textColor = [UIColor colorWithRed:0.55 green:0.90 blue:1.0 alpha:1.0];
    _macroLabel.text = [[DS3Macro shared] statusLine];
    [_content addSubview:_macroLabel];
    y += 22;

    y = [self addSection:@"ADVENTURE MAP — WIN NGAY" y:y];
    y = [self addToggle:@"Tự win mỗi trận (hạ thành địch còn 1 máu)" value:c.autoWinMap setter:^(BOOL on) {
        DS3Config *cc = [DS3Config shared];
        cc.autoWinMap = on;
        [cc save];
    } y:y];
    y = [self addButtonRow:@[@"WIN NGAY", @"CHẬM HƠN", @"NHANH HƠN"]
                     colors:@[violet, grey, grey]
                    actions:@[^{ int n = [[DS3Exploits shared] softenWinMap];
                                  CW3LogInfo(@"DS3", @"win-ngay: softened=%d", n); },
                              ^{ DS3Config *cc = [DS3Config shared];
                                 cc.autoWinMapDelayTicks = MIN(150, cc.autoWinMapDelayTicks + 10);
                                 [cc save]; [weakSelf rebuildTabContent]; },
                              ^{ DS3Config *cc = [DS3Config shared];
                                 cc.autoWinMapDelayTicks = MAX(5, cc.autoWinMapDelayTicks - 10);
                                 [cc save]; [weakSelf rebuildTabContent]; }]
                        y:y];
    y = [self addNote:[NSString stringWithFormat:@"Bật → vào map, sau %ld giây thành địch còn 1 máu, lính bắn 1 phát là win + hiện bảng thưởng như thường. 'WIN NGAY' hạ tay giữa trận.", (long)(c.autoWinMapDelayTicks / 10)] y:y];

    y = [self addSection:@"1 NÚT — BẬT RỒI CHƠI" y:y];
    y = [self addNote:@"Bật, vào map hard chơi bình thường. Mỗi trận app tự ghi số. Xong bấm COPY REPORT đưa tôi." y:y];

    y = [self addToggle:@"BẬT HẾT (vàng + crystal)" value:c.autoMode setter:^(BOOL on) {
        DS3Config *cc = [DS3Config shared];
        cc.autoMode = on;
        if (on) {
            cc.goldOverrideOn = YES;
            cc.autoCalOn = YES;
            if (cc.goldTarget < 8000) cc.goldTarget = 8000;
            cc.dropOverrideOn = YES;
            cc.slotGoldBox = YES;
            cc.slotCrystal = YES;
            cc.slotDrop3 = YES;
            cc.slotDrop4 = NO;
            cc.slotGunnerPiece = YES;
            cc.playtimeProbeOn = YES;
            cc.autoLogOn = YES;
            cc.netRingOn = YES;
            cc.burstOn = NO;
        } else {
            cc.goldOverrideOn = NO;
            cc.autoCalOn = NO;
            cc.dropOverrideOn = NO;
        }
        [cc save];
        [[DS3Exploits shared] applyOnce];
        [weakSelf rebuildTabContent];
    } y:y];

    _liveLabel = [[UILabel alloc] initWithFrame:CGRectMake(2, y, _content.bounds.size.width - 4, 16)];
    _liveLabel.font = [UIFont systemFontOfSize:10.0];
    _liveLabel.textColor = [UIColor colorWithWhite:0.62 alpha:1.0];
    [_content addSubview:_liveLabel];
    y += 20;

    y = [self addButtonRow:@[@"COPY REPORT", @"LƯU FILE", @"XOÁ LOG"]
                     colors:@[[UIColor colorWithRed:0.24 green:0.30 blue:0.62 alpha:1.0],
                              [UIColor darkGrayColor], [UIColor darkGrayColor]]
                    actions:@[^{
                                  NSString *report = [[DS3Exploits shared] autoReport];
                                  [UIPasteboard generalPasteboard].string = report;
                                  CW3LogInfo(@"DS3", @"report copied (%lu chars)", (unsigned long)report.length);
                               },
                              ^{
                                  NSString *report = [[DS3Exploits shared] autoReport];
                                  NSString *docs = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject;
                                  NSString *path = [docs stringByAppendingPathComponent:@"ds3_report.txt"];
                                  [report writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:nil];
                               },
                              ^{
                                  [[DS3Exploits shared] clearHistory];
                                  [[DS3Exploits shared] clearNetLines];
                                  [weakSelf rebuildTabContent];
                               }]
                          y:y];

    y = [self addSection:@"REPORT" y:y];
    y = [self addTextBlock:[ex autoReport] height:260 y:y];
    return y;
}

- (CGFloat)buildGoldTab:(CGFloat)y {
    DS3Config *c = [DS3Config shared];
    DS3Exploits *ex = [DS3Exploits shared];
    __weak typeof(self) weakSelf = self;

    y = [self addSection:@"VÀNG — map Adventure (cmd 108)" y:y];
    y = [self addToggle:@"Bật override vàng" value:c.goldOverrideOn setter:^(BOOL on) { c.goldOverrideOn = on; } y:y];
    y = [self addSlider:@"Vàng mỗi trận" min:1000 max:20000 value:(double)c.goldTarget step:250
                 setter:^(double v) { c.goldTarget = (int64_t)v; } y:y];
    y = [self addButtonRow:@[@"8.000", @"10.000", @"12.000", @"20.000"]
                     colors:@[[UIColor colorWithRed:0.16 green:0.45 blue:0.28 alpha:1.0],
                              [UIColor colorWithRed:0.42 green:0.34 blue:0.12 alpha:1.0],
                              [UIColor colorWithRed:0.48 green:0.22 blue:0.22 alpha:1.0],
                              [UIColor colorWithRed:0.48 green:0.22 blue:0.22 alpha:1.0]]
                    actions:@[^{ [DS3Config shared].goldTarget = 8000;  [weakSelf rebuildTabContent]; },
                              ^{ [DS3Config shared].goldTarget = 10000; [weakSelf rebuildTabContent]; },
                              ^{ [DS3Config shared].goldTarget = 12000; [weakSelf rebuildTabContent]; },
                              ^{ [DS3Config shared].goldTarget = 20000; [weakSelf rebuildTabContent]; }]
                          y:y];

    y = [self addSection:@"TỰ DÒ TRẦN" y:y];
    y = [self addToggle:@"Tự dò (mỗi trận +bước)" value:c.autoCalOn setter:^(BOOL on) {
        c.autoCalOn = on;
        if (on) c.goldOverrideOn = YES;
    } y:y];
    y = [self addSlider:@"Bước tăng" min:50 max:1000 value:(double)c.autoCalStep step:50 setter:^(double v) { c.autoCalStep = (NSInteger)v; } y:y];
    y = [self addSlider:@"Trần tối đa" min:1000 max:50000 value:(double)c.autoCalMax step:500 setter:^(double v) { c.autoCalMax = (int64_t)v; } y:y];
    y = [self addNote:@"Thắng → Δ>=target thì +bước. Bị nuốt → khoá trần đã học, tự tắt. Trần lưu theo stage." y:y];

    y = [self addSection:@"TRẦN ĐÃ HỌC" y:y];
    y = [self addTextBlock:[ex stageCapsText] height:76 y:y];
    y = [self addButtonRow:@[@"Xoá trần", @"Copy lịch sử"]
                     colors:@[[UIColor darkGrayColor], [UIColor colorWithRed:0.24 green:0.30 blue:0.62 alpha:1.0]]
                    actions:@[^{ [[DS3Config shared] clearCaps]; [weakSelf rebuildTabContent]; },
                              ^{ [UIPasteboard generalPasteboard].string = [[[DS3Exploits shared] history] componentsJoinedByString:@"\n"]; }]
                          y:y];
    y = [self addTextBlock:[[ex history] componentsJoinedByString:@"\n"] height:96 y:y];

    y = [self addSection:@"PLAYTIME" y:y];
    y = [self addToggle:@"Playtime boost" value:c.playtimeBoostOn setter:^(BOOL on) { c.playtimeBoostOn = on; } y:y];
    y = [self addSlider:@"Playtime ×" min:1 max:10 value:c.playtimeMult step:1 setter:^(double v) { c.playtimeMult = v; } y:y];
    y = [self addButtonRow:@[@"Bơm vàng", @"Đọc bonus", @"Đọc earned"]
                     colors:@[[UIColor colorWithRed:0.24 green:0.30 blue:0.62 alpha:1.0],
                              [UIColor darkGrayColor], [UIColor darkGrayColor]]
                    actions:@[^{ [[DS3Exploits shared] injectGoldNow:[DS3Config shared].goldTarget]; },
                              ^{ CW3LogInfo(@"DS3", @"bonus=%lld", (long long)[[CW3Hooks shared] ds3ReadAdventureBonus]); },
                              ^{ CW3LogInfo(@"DS3", @"earned=%lld", (long long)[[CW3Hooks shared] ds3ReadAdventureEarned]); }]
                          y:y];

    y = [self addSection:@"SPAM WIN (gửi lại trận thắng)" y:y];
    y = [self addNote:@"Gửi lại packet cmd 108 vừa bắt được, cách nhau 0,7s, mỗi lần seq mới + playtime lệch. Xem ví có cộng thêm không." y:y];
    y = [self addButtonRow:@[@"x3", @"x5", @"x10"]
                     colors:@[[UIColor colorWithRed:0.30 green:0.22 blue:0.10 alpha:1.0],
                              [UIColor colorWithRed:0.36 green:0.24 blue:0.10 alpha:1.0],
                              [UIColor colorWithRed:0.42 green:0.26 blue:0.10 alpha:1.0]]
                    actions:@[^{ [[DS3Exploits shared] spamWin:3]; },
                              ^{ [[DS3Exploits shared] spamWin:5]; },
                              ^{ [[DS3Exploits shared] spamWin:10]; }]
                          y:y];
    return y;
}

- (CGFloat)buildCrystalTab:(CGFloat)y {
    DS3Config *c = [DS3Config shared];
    __weak typeof(self) weakSelf = self;
    y = [self addSection:@"CRYSTAL XANH — Mode 23 (cmd 102)" y:y];
    y = [self addNote:@"Chỉ Mode 23 gửi crystal lên server (Drops[1]). Muốn đổi số ví hiển thị (vàng/tím/xanh) hãy dùng tab BYPASS; giao dịch thật vẫn do server quyết định." y:y];
    y = [self addButton:@"BẬT TEST MODE 23 (5 crystal/trận)" color:[UIColor colorWithRed:0.36 green:0.22 blue:0.62 alpha:1.0]
                 action:^{
        DS3Config *cc = [DS3Config shared];
        cc.dropOverrideOn = YES;
        cc.slotCrystal = YES;
        cc.dropAmount1 = 5;
        cc.dropAutoOn = YES;
        cc.autoLogOn = YES;
        cc.netRingOn = YES;
        [cc save];
        [weakSelf rebuildTabContent];
    } y:y];
    y = [self addToggle:@"Bật override crystal" value:c.dropOverrideOn setter:^(BOOL on) { c.dropOverrideOn = on; } y:y];
    y = [self addToggle:@"Tự dò ngưỡng (ăn thì x2, bị chặn thì giảm)" value:c.dropAutoOn setter:^(BOOL on) { c.dropAutoOn = on; } y:y];

    y = [self addSection:@"SLOT 1 — CRYSTAL" y:y];
    y = [self addToggle:@"Bật slot 1" value:c.slotCrystal setter:^(BOOL on) { c.slotCrystal = on; } y:y];
    y = [self addSlider:@"Số crystal mỗi trận" min:0 max:500 value:(double)c.dropAmount1 step:1 setter:^(double v) { c.dropAmount1 = (NSInteger)v; } y:y];

    y = [self addSection:@"SLOT 0 — GOLD BOX (×100)" y:y];
    y = [self addToggle:@"Bật slot 0" value:c.slotGoldBox setter:^(BOOL on) { c.slotGoldBox = on; } y:y];
    y = [self addSlider:@"Số gold box" min:0 max:500 value:(double)c.dropAmount0 step:1 setter:^(double v) { c.dropAmount0 = (NSInteger)v; } y:y];

    y = [self addSection:@"SLOT 4 — MẢNH GUNNER (Mode 33)" y:y];
    y = [self addToggle:@"Bật slot 4" value:c.slotGunnerPiece setter:^(BOOL on) { c.slotGunnerPiece = on; } y:y];
    y = [self addSlider:@"Số mảnh" min:0 max:500 value:(double)c.dropAmount4 step:1 setter:^(double v) { c.dropAmount4 = (NSInteger)v; } y:y];

    y = [self addButton:@"Bơm loot ngay (trận này)" color:[UIColor colorWithRed:0.30 green:0.20 blue:0.55 alpha:1.0]
                 action:^{ [[DS3Exploits shared] injectDropsNow]; } y:y];
    return y;
}

- (CGFloat)buildBypassTab:(CGFloat)y {
    DS3Config *c = [DS3Config shared];
    DS3Exploits *ex = [DS3Exploits shared];
    __weak typeof(self) weakSelf = self;
    UIColor *violet = [UIColor colorWithRed:0.40 green:0.22 blue:0.70 alpha:1.0];
    UIColor *grey = [UIColor colorWithWhite:0.22 alpha:1.0];
    UIColor *green = [UIColor colorWithRed:0.20 green:0.45 blue:0.32 alpha:1.0];
    UIColor *amber = [UIColor colorWithRed:0.45 green:0.32 blue:0.12 alpha:1.0];

    y = [self addSection:@"BYPASS — ALL IN ONE" y:y];
    y = [self addButton:@"BẬT BYPASS: ví + daily + score" color:violet action:^{
        [[DS3Exploits shared] enableBypassPreset];
        [weakSelf rebuildTabContent];
    } y:y];
    y = [self addButton:@"TẮT BYPASS" color:grey action:^{
        [[DS3Exploits shared] disableBypass];
        [weakSelf rebuildTabContent];
    } y:y];
    y = [self addNote:@"Wallet/daily rewrite server replies in-client and pin GameState (client-visible only; remote balance is unchanged). Score/Raid edit the game's outgoing values; acceptance still depends on the server." y:y];

    y = [self addSection:@"WALLET — GOLD / GREEN / PURPLE" y:y];
    y = [self addToggle:@"Bật Wallet bypass" value:c.walletBypassOn setter:^(BOOL on) {
        DS3Config *cc = [DS3Config shared];
        cc.walletBypassOn = on;
        if (on) { cc.autoCalOn = NO; cc.dropAutoOn = NO; }
        [cc save];
    } y:y];
    y = [self addButtonRow:@[@"GOLD 99,999,999", @"GREEN 99,999", @"PURPLE 999,999"]
                     colors:@[amber, green, violet]
                    actions:@[^{
                                  DS3Config *cc = [DS3Config shared];
                                  cc.walletGoldTarget = 99999999LL;
                                  [cc save];
                                  [[DS3Exploits shared] applyWalletBypassNow];
                                  [weakSelf rebuildTabContent];
                              },
                              ^{
                                  DS3Config *cc = [DS3Config shared];
                                  cc.walletGreenTarget = 99999LL;
                                  [cc save];
                                  [[DS3Exploits shared] applyWalletBypassNow];
                                  [weakSelf rebuildTabContent];
                              },
                              ^{
                                  DS3Config *cc = [DS3Config shared];
                                  cc.walletPurpleTarget = 999999LL;
                                  [cc save];
                                  [[DS3Exploits shared] applyWalletBypassNow];
                                  [weakSelf rebuildTabContent];
                              }]
                          y:y];
    y = [self addNote:[NSString stringWithFormat:@"Targets: gold=%lld  green=%lld  purple=%lld. Rewrites money/crystal/crytal/redcry in server JSON replies and pins GS+0x150DA8/DB8/DC8.",
                       (long long)c.walletGoldTarget, (long long)c.walletGreenTarget, (long long)c.walletPurpleTarget] y:y];
    y = [self addTextBlock:[ex walletReport] height:34 y:y];

    y = [self addSection:@"DAILY CHALLENGE / DAILY QUEST POINTS" y:y];
    y = [self addToggle:@"Bật Daily/Quest point bypass" value:c.dailyBypassOn setter:^(BOOL on) {
        DS3Config *cc = [DS3Config shared];
        cc.dailyBypassOn = on;
        [cc save];
    } y:y];
    y = [self addButton:@"ĐẶT 999,999 POINTS + APPLY" color:violet action:^{
        DS3Config *cc = [DS3Config shared];
        cc.dailyBypassOn = YES;
        cc.dailyPointTarget = 999999LL;
        [cc save];
        [[DS3Exploits shared] applyDailyBypassNow];
        [weakSelf rebuildTabContent];
    } y:y];
    y = [self addNote:[NSString stringWithFormat:@"Target=%lld. Mode 106 cmd 236 sends difficulty/stage, not points; this rewrites epoint/npoint/hpoint/qstpoint/point replies and pins GS+0x246010/14/18, +0x20A748, +0x212AA8. Client-visible only.", (long long)c.dailyPointTarget] y:y];
    y = [self addTextBlock:[ex dailyReport] height:34 y:y];

    y = [self addSection:@"SCORE — SIEGE / RAID / BATTLE" y:y];
    y = [self addToggle:@"Bật Score boost (Modes 23/39/41...)" value:c.scoreOn setter:^(BOOL on) {
        DS3Config *cc = [DS3Config shared];
        cc.scoreOn = on;
        [cc save];
    } y:y];
    y = [self addButtonRow:@[@"100M", @"1B", @"2B", @"9.99B"]
                     colors:@[green, green, amber, violet]
                    actions:@[^{ [DS3Config shared].scoreOn = YES; [DS3Config shared].scoreTarget = 100000000LL; [[DS3Config shared] save]; [weakSelf rebuildTabContent]; },
                              ^{ [DS3Config shared].scoreOn = YES; [DS3Config shared].scoreTarget = 1000000000LL; [[DS3Config shared] save]; [weakSelf rebuildTabContent]; },
                              ^{ [DS3Config shared].scoreOn = YES; [DS3Config shared].scoreTarget = 2000000000LL; [[DS3Config shared] save]; [weakSelf rebuildTabContent]; },
                              ^{ [DS3Config shared].scoreOn = YES; [DS3Config shared].scoreTarget = 9990000000LL; [[DS3Config shared] save]; [weakSelf rebuildTabContent]; }]
                          y:y];
    y = [self addNote:[NSString stringWithFormat:@"Current target=%lld (minimum final score; a higher existing score is kept). Modes 23/39/41: pinned through the result screen and both win/lose submissions; modes 39/41 clamp to 2B.", (long long)c.scoreTarget] y:y];
    y = [self addToggle:@"Bật Raid curstep boost (Mode 104)" value:c.raidStepOn setter:^(BOOL on) { c.raidStepOn = on; } y:y];
    y = [self addSlider:@"Raid curstep target (cmd 222 p2)" min:1 max:200000 value:(double)c.raidStepTarget step:1
                 setter:^(double v) { c.raidStepTarget = (int64_t)v; } y:y];
    y = [self addNote:@"Mode 104 cmd 222 p2 = GS+0x245498 curstep. Server may cap/reject large values; use a throwaway account and check the reward log." y:y];
    return y;
}

- (CGFloat)buildDeepTab:(CGFloat)y {
    DS3Config *c = [DS3Config shared];

    y = [self addSection:@"ADVENTURE — STAGE SPOOF (cmd 108 p3)" y:y];
    y = [self addToggle:@"Bật stage spoof" value:c.stageSpoofOn setter:^(BOOL on) { c.stageSpoofOn = on; } y:y];
    y = [self addSlider:@"Stage gửi lên server" min:1 max:300 value:(double)c.stageSpoofValue step:1
                 setter:^(double v) { c.stageSpoofValue = (NSInteger)v; } y:y];
    y = [self addNote:@"Đánh màn thật nhưng packet win gửi stage = số này. Thử 200 khi đang ở màn thấp → xem server có tính cap/mở màn theo stage ảo." y:y];

    y = [self addSection:@"CMD 108 — SLOT 4 / 5 / 7 / 8" y:y];
    y = [self addToggle:@"Bật slot 4 (byte ^ 1)" value:c.slot4On setter:^(BOOL on) { c.slot4On = on; } y:y];
    y = [self addSlider:@"slot4" min:0 max:1 value:(double)c.slot4Value step:1 setter:^(double v) { c.slot4Value = (NSInteger)v; } y:y];
    y = [self addToggle:@"Bật slot 5 (byte)" value:c.slot5On setter:^(BOOL on) { c.slot5On = on; } y:y];
    y = [self addSlider:@"slot5" min:0 max:1 value:(double)c.slot5Value step:1 setter:^(double v) { c.slot5Value = (NSInteger)v; } y:y];
    y = [self addToggle:@"Bật slot 7 (int != 0)" value:c.slot7On setter:^(BOOL on) { c.slot7On = on; } y:y];
    y = [self addSlider:@"slot7" min:0 max:1 value:(double)c.slot7Value step:1 setter:^(double v) { c.slot7Value = (NSInteger)v; } y:y];
    y = [self addToggle:@"Bật slot 8 (int + 1)" value:c.slot8On setter:^(BOOL on) { c.slot8On = on; } y:y];
    y = [self addSlider:@"slot8" min:0 max:100 value:(double)c.slot8Value step:1 setter:^(double v) { c.slot8Value = (NSInteger)v; } y:y];

    y = [self addSection:@"RAID (104) RECORD" y:y];
    y = [self addToggle:@"Raid 104 — sửa record" value:c.raidTamperOn setter:^(BOOL on) { c.raidTamperOn = on; } y:y];
    y = [self addSlider:@"raid stage" min:0 max:300 value:(double)c.raidStage step:1 setter:^(double v) { c.raidStage = (NSInteger)v; } y:y];
    y = [self addSlider:@"raid level" min:0 max:30 value:(double)c.raidLevel step:1 setter:^(double v) { c.raidLevel = (NSInteger)v; } y:y];
    y = [self addSlider:@"raid limit" min:0 max:3600 value:(double)c.raidLimit step:10 setter:^(double v) { c.raidLimit = (NSInteger)v; } y:y];
    y = [self addNote:@"Raid: ghi record + tính lại chksum sub_100036B14(stage+level+limit) trước khi gửi cmd 222." y:y];
    y = [self addNote:@"Mode 106 là Daily Challenge: 0x246024 = độ khó, 0x2460DC = stage (không phải score). Dùng tab BYPASS cho daily points." y:y];

    y = [self addSection:@"SHOP QTY — cmd 130 p1" y:y];
    y = [self addToggle:@"Bật shop quantity" value:c.shopQtyOn setter:^(BOOL on) { c.shopQtyOn = on; } y:y];
    y = [self addSlider:@"Số lượng mua (p1)" min:2 max:99 value:(double)c.shopQty step:1 setter:^(double v) { c.shopQty = (NSInteger)v; } y:y];
    y = [self addNote:@"Mua 1 món trong shop → hook bắt cmd 130 → tự gửi lại packet với p1 = số này, seq mới." y:y];

    y = [self addSection:@"MAIL SPAM — cmd 86 p0" y:y];
    y = [self addButtonRow:@[@"MAIL x3", @"MAIL x5", @"MAIL x10"]
                     colors:@[[UIColor colorWithRed:0.30 green:0.22 blue:0.10 alpha:1.0],
                              [UIColor colorWithRed:0.36 green:0.24 blue:0.10 alpha:1.0],
                              [UIColor colorWithRed:0.42 green:0.26 blue:0.10 alpha:1.0]]
                    actions:@[^{ [[DS3Exploits shared] mailSpam:3]; },
                              ^{ [[DS3Exploits shared] mailSpam:5]; },
                              ^{ [[DS3Exploits shared] mailSpam:10]; }]
                        y:y];
    y = [self addNote:@"Bấm claim 1 mail trước (để hook bắt cmd 86), xong bấm MAIL xN để gửi lại cùng số mail với seq mới." y:y];

    y = [self addSection:@"UNLOCK STARS — local" y:y];
    y = [self addButton:@"MAX STAR (3 × mọi màn)" color:[UIColor colorWithRed:0.25 green:0.42 blue:0.30 alpha:1.0]
                 action:^{ [[DS3Exploits shared] unlockAllStars]; } y:y];
    y = [self addNote:@"Ghi star grid client (20 chương × 10 màn × 3 loại) = 3. Chỉ local, không lên server." y:y];
    return y;
}

- (CGFloat)buildNetTab:(CGFloat)y {
    DS3Config *c = [DS3Config shared];
    __weak typeof(self) weakSelf = self;

    y = [self addSection:@"LOG SERVER (live)" y:y];
    y = [self addToggle:@"Bắt log" value:c.netRingOn setter:^(BOOL on) { c.netRingOn = on; } y:y];
    y = [self addToggle:@"Log money Δ" value:c.logMoneyDelta setter:^(BOOL on) { c.logMoneyDelta = on; } y:y];
    y = [self addToggle:@"Auto-copy sau trận" value:c.autoCopySvr setter:^(BOOL on) { c.autoCopySvr = on; } y:y];

    _netView = [[UITextView alloc] initWithFrame:CGRectMake(2, y, _content.bounds.size.width - 4, 260)];
    _netView.editable = NO;
    _netView.backgroundColor = [UIColor colorWithWhite:0.0 alpha:0.45];
    _netView.textColor = [UIColor colorWithRed:0.65 green:0.90 blue:0.70 alpha:1.0];
    UIFont *mono = [UIFont fontWithName:@"Menlo" size:9.0];
    _netView.font = mono ?: [UIFont systemFontOfSize:9.0];
    _netView.layer.cornerRadius = 8;
    _netView.text = [[[DS3Exploits shared] netLines] componentsJoinedByString:@"\n"];
    [_content addSubview:_netView];
    y += 268;

    y = [self addButtonRow:@[@"Refresh", @"Clear", @"Copy log"]
                     colors:@[[UIColor darkGrayColor], [UIColor darkGrayColor], [UIColor colorWithRed:0.24 green:0.30 blue:0.62 alpha:1.0]]
                    actions:@[^{ [weakSelf refreshIfVisible]; },
                              ^{ [[DS3Exploits shared] clearNetLines]; },
                              ^{ [UIPasteboard generalPasteboard].string = [[[DS3Exploits shared] netLines] componentsJoinedByString:@"\n"]; }]
                          y:y];

    y = [self addSection:@"PACKET" y:y];
    y = [self addTextBlock:[[DS3Exploits shared] capturedPacketHex] height:44 y:y];
    y = [self addButtonRow:@[@"Copy pkt", @"Export cfg", @"Import cfg"]
                     colors:@[[UIColor colorWithRed:0.24 green:0.30 blue:0.62 alpha:1.0],
                              [UIColor colorWithRed:0.24 green:0.30 blue:0.62 alpha:1.0],
                              [UIColor colorWithRed:0.24 green:0.30 blue:0.62 alpha:1.0]]
                    actions:@[^{ [UIPasteboard generalPasteboard].string = [[DS3Exploits shared] capturedPacketHex]; },
                              ^{ [UIPasteboard generalPasteboard].string = [[DS3Config shared] exportJSON]; },
                              ^{
                                  NSString *clip = [UIPasteboard generalPasteboard].string;
                                  [[DS3Config shared] importJSON:clip ?: @""];
                                  [weakSelf rebuildTabContent];
                              }]
                          y:y];
    return y;
}

@end
