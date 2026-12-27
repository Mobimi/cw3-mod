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

static CGRect DS3SafeBounds(UIWindow *window) {
    if (!window) return CGRectZero;
    UIEdgeInsets insets = window.safeAreaInsets;
    CGRect b = window.bounds;
    return CGRectMake(CGRectGetMinX(b) + insets.left,
                      CGRectGetMinY(b) + insets.top,
                      MAX(0.0, CGRectGetWidth(b) - insets.left - insets.right),
                      MAX(0.0, CGRectGetHeight(b) - insets.top - insets.bottom));
}

static CGPoint DS3ClampCenter(CGPoint center, CGSize size, CGRect bounds) {
    CGFloat hw = size.width * 0.5, hh = size.height * 0.5;
    CGFloat minX = CGRectGetMinX(bounds) + hw, maxX = CGRectGetMaxX(bounds) - hw;
    if (minX > maxX) center.x = CGRectGetMidX(bounds);
    else center.x = MIN(MAX(center.x, minX), maxX);
    CGFloat minY = CGRectGetMinY(bounds) + hh, maxY = CGRectGetMaxY(bounds) - hh;
    if (minY > maxY) center.y = CGRectGetMidY(bounds);
    else center.y = MIN(MAX(center.y, minY), maxY);
    return center;
}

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
- (void)buildPanelWithWindow:(UIWindow *)window;
- (void)buildTabBar;
- (void)highlightTabs;
- (void)scrollSelectedTabIntoView;
- (void)refreshIfVisible;
- (void)rebuildTabContent;
- (void)updateLogViews;
- (void)clearLogView;
- (void)syncControlsFromConfig;
- (void)clampFabIntoBounds;
- (void)showFeedback:(NSString *)text error:(BOOL)isError;
- (NSString *)formatValue:(double)v step:(double)step;
- (CGFloat)addSection:(NSString *)text y:(CGFloat)y;
- (CGFloat)addNote:(NSString *)text y:(CGFloat)y;
- (CGFloat)addTextBlock:(NSString *)text height:(CGFloat)h y:(CGFloat)y;
- (CGFloat)addToggle:(NSString *)title key:(NSString *)key setter:(void (^)(BOOL))setter y:(CGFloat)y;
- (CGFloat)addSlider:(NSString *)title key:(NSString *)key min:(double)mn max:(double)mx
                step:(double)step setter:(void (^)(double))setter y:(CGFloat)y;
- (CGFloat)addButton:(NSString *)title color:(UIColor *)color action:(void (^)(void))action y:(CGFloat)y;
- (CGFloat)addButtonRow:(NSArray<NSString *> *)titles colors:(NSArray<UIColor *> *)colors
                actions:(NSArray *)actions y:(CGFloat)y;
- (void)onTabTapped:(UIButton *)sender;
- (void)onToggle:(UISwitch *)sw;
- (void)onToggleRowTapped:(UIButton *)b;
- (void)onSlider:(UISlider *)slider;
- (void)onSliderTouchDown:(UISlider *)slider;
- (void)onSliderTouchEnd:(UISlider *)slider;
- (void)onButtonTapped:(UIButton *)b;
- (CGFloat)buildAutoTab:(CGFloat)y;
- (CGFloat)buildGoldTab:(CGFloat)y;
- (CGFloat)buildCrystalTab:(CGFloat)y;
- (CGFloat)buildBypassTab:(CGFloat)y;
- (CGFloat)buildDeepTab:(CGFloat)y;
- (CGFloat)buildNetTab:(CGFloat)y;
@end

@implementation DS3PanelUI {
    UIWindow *_hostWindow;
    UIButton *_fab;
    UIView *_panel;
    UIScrollView *_tabBar;
    UIScrollView *_content;
    UILabel *_statusLabel;
    UILabel *_feedbackLabel;
    UILabel *_liveLabel;
    UILabel *_hud;
    UILabel *_macroLabel;
    UITextView *_netView;
    UITextView *_packetView;
    UILabel *_cmd122Label;
    NSString *_netText;
    NSString *_packetText;
    NSString *_cmd122Text;
    NSTimer *_uiTimer;
    NSInteger _tab;
    BOOL _isOpen;
    BOOL _isAnimating;
    NSMutableArray *_toggleSetters;
    NSMutableArray *_sliderSetters;
    NSMutableArray *_toggleSwitches;
    NSMutableArray *_toggleKeys;
    NSMutableArray *_sliderViews;
    NSMutableArray *_sliderKeys;
    BOOL _sliderDragging;
    NSTimer *_saveTimer;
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
    [window layoutIfNeeded];
    CGRect safe = DS3SafeBounds(window);

    UIButton *fab = [UIButton buttonWithType:UIButtonTypeSystem];
    CGFloat fw = 56.0, fh = 44.0;
    fab.frame = CGRectMake(CGRectGetMaxX(safe) - fw - 8.0,
                           CGRectGetMinY(safe) + CGRectGetHeight(safe) * 0.30 - fh * 0.5,
                           fw, fh);
    fab.backgroundColor = [UIColor colorWithRed:0.32 green:0.16 blue:0.62 alpha:0.95];
    [fab setTitle:@"DS3" forState:UIControlStateNormal];
    [fab setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    fab.titleLabel.font = [UIFont boldSystemFontOfSize:14];
    fab.titleLabel.adjustsFontSizeToFitWidth = YES;
    fab.titleLabel.minimumScaleFactor = 0.8;
    fab.layer.cornerRadius = 10;
    fab.layer.borderWidth = 1.0;
    fab.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.35].CGColor;
    fab.accessibilityLabel = @"Mở bảng CW3 DS3";
    fab.accessibilityHint = @"Chạm để mở hoặc đóng; kéo để di chuyển";
    [fab addTarget:self action:@selector(togglePanelFromFab) forControlEvents:UIControlEventTouchUpInside];
    [fab addGestureRecognizer:[[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(handleFabPan:)]];
    [window addSubview:fab];
    _fab = fab;

    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    if ([ud objectForKey:kDS3FabX]) {
        fab.center = CGPointMake([ud doubleForKey:kDS3FabX], [ud doubleForKey:kDS3FabY]);
    }
    [self clampFabIntoBounds];

    CGFloat hudY = CGRectGetMaxY(window.bounds) - window.safeAreaInsets.bottom - 26.0;
    UILabel *hud = [[UILabel alloc] initWithFrame:CGRectMake(CGRectGetMinX(safe) + 8.0, hudY,
                                                             MAX(0.0, CGRectGetWidth(safe) - 80.0), 18.0)];
    hud.font = [UIFont boldSystemFontOfSize:10.5];
    hud.textColor = [UIColor colorWithRed:0.75 green:0.70 blue:1.0 alpha:0.95];
    hud.backgroundColor = [UIColor colorWithWhite:0 alpha:0.35];
    hud.hidden = YES;
    [window addSubview:hud];
    _hud = hud;

    [self buildPanelWithWindow:window];
    [[DS3Exploits shared] start];
    CW3LogInfo(@"DS3", @"CW3/DS3 panel attached");
}

- (void)clampFabIntoBounds {
    if (!_fab || !_fab.superview) return;
    UIWindow *win = _fab.window ?: _hostWindow;
    CGRect safe = win ? DS3SafeBounds(win) : _fab.superview.bounds;
    _fab.center = DS3ClampCenter(_fab.center, _fab.bounds.size, safe);
}

- (void)handleFabPan:(UIPanGestureRecognizer *)gr {
    UIView *v = gr.view;
    UIView *bounds = v.superview;
    CGPoint t = [gr translationInView:bounds];
    CGPoint c = CGPointMake(v.center.x + t.x, v.center.y + t.y);
    UIWindow *win = v.window ?: _hostWindow;
    CGRect safe = win ? DS3SafeBounds(win) : bounds.bounds;
    c = DS3ClampCenter(c, v.bounds.size, safe);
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
    CGRect safe = DS3SafeBounds(window);
    CGFloat w = MIN(340.0, MAX(0.0, CGRectGetWidth(safe) - 16.0));
    CGFloat h = MAX(0.0, CGRectGetHeight(safe) - 16.0);
    CGFloat top = CGRectGetMinY(safe) + 8.0;

    UIView *panel = [[UIView alloc] initWithFrame:CGRectMake(CGRectGetMaxX(window.bounds), top, w, h)];
    panel.backgroundColor = [UIColor colorWithRed:0.045 green:0.055 blue:0.10 alpha:0.97];
    panel.layer.cornerRadius = 14;
    panel.layer.borderWidth = 1.0;
    panel.layer.borderColor = [UIColor colorWithRed:0.45 green:0.35 blue:0.95 alpha:0.55].CGColor;
    panel.hidden = YES;

    UILabel *title = [[UILabel alloc] initWithFrame:CGRectMake(14, 8, MAX(0.0, w - 66.0), 24)];
    title.text = @"CW3 · DS3 Control";
    title.textColor = [UIColor colorWithRed:0.62 green:0.55 blue:1.0 alpha:1.0];
    title.font = [UIFont boldSystemFontOfSize:15];
    title.adjustsFontSizeToFitWidth = YES;
    title.minimumScaleFactor = 0.85;
    [panel addSubview:title];

    UIButton *close = [UIButton buttonWithType:UIButtonTypeSystem];
    close.frame = CGRectMake(w - 48.0, 0.0, 44.0, 44.0);
    [close setTitle:@"✕" forState:UIControlStateNormal];
    [close setTitleColor:[UIColor colorWithWhite:0.78 alpha:1.0] forState:UIControlStateNormal];
    close.titleLabel.font = [UIFont boldSystemFontOfSize:17];
    close.accessibilityLabel = @"Đóng bảng CW3 DS3";
    [close addTarget:self action:@selector(closePanel) forControlEvents:UIControlEventTouchUpInside];
    [panel addSubview:close];

    _statusLabel = [[UILabel alloc] initWithFrame:CGRectMake(14, 31, MAX(0.0, w - 28), 14)];
    _statusLabel.textColor = [UIColor colorWithWhite:0.72 alpha:1.0];
    _statusLabel.font = [UIFont systemFontOfSize:10.0];
    _statusLabel.adjustsFontSizeToFitWidth = YES;
    _statusLabel.minimumScaleFactor = 0.8;
    _statusLabel.text = @"Sẵn sàng";
    [panel addSubview:_statusLabel];

    _feedbackLabel = [[UILabel alloc] initWithFrame:CGRectMake(14, 46, MAX(0.0, w - 28), 16)];
    _feedbackLabel.textColor = [UIColor colorWithWhite:0.74 alpha:1.0];
    _feedbackLabel.font = [UIFont boldSystemFontOfSize:11.0];
    _feedbackLabel.adjustsFontSizeToFitWidth = YES;
    _feedbackLabel.minimumScaleFactor = 0.72;
    _feedbackLabel.text = @"";
    [panel addSubview:_feedbackLabel];

    _tabBar = [[UIScrollView alloc] initWithFrame:CGRectMake(8, 68, MAX(0.0, w - 16), 42)];
    _tabBar.showsHorizontalScrollIndicator = YES;
    _tabBar.indicatorStyle = UIScrollViewIndicatorStyleWhite;
    _tabBar.showsVerticalScrollIndicator = NO;
    _tabBar.alwaysBounceHorizontal = YES;
    _tabBar.directionalLockEnabled = YES;
    [panel addSubview:_tabBar];

    _content = [[UIScrollView alloc] initWithFrame:CGRectMake(10, 116, MAX(0.0, w - 20), MAX(0.0, h - 122))];
    _content.showsVerticalScrollIndicator = YES;
    _content.alwaysBounceVertical = YES;
    _content.directionalLockEnabled = YES;
    [panel addSubview:_content];

    [window addSubview:panel];
    _panel = panel;

    UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(handlePanelPan:)];
    pan.cancelsTouchesInView = NO;   // keep the buttons/scroll working
    [panel addGestureRecognizer:pan];

    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    if ([defaults objectForKey:@"ds3_panel_y"]) {
        CGPoint saved = CGPointMake([defaults doubleForKey:@"ds3_panel_x"], [defaults doubleForKey:@"ds3_panel_y"]);
        panel.center = DS3ClampCenter(saved, panel.bounds.size, safe);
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
    NSArray<NSNumber *> *order = @[@(DS3TabAuto), @(DS3TabGold), @(DS3TabDrops),
                                    @(DS3TabBypass), @(DS3TabDeep), @(DS3TabNet)];
    NSArray<NSString *> *names = @[@"AUTO", @"GOLD", @"LOOT", @"BYPASS", @"EXTRA", @"LOG"];
    UIFont *font = [UIFont boldSystemFontOfSize:10.5];
    CGFloat gap = 4.0, pad = 11.0, minW = 46.0;
    NSMutableArray<NSNumber *> *prefs = [NSMutableArray arrayWithCapacity:names.count];
    CGFloat total = gap * (CGFloat)(names.count - 1);
    for (NSString *name in names) {
        CGSize size = [name sizeWithAttributes:@{NSFontAttributeName: font}];
        CGFloat pw = MAX(minW, size.width + pad * 2.0);
        [prefs addObject:@(pw)];
        total += pw;
    }
    CGFloat available = _tabBar.bounds.size.width;
    BOOL fits = total <= available;
    CGFloat equalW = MAX(1.0, (available - gap * (CGFloat)(names.count - 1)) / (CGFloat)names.count);
    CGFloat x = 0;
    for (NSInteger i = 0; i < (NSInteger)names.count; i++) {
        CGFloat bw = fits ? [(NSNumber *)prefs[i] doubleValue] : equalW;
        UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
        b.tag = [(NSNumber *)order[i] integerValue];
        [b setTitle:names[i] forState:UIControlStateNormal];
        b.titleLabel.font = font;
        b.titleLabel.adjustsFontSizeToFitWidth = YES;
        b.titleLabel.minimumScaleFactor = 0.72;
        b.titleLabel.numberOfLines = 1;
        b.frame = CGRectMake(x, 0, bw, 42.0);
        b.layer.cornerRadius = 8;
        b.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.06];
        [b setTitleColor:[UIColor colorWithWhite:0.85 alpha:1.0] forState:UIControlStateNormal];
        b.accessibilityLabel = names[i];
        [b addTarget:self action:@selector(onTabTapped:) forControlEvents:UIControlEventTouchUpInside];
        [_tabBar addSubview:b];
        x += bw + gap;
    }
    _tabBar.contentSize = CGSizeMake(MAX(available, x - gap), 42.0);
    [self highlightTabs];
}

- (void)onTabTapped:(UIButton *)sender {
    _tab = sender.tag;
    _content.contentOffset = CGPointZero;
    [self rebuildTabContent];
}

- (void)highlightTabs {
    UIButton *selected = nil;
    for (UIView *v in _tabBar.subviews) {
        if (![v isKindOfClass:[UIButton class]]) continue;
        UIButton *b = (UIButton *)v;
        BOOL on = (b.tag == _tab);
        b.backgroundColor = on ? [UIColor colorWithRed:0.42 green:0.30 blue:0.82 alpha:0.95]
                               : [UIColor colorWithWhite:1.0 alpha:0.06];
        [b setTitleColor:(on ? [UIColor whiteColor] : [UIColor colorWithWhite:0.85 alpha:1.0])
                forState:UIControlStateNormal];
        b.accessibilityTraits = on ? (UIAccessibilityTraitButton | UIAccessibilityTraitSelected)
                                   : UIAccessibilityTraitButton;
        if (on) selected = b;
    }
    if (selected) [self scrollSelectedTabIntoView];
}

- (void)scrollSelectedTabIntoView {
    for (UIView *v in _tabBar.subviews) {
        if (![v isKindOfClass:[UIButton class]] || v.tag != _tab) continue;
        CGRect r = CGRectInset(v.frame, -4.0, 0.0);
        [_tabBar scrollRectToVisible:r animated:NO];
        break;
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
    UIWindow *win = _panel.window ?: _hostWindow;
    CGRect safe = win ? DS3SafeBounds(win) : _panel.superview.bounds;
    CGPoint finalCenter = DS3ClampCenter(CGPointMake(CGRectGetMidX(safe), _panel.center.y),
                                         _panel.bounds.size, safe);
    CGFloat w = _panel.bounds.size.width, h = _panel.bounds.size.height;
    [UIView animateWithDuration:0.28 animations:^{
        self->_panel.frame = CGRectMake(finalCenter.x - w * 0.5, finalCenter.y - h * 0.5, w, h);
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
    if (_isAnimating) return;
    if (gr.state == UIGestureRecognizerStateBegan) {
        CGPoint p = [gr locationInView:_panel];
        _panelDragging = (p.y <= 44.0);
    }
    if (!_panelDragging || !_panel.superview) return;

    UIView *sup = _panel.superview;
    CGPoint t = [gr translationInView:sup];
    CGPoint c = CGPointMake(_panel.center.x + t.x, _panel.center.y + t.y);
    UIWindow *win = _panel.window ?: _hostWindow;
    CGRect safe = win ? DS3SafeBounds(win) : sup.bounds;
    c = DS3ClampCenter(c, _panel.bounds.size, safe);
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

- (void)showFeedback:(NSString *)text error:(BOOL)isError {
    if (!_feedbackLabel) return;
    NSString *shown = text.length ? text : (isError ? @"Thao tác thất bại" : @"Đã thực hiện");
    _feedbackLabel.text = shown;
    _feedbackLabel.textColor = isError
        ? [UIColor colorWithRed:1.0 green:0.56 blue:0.56 alpha:1.0]
        : [UIColor colorWithRed:0.55 green:0.92 blue:0.70 alpha:1.0];
    if (UIAccessibilityIsVoiceOverRunning()) {
        UIAccessibilityPostNotification(UIAccessibilityAnnouncementNotification, shown);
    }
    CW3LogInfo(@"DS3", @"UI %@: %@", isError ? @"error" : @"ok", shown);
}

- (void)refreshIfVisible {
    DS3Exploits *ex = [DS3Exploits shared];
    CW3RuntimeSnapshot s = [[CW3Hooks shared] snapshot];

    _hud.hidden = !s.inBattle;
    if (s.inBattle) _hud.text = [ex hudLine];

    if (!_panel || _panel.hidden) return;
    DS3Link *link = [DS3Link shared];
    BOOL mcpOn = ![[link statusLine] isEqualToString:@"LINK off"];
    NSString *mcp = mcpOn ? [NSString stringWithFormat:@"MCP ON · %ld", (long)link.port] : @"MCP off";
    _statusLabel.text = [NSString stringWithFormat:@"%@ · %@", mcp, [ex statusLine]];
    if (_macroLabel && _macroLabel.superview) _macroLabel.text = [[DS3Macro shared] statusLine];

    [self syncControlsFromConfig];

    if (_tab == DS3TabNet) [self updateLogViews];

    if (_liveLabel) {
        long long delta = [ex lastMoneyDelta];
        NSString *deltaText = [self formatValue:(double)delta step:1];
        if (delta >= 0) deltaText = [@"+" stringByAppendingString:deltaText];
        _liveLabel.text = [NSString stringWithFormat:@"Mode %d · vàng %@ · Δ %@ · xanh %@ · tím %@",
                           s.battleMode,
                           [self formatValue:(double)s.battleGold step:1],
                           deltaText,
                           [self formatValue:(double)[ex lastGreen] step:1],
                           [self formatValue:(double)[ex lastPurple] step:1]];
    }
}

- (void)updateLogViews {
    DS3Exploits *ex = [DS3Exploits shared];
    if (_netView) {
        NSString *newText = [[ex netLines] componentsJoinedByString:@"\n"];
        if (!_netText || ![_netText isEqualToString:newText]) {
            BOOL atBottom = (_netView.contentSize.height <= _netView.bounds.size.height + 1.0) ||
                            (_netView.contentOffset.y + _netView.bounds.size.height >= _netView.contentSize.height - 24.0);
            CGPoint savedOffset = _netView.contentOffset;
            NSRange savedSelection = _netView.selectedRange;
            BOOL appended = (_netText.length > 0 && newText.length >= _netText.length &&
                             [newText hasPrefix:_netText]);
            _netText = [newText copy];
            _netView.text = newText;
            if (appended && savedSelection.location != NSNotFound &&
                savedSelection.location + savedSelection.length <= newText.length) {
                _netView.selectedRange = savedSelection;
            }
            if (atBottom) {
                if (newText.length > 0) {
                    [_netView scrollRangeToVisible:NSMakeRange(newText.length - 1, 1)];
                }
            } else {
                [_netView layoutIfNeeded];
                CGFloat maxY = MAX(0.0, _netView.contentSize.height - _netView.bounds.size.height);
                CGFloat maxX = MAX(0.0, _netView.contentSize.width - _netView.bounds.size.width);
                savedOffset.x = MIN(MAX(0.0, savedOffset.x), maxX);
                savedOffset.y = MIN(MAX(0.0, savedOffset.y), maxY);
                _netView.contentOffset = savedOffset;
            }
        }
    }
    if (_packetView) {
        NSString *newPacket = [ex capturedPacketHex] ?: @"";
        if (!_packetText || ![_packetText isEqualToString:newPacket]) {
            _packetText = [newPacket copy];
            _packetView.text = newPacket;
        }
    }
    if (_cmd122Label) {
        NSString *new122 = [ex cmd122Line] ?: @"";
        if (!_cmd122Text || ![_cmd122Text isEqualToString:new122]) {
            _cmd122Text = [new122 copy];
            _cmd122Label.text = new122;
        }
    }
}

- (void)clearLogView {
    [[DS3Exploits shared] clearNetLines];
    _netText = @"";
    if (_netView) {
        _netView.text = @"";
        _netView.contentOffset = CGPointZero;
    }
}

- (void)syncControlsFromConfig {
    DS3Config *cfg = [DS3Config shared];
    for (NSUInteger i = 0; i < _toggleSwitches.count && i < _toggleKeys.count; i++) {
        UISwitch *sw = _toggleSwitches[i];
        NSString *key = _toggleKeys[i];
        BOOL want = [[cfg valueForKey:key] boolValue];
        if (sw.on != want) sw.on = want;
    }
    if (_sliderDragging) return;
    for (NSUInteger i = 0; i < _sliderViews.count && i < _sliderKeys.count; i++) {
        UISlider *sl = _sliderViews[i];
        NSString *key = _sliderKeys[i];
        double want = [[cfg valueForKey:key] doubleValue];
        NSNumber *last = objc_getAssociatedObject(sl, "ds3.lastConfig");
        if (last && last.doubleValue == want) continue;
        double mn = sl.minimumValue, mx = sl.maximumValue;
        want = MIN(MAX(want, mn), mx);
        double step = [objc_getAssociatedObject(sl, "ds3.step") doubleValue];
        UILabel *lbl = objc_getAssociatedObject(sl, "ds3.valueLabel");
        sl.value = (float)want;
        lbl.text = [self formatValue:want step:step];
        sl.accessibilityValue = lbl.text;
        objc_setAssociatedObject(sl, "ds3.lastConfig", @(want), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
}

#pragma mark - builders

- (CGFloat)addSection:(NSString *)text y:(CGFloat)y {
    UILabel *lbl = [[UILabel alloc] initWithFrame:CGRectMake(2, y + 4, MAX(0.0, _content.bounds.size.width - 4), 20)];
    lbl.text = text;
    lbl.textColor = [UIColor colorWithRed:0.98 green:0.80 blue:0.36 alpha:1.0];
    lbl.font = [UIFont boldSystemFontOfSize:12.5];
    lbl.adjustsFontSizeToFitWidth = YES;
    lbl.minimumScaleFactor = 0.8;
    [_content addSubview:lbl];
    return y + 28;
}

- (CGFloat)addNote:(NSString *)text y:(CGFloat)y {
    CGFloat w = _content.bounds.size.width - 4;
    NSDictionary *attrs = @{NSFontAttributeName: [UIFont systemFontOfSize:11.0]};
    CGRect r = [text boundingRectWithSize:CGSizeMake(w, CGFLOAT_MAX)
                                  options:NSStringDrawingUsesLineFragmentOrigin
                               attributes:attrs context:nil];
    UILabel *lbl = [[UILabel alloc] initWithFrame:CGRectMake(2, y, w, ceil(r.size.height) + 2.0)];
    lbl.numberOfLines = 0;
    lbl.text = text;
    lbl.font = attrs[NSFontAttributeName];
    lbl.textColor = [UIColor colorWithWhite:0.70 alpha:1.0];
    [_content addSubview:lbl];
    return y + ceil(r.size.height) + 8.0;
}

- (CGFloat)addTextBlock:(NSString *)text height:(CGFloat)h y:(CGFloat)y {
    UITextView *tv = [[UITextView alloc] initWithFrame:CGRectMake(2, y, _content.bounds.size.width - 4, h)];
    tv.editable = NO;
    tv.backgroundColor = [UIColor colorWithWhite:0.0 alpha:0.40];
    tv.textColor = [UIColor colorWithRed:0.70 green:0.88 blue:0.75 alpha:1.0];
    UIFont *mono = [UIFont fontWithName:@"Menlo" size:10.0];
    tv.font = mono ?: [UIFont systemFontOfSize:10.0];
    tv.layer.cornerRadius = 7;
    tv.text = text ?: @"";
    [_content addSubview:tv];
    return y + h + 6;
}

- (CGFloat)addToggle:(NSString *)title key:(NSString *)key setter:(void (^)(BOOL))setter y:(CGFloat)y {
    CGFloat w = _content.bounds.size.width;
    BOOL value = [[[DS3Config shared] valueForKey:key] boolValue];
    NSUInteger idx = _toggleSetters.count;

    UIButton *row = [UIButton buttonWithType:UIButtonTypeCustom];
    row.frame = CGRectMake(0, y, w, 44.0);
    row.backgroundColor = [UIColor clearColor];
    row.tag = (NSInteger)idx;
    row.isAccessibilityElement = NO;
    [row addTarget:self action:@selector(onToggleRowTapped:) forControlEvents:UIControlEventTouchUpInside];
    [_content addSubview:row];

    UILabel *lbl = [[UILabel alloc] initWithFrame:CGRectMake(2, y + 2, MAX(0.0, w - 64.0), 40.0)];
    lbl.text = title;
    lbl.numberOfLines = 2;
    lbl.font = [UIFont systemFontOfSize:13.0];
    lbl.textColor = [UIColor colorWithWhite:0.93 alpha:1.0];
    lbl.isAccessibilityElement = NO;
    [_content addSubview:lbl];

    UISwitch *sw = [[UISwitch alloc] initWithFrame:CGRectMake(w - 53.0, y + 6.5, 51.0, 31.0)];
    sw.on = value;
    sw.tag = (NSInteger)idx;
    sw.accessibilityLabel = title;
    sw.accessibilityHint = @"Chạm để bật hoặc tắt";
    [sw addTarget:self action:@selector(onToggle:) forControlEvents:UIControlEventValueChanged];
    [_content addSubview:sw];

    [_toggleSetters addObject:[setter copy]];
    [_toggleSwitches addObject:sw];
    [_toggleKeys addObject:key];
    return y + 46.0;
}

- (CGFloat)addSlider:(NSString *)title key:(NSString *)key min:(double)mn max:(double)mx
                step:(double)step setter:(void (^)(double))setter y:(CGFloat)y {
    CGFloat w = _content.bounds.size.width;
    double val = [[[DS3Config shared] valueForKey:key] doubleValue];
    val = MIN(MAX(val, mn), mx);

    UILabel *lbl = [[UILabel alloc] initWithFrame:CGRectMake(2, y, MAX(0.0, w - 116.0), 20.0)];
    lbl.text = title;
    lbl.textColor = [UIColor colorWithWhite:0.93 alpha:1.0];
    lbl.font = [UIFont systemFontOfSize:12.5];
    lbl.adjustsFontSizeToFitWidth = YES;
    lbl.minimumScaleFactor = 0.8;
    lbl.isAccessibilityElement = NO;
    [_content addSubview:lbl];

    UILabel *valueLbl = [[UILabel alloc] initWithFrame:CGRectMake(w - 114.0, y, 112.0, 20.0)];
    valueLbl.textAlignment = NSTextAlignmentRight;
    valueLbl.textColor = [UIColor colorWithRed:0.55 green:0.85 blue:1.0 alpha:1.0];
    valueLbl.font = [UIFont boldSystemFontOfSize:11.5];
    valueLbl.text = [self formatValue:val step:step];
    valueLbl.adjustsFontSizeToFitWidth = YES;
    valueLbl.minimumScaleFactor = 0.8;
    valueLbl.isAccessibilityElement = NO;
    [_content addSubview:valueLbl];

    UISlider *slider = [[UISlider alloc] initWithFrame:CGRectMake(0, y + 18.0, w, 44.0)];
    slider.minimumValue = (float)mn;
    slider.maximumValue = (float)mx;
    slider.value = (float)val;
    slider.tag = _sliderSetters.count;
    slider.accessibilityLabel = title;
    slider.accessibilityValue = valueLbl.text;
    [_content addSubview:slider];

    void (^setBlock)(double) = [setter copy];
    [_sliderSetters addObject:setBlock];
    [_sliderViews addObject:slider];
    [_sliderKeys addObject:key];
    objc_setAssociatedObject(slider, "ds3.valueLabel", valueLbl, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(slider, "ds3.step", @(step), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(slider, "ds3.lastConfig", @(val), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [slider addTarget:self action:@selector(onSlider:) forControlEvents:UIControlEventValueChanged];
    [slider addTarget:self action:@selector(onSliderTouchDown:) forControlEvents:UIControlEventTouchDown];
    [slider addTarget:self action:@selector(onSliderTouchEnd:)
     forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside | UIControlEventTouchCancel];
    return y + 66.0;
}

- (NSString *)formatValue:(double)v step:(double)step {
    if (step < 1.0) return [NSString stringWithFormat:@"%.1f", v];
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
    NSString *s = [fmt stringFromNumber:@((long long)llround(v))];
    return s ?: [NSString stringWithFormat:@"%lld", (long long)llround(v)];
}

- (CGFloat)addButton:(NSString *)title color:(UIColor *)color action:(void (^)(void))action y:(CGFloat)y {
    CGFloat w = _content.bounds.size.width;
    UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
    b.frame = CGRectMake(2, y, MAX(0.0, w - 4), 44.0);
    [b setTitle:title forState:UIControlStateNormal];
    [b setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    b.titleLabel.font = [UIFont boldSystemFontOfSize:12.5];
    b.titleLabel.adjustsFontSizeToFitWidth = YES;
    b.titleLabel.minimumScaleFactor = 0.78;
    b.titleLabel.numberOfLines = 1;
    b.backgroundColor = color;
    b.layer.cornerRadius = 9;
    b.accessibilityLabel = title;
    [b addTarget:self action:@selector(onButtonTapped:) forControlEvents:UIControlEventTouchUpInside];
    objc_setAssociatedObject(b, "ds3.action", [action copy], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [_content addSubview:b];
    return y + 48.0;
}

- (CGFloat)addButtonRow:(NSArray<NSString *> *)titles
                 colors:(NSArray<UIColor *> *)colors
                actions:(NSArray *)actions
                      y:(CGFloat)y {
    CGFloat w = _content.bounds.size.width;
    CGFloat gap = 8.0;
    CGFloat bw = MAX(1.0, (w - 4.0 - gap * (CGFloat)(titles.count - 1)) / (CGFloat)titles.count);
    for (NSInteger i = 0; i < (NSInteger)titles.count; i++) {
        UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
        b.frame = CGRectMake(2 + i * (bw + gap), y, bw, 44.0);
        [b setTitle:titles[i] forState:UIControlStateNormal];
        [b setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
        b.titleLabel.font = [UIFont boldSystemFontOfSize:11.5];
        b.titleLabel.adjustsFontSizeToFitWidth = YES;
        b.titleLabel.minimumScaleFactor = 0.72;
        b.titleLabel.numberOfLines = 1;
        b.backgroundColor = (i < (NSInteger)colors.count) ? colors[i] : [UIColor darkGrayColor];
        b.layer.cornerRadius = 8;
        b.accessibilityLabel = titles[i];
        if (i < (NSInteger)actions.count) {
            objc_setAssociatedObject(b, "ds3.action", [actions[i] copy], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        [b addTarget:self action:@selector(onButtonTapped:) forControlEvents:UIControlEventTouchUpInside];
        [_content addSubview:b];
    }
    return y + 48.0;
}

- (void)onToggle:(UISwitch *)sw {
    if (sw.tag < 0 || sw.tag >= (NSInteger)_toggleSetters.count) return;
    void (^setter)(BOOL) = _toggleSetters[sw.tag];
    if (setter) setter(sw.on);
    [self syncControlsFromConfig];
    [self scheduleSave];
}

- (void)onToggleRowTapped:(UIButton *)b {
    if (b.tag < 0 || b.tag >= (NSInteger)_toggleSwitches.count) return;
    UISwitch *sw = _toggleSwitches[b.tag];
    sw.on = !sw.on;
    [self onToggle:sw];
}

- (void)onSlider:(UISlider *)slider {
    double step = [objc_getAssociatedObject(slider, "ds3.step") doubleValue];
    double v = slider.value;
    if (step >= 1.0) v = round(v / step) * step;
    v = MIN(MAX(v, (double)slider.minimumValue), (double)slider.maximumValue);
    slider.value = (float)v;
    UILabel *lbl = objc_getAssociatedObject(slider, "ds3.valueLabel");
    lbl.text = [self formatValue:v step:step];
    slider.accessibilityValue = lbl.text;
    objc_setAssociatedObject(slider, "ds3.lastConfig", @(v), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (slider.tag >= 0 && slider.tag < (NSInteger)_sliderSetters.count) {
        void (^setter)(double) = _sliderSetters[slider.tag];
        if (setter) setter(v);
    }
    [self scheduleSave];
}

- (void)onSliderTouchDown:(UISlider *)slider {
    (void)slider;
    _sliderDragging = YES;
}

- (void)onSliderTouchEnd:(UISlider *)slider {
    (void)slider;
    _sliderDragging = NO;
    [self syncControlsFromConfig];
}

- (void)onButtonTapped:(UIButton *)b {
    void (^action)(void) = objc_getAssociatedObject(b, "ds3.action");
    if (action) action();
    [self syncControlsFromConfig];
    [self scheduleSave];
}

#pragma mark - tabs

- (void)rebuildTabContent {
    CGPoint savedOffset = _content.contentOffset;
    for (UIView *v in _content.subviews) [v removeFromSuperview];
    _toggleSetters = [NSMutableArray array];
    _sliderSetters = [NSMutableArray array];
    _toggleSwitches = [NSMutableArray array];
    _toggleKeys = [NSMutableArray array];
    _sliderViews = [NSMutableArray array];
    _sliderKeys = [NSMutableArray array];
    _sliderDragging = NO;
    _liveLabel = nil;
    _macroLabel = nil;
    _netView = nil;
    _packetView = nil;
    _cmd122Label = nil;
    _netText = nil;
    _packetText = nil;
    _cmd122Text = nil;
    [self highlightTabs];

    CGFloat y = 4;
    switch (_tab) {
        case DS3TabAuto:  y = [self buildAutoTab:y]; break;
        case DS3TabGold:  y = [self buildGoldTab:y]; break;
        case DS3TabDrops: y = [self buildCrystalTab:y]; break;
        case DS3TabBypass: y = [self buildBypassTab:y]; break;
        case DS3TabDeep:  y = [self buildDeepTab:y]; break;
        case DS3TabNet:   y = [self buildNetTab:y]; break;
        default: break;
    }
    _content.contentSize = CGSizeMake(_content.bounds.size.width, y + 20.0);
    CGFloat maxOffset = MAX(0.0, _content.contentSize.height - _content.bounds.size.height);
    [_content setContentOffset:CGPointMake(0, MIN(MAX(0.0, savedOffset.y), maxOffset)) animated:NO];
    [self refreshIfVisible];
}

#pragma mark - auto loop controls

- (CGFloat)buildAutoTab:(CGFloat)y {
    DS3Config *c = [DS3Config shared];
    DS3Exploits *ex = [DS3Exploits shared];
    __weak typeof(self) weakSelf = self;
    UIColor *teal = [UIColor colorWithRed:0.10 green:0.45 blue:0.55 alpha:1.0];
    UIColor *violet = [UIColor colorWithRed:0.40 green:0.22 blue:0.70 alpha:1.0];
    UIColor *grey = [UIColor colorWithWhite:0.20 alpha:1.0];
    UIColor *red = [UIColor colorWithRed:0.55 green:0.25 blue:0.20 alpha:1.0];

    y = [self addSection:@"AUTO LOOP — MACRO" y:y];
    y = [self addNote:@"HỌC ENTRY khi đi từ menu vào màn; HỌC NEXT ở bảng kết quả. Bản ghi chỉ nằm trong RAM — mất khi mở lại app, hãy HỌC lại sau khi relaunch. BẬT LOOP phát lại NEXT sau khi trận kết thúc." y:y];
    y = [self addButtonRow:@[@"HỌC ENTRY", @"HỌC NEXT", @"DỪNG HỌC"]
                     colors:@[teal, violet, red]
                    actions:@[^{
                                  DS3Macro *m = [DS3Macro shared];
                                  [m startLearning:0];
                                  [weakSelf rebuildTabContent];
                                  [weakSelf showFeedback:@"Đang HỌC ENTRY — thao tác trong game rồi bấm DỪNG HỌC" error:NO];
                              },
                              ^{
                                  DS3Macro *m = [DS3Macro shared];
                                  [m startLearning:1];
                                  [weakSelf rebuildTabContent];
                                  [weakSelf showFeedback:@"Đang HỌC NEXT — thao tác ở bảng kết quả rồi bấm DỪNG HỌC" error:NO];
                              },
                              ^{
                                  DS3Macro *m = [DS3Macro shared];
                                  BOOL wasLearning = [m isLearning];
                                  NSInteger slot = [m learningSlot];
                                  if (!wasLearning) {
                                      [weakSelf showFeedback:@"Chưa bật học slot nào" error:YES];
                                      return;
                                  }
                                  [m stopLearning];
                                  NSInteger frames = [m frameCountForSlot:slot];
                                  [weakSelf rebuildTabContent];
                                  NSString *msg = [NSString stringWithFormat:@"Đã dừng học slot %@: %ld frame",
                                                   slot == 0 ? @"ENTRY" : @"NEXT", (long)frames];
                                  [weakSelf showFeedback:msg error:(frames == 0)];
                              }]
                        y:y];
    y = [self addButtonRow:@[@"CHẠY ENTRY", @"CHẠY NEXT"]
                     colors:@[teal, violet]
                    actions:@[^{
                                  NSInteger n = [[DS3Macro shared] replaySlot:0];
                                  NSString *msg = n > 0 ? [NSString stringWithFormat:@"Đã xếp lịch phát lại ENTRY: %ld frame", (long)n]
                                                        : @"Slot ENTRY trống — hãy HỌC trước";
                                  [weakSelf showFeedback:msg error:(n <= 0)];
                              },
                              ^{
                                  NSInteger n = [[DS3Macro shared] replaySlot:1];
                                  NSString *msg = n > 0 ? [NSString stringWithFormat:@"Đã xếp lịch phát lại NEXT: %ld frame", (long)n]
                                                        : @"Slot NEXT trống — hãy HỌC trước";
                                  [weakSelf showFeedback:msg error:(n <= 0)];
                              }]
                        y:y];
    y = [self addButtonRow:@[@"BẬT LOOP", @"TẮT LOOP", @"XOÁ MACRO"]
                     colors:@[violet, [UIColor darkGrayColor], [UIColor darkGrayColor]]
                    actions:@[^{
                                  DS3Macro *m = [DS3Macro shared];
                                  [m setLoopOn:YES];
                                  BOOL nextEmpty = ([m frameCountForSlot:1] == 0);
                                  [weakSelf rebuildTabContent];
                                  NSString *msg = nextEmpty ? @"Đã bật loop nhưng NEXT trống — sẽ không phát lại"
                                                            : @"Đã bật loop NEXT";
                                  [weakSelf showFeedback:msg error:nextEmpty];
                              },
                              ^{
                                  [[DS3Macro shared] setLoopOn:NO];
                                  [weakSelf rebuildTabContent];
                                  [weakSelf showFeedback:@"Đã tắt loop" error:NO];
                              },
                              ^{
                                  DS3Macro *m = [DS3Macro shared];
                                  [m clearSlot:0];
                                  [m clearSlot:1];
                                  [weakSelf rebuildTabContent];
                                  [weakSelf showFeedback:@"Đã xoá cả 2 slot macro" error:NO];
                              }]
                        y:y];

    _macroLabel = [[UILabel alloc] initWithFrame:CGRectMake(2, y, _content.bounds.size.width - 4, 18)];
    _macroLabel.font = [UIFont systemFontOfSize:10.5];
    _macroLabel.textColor = [UIColor colorWithRed:0.55 green:0.90 blue:1.0 alpha:1.0];
    _macroLabel.adjustsFontSizeToFitWidth = YES;
    _macroLabel.minimumScaleFactor = 0.8;
    _macroLabel.text = [[DS3Macro shared] statusLine];
    [_content addSubview:_macroLabel];
    y += 24;

    y = [self addSection:@"ADVENTURE MAP — WIN NGAY" y:y];
    y = [self addToggle:@"Tự win mỗi trận (hạ thành địch còn 1 máu)" key:@"autoWinMap" setter:^(BOOL on) {
        DS3Config *cc = [DS3Config shared];
        cc.autoWinMap = on;
        [cc save];
    } y:y];
    y = [self addButtonRow:@[@"WIN NGAY", @"CHẬM HƠN", @"NHANH HƠN"]
                     colors:@[violet, grey, grey]
                    actions:@[^{
                                  int n = [[DS3Exploits shared] softenWinMap];
                                  NSString *msg = n > 0 ? [NSString stringWithFormat:@"Đã hạ thành địch: %d mục tiêu", n]
                                                        : @"Chưa vào trận hoặc không tìm thấy thành địch";
                                  [weakSelf showFeedback:msg error:(n <= 0)];
                              },
                              ^{
                                  DS3Config *cc = [DS3Config shared];
                                  cc.autoWinMapDelayTicks = MIN(150, cc.autoWinMapDelayTicks + 10);
                                  [cc save];
                                  [weakSelf rebuildTabContent];
                                  [weakSelf showFeedback:[NSString stringWithFormat:@"Đã đặt delay %.1f giây",
                                                          (double)cc.autoWinMapDelayTicks / 10.0] error:NO];
                              },
                              ^{
                                  DS3Config *cc = [DS3Config shared];
                                  cc.autoWinMapDelayTicks = MAX(5, cc.autoWinMapDelayTicks - 10);
                                  [cc save];
                                  [weakSelf rebuildTabContent];
                                  [weakSelf showFeedback:[NSString stringWithFormat:@"Đã đặt delay %.1f giây",
                                                          (double)cc.autoWinMapDelayTicks / 10.0] error:NO];
                              }]
                        y:y];
    y = [self addNote:[NSString stringWithFormat:@"Bật → sau %.1f giây thành địch còn 1 máu; lính bắn 1 phát là win + hiện bảng thưởng như thường. WIN NGAY hạ tay giữa trận.",
                       (double)c.autoWinMapDelayTicks / 10.0] y:y];

    y = [self addSection:@"PRESET THƯỞNG — VÀNG + CRYSTAL" y:y];
    y = [self addToggle:@"Bật preset thưởng (vàng + drop)" key:@"autoMode" setter:^(BOOL on) {
        DS3Config *cc = [DS3Config shared];
        cc.autoMode = on;
        cc.goldOverrideOn = on;
        cc.autoCalOn = on;
        cc.dropOverrideOn = on;
        cc.slotGoldBox = on;
        cc.slotCrystal = on;
        cc.slotDrop3 = on;
        cc.slotGunnerPiece = on;
        [cc save];
        [[DS3Exploits shared] applyOnce];
        [weakSelf rebuildTabContent];
        NSString *msg = on ? @"Đã bật preset thưởng (vàng + drop; auto-heal khi vào trận)"
                           : @"Đã tắt preset thưởng";
        [weakSelf showFeedback:msg error:NO];
    } y:y];
    y = [self addNote:@"Preset chỉ bật/tắt đúng 8 cờ: autoMode, ghi đè vàng, tự dò trần, ghi đè drop, gold box, crystal, slot 2 và mảnh Gunner. Không sửa log/net/burst/playtimeProbe hay slot 3. autoMode cũng tự hồi máu đồng minh khi vào trận." y:y];

    _liveLabel = [[UILabel alloc] initWithFrame:CGRectMake(2, y, _content.bounds.size.width - 4, 20)];
    _liveLabel.font = [UIFont systemFontOfSize:10.5];
    _liveLabel.textColor = [UIColor colorWithWhite:0.68 alpha:1.0];
    _liveLabel.adjustsFontSizeToFitWidth = YES;
    _liveLabel.minimumScaleFactor = 0.75;
    [_content addSubview:_liveLabel];
    y += 24;

    y = [self addButtonRow:@[@"COPY REPORT", @"LƯU FILE", @"XOÁ LOG"]
                     colors:@[[UIColor colorWithRed:0.24 green:0.30 blue:0.62 alpha:1.0],
                              [UIColor darkGrayColor], [UIColor darkGrayColor]]
                    actions:@[^{
                                  NSString *report = [[DS3Exploits shared] autoReport];
                                  [UIPasteboard generalPasteboard].string = report;
                                  CW3LogInfo(@"DS3", @"report copied (%lu chars)", (unsigned long)report.length);
                                  NSString *msg = report.length > 0
                                      ? [NSString stringWithFormat:@"Đã sao chép báo cáo (%lu ký tự)", (unsigned long)report.length]
                                      : @"Báo cáo trống";
                                  [weakSelf showFeedback:msg error:(report.length == 0)];
                              },
                              ^{
                                  NSString *report = [[DS3Exploits shared] autoReport];
                                  NSString *docs = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject;
                                  NSString *path = [docs stringByAppendingPathComponent:@"ds3_report.txt"];
                                  NSError *err = nil;
                                  BOOL ok = [report writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:&err];
                                  NSString *msg = ok ? [NSString stringWithFormat:@"Đã lưu báo cáo vào %@", path.lastPathComponent]
                                                     : [NSString stringWithFormat:@"Lưu báo cáo lỗi: %@", err.localizedDescription ?: @"không rõ"];
                                  [weakSelf showFeedback:msg error:!ok];
                              },
                              ^{
                                  [[DS3Exploits shared] clearHistory];
                                  [weakSelf clearLogView];
                                  [weakSelf rebuildTabContent];
                                  [weakSelf showFeedback:@"Đã xoá log & lịch sử" error:NO];
                              }]
                        y:y];

    y = [self addSection:@"REPORT" y:y];
    y = [self addTextBlock:[ex autoReport] height:260 y:y];
    return y;
}

#pragma mark - gold

- (CGFloat)buildGoldTab:(CGFloat)y {
    DS3Exploits *ex = [DS3Exploits shared];
    __weak typeof(self) weakSelf = self;

    y = [self addSection:@"VÀNG — ADVENTURE" y:y];
    y = [self addToggle:@"Bật ghi đè vàng" key:@"goldOverrideOn" setter:^(BOOL on) {
        [DS3Config shared].goldOverrideOn = on;
    } y:y];
    y = [self addSlider:@"Vàng mỗi trận" key:@"goldTarget" min:0 max:2000000 step:250
                 setter:^(double v) { [DS3Config shared].goldTarget = (int64_t)v; } y:y];
    y = [self addButtonRow:@[@"8,000", @"10,000", @"12,000", @"20,000"]
                     colors:@[[UIColor colorWithRed:0.16 green:0.45 blue:0.28 alpha:1.0],
                              [UIColor colorWithRed:0.42 green:0.34 blue:0.12 alpha:1.0],
                              [UIColor colorWithRed:0.48 green:0.22 blue:0.22 alpha:1.0],
                              [UIColor colorWithRed:0.48 green:0.22 blue:0.22 alpha:1.0]]
                    actions:@[^{ DS3Config *cc = [DS3Config shared]; cc.goldTarget = 8000; [cc save]; [weakSelf rebuildTabContent]; [weakSelf showFeedback:@"Đã đặt vàng mục tiêu 8,000" error:NO]; },
                              ^{ DS3Config *cc = [DS3Config shared]; cc.goldTarget = 10000; [cc save]; [weakSelf rebuildTabContent]; [weakSelf showFeedback:@"Đã đặt vàng mục tiêu 10,000" error:NO]; },
                              ^{ DS3Config *cc = [DS3Config shared]; cc.goldTarget = 12000; [cc save]; [weakSelf rebuildTabContent]; [weakSelf showFeedback:@"Đã đặt vàng mục tiêu 12,000" error:NO]; },
                              ^{ DS3Config *cc = [DS3Config shared]; cc.goldTarget = 20000; [cc save]; [weakSelf rebuildTabContent]; [weakSelf showFeedback:@"Đã đặt vàng mục tiêu 20,000" error:NO]; }]
                        y:y];

    y = [self addSection:@"TỰ DÒ TRẦN" y:y];
    y = [self addToggle:@"Tự dò (mỗi trận +bước)" key:@"autoCalOn" setter:^(BOOL on) {
        DS3Config *cc = [DS3Config shared];
        cc.autoCalOn = on;
        if (on) cc.goldOverrideOn = YES;
    } y:y];
    y = [self addSlider:@"Bước tăng" key:@"autoCalStep" min:50 max:5000 step:50 setter:^(double v) {
        DS3Config *cc = [DS3Config shared];
        cc.autoCalStep = (NSInteger)v;
        if (cc.autoCalMax < cc.autoCalStep) cc.autoCalMax = cc.autoCalStep;
    } y:y];
    y = [self addSlider:@"Trần tối đa" key:@"autoCalMax" min:50 max:2000000 step:500 setter:^(double v) {
        DS3Config *cc = [DS3Config shared];
        cc.autoCalMax = MAX((int64_t)v, (int64_t)cc.autoCalStep);
    } y:y];
    y = [self addNote:@"Thắng & Δ đạt target → +bước; bị từ chối → khoá trần học được và tự tắt. Trần lưu theo stage." y:y];

    y = [self addSection:@"TRẦN ĐÃ HỌC" y:y];
    y = [self addTextBlock:[ex stageCapsText] height:76 y:y];
    y = [self addButtonRow:@[@"Xoá trần", @"Copy lịch sử"]
                     colors:@[[UIColor darkGrayColor], [UIColor colorWithRed:0.24 green:0.30 blue:0.62 alpha:1.0]]
                    actions:@[^{
                                  [[DS3Config shared] clearCaps];
                                  [weakSelf rebuildTabContent];
                                  [weakSelf showFeedback:@"Đã xoá trần đã học" error:NO];
                              },
                              ^{
                                  NSString *joined = [[[DS3Exploits shared] history] componentsJoinedByString:@"\n"];
                                  [UIPasteboard generalPasteboard].string = joined;
                                  NSString *msg = joined.length > 0
                                      ? [NSString stringWithFormat:@"Đã sao chép lịch sử (%lu ký tự)", (unsigned long)joined.length]
                                      : @"Lịch sử trống";
                                  [weakSelf showFeedback:msg error:(joined.length == 0)];
                              }]
                        y:y];
    y = [self addTextBlock:[[ex history] componentsJoinedByString:@"\n"] height:96 y:y];

    y = [self addSection:@"PLAYTIME" y:y];
    y = [self addToggle:@"Bật playtime boost" key:@"playtimeBoostOn" setter:^(BOOL on) {
        [DS3Config shared].playtimeBoostOn = on;
    } y:y];
    y = [self addSlider:@"Playtime ×" key:@"playtimeMult" min:1 max:10 step:1
                 setter:^(double v) { [DS3Config shared].playtimeMult = v; } y:y];
    y = [self addButtonRow:@[@"Bơm vàng", @"Đọc bonus", @"Đọc earned"]
                     colors:@[[UIColor colorWithRed:0.24 green:0.30 blue:0.62 alpha:1.0],
                              [UIColor darkGrayColor], [UIColor darkGrayColor]]
                    actions:@[^{
                                  NSString *r = [[DS3Exploits shared] injectGoldNow:[DS3Config shared].goldTarget];
                                  BOOL failed = ![r hasPrefix:@"Đã bơm vàng"];
                                  [weakSelf showFeedback:(r.length ? r : @"Không có phản hồi") error:failed];
                              },
                              ^{
                                  long long v = (long long)[[CW3Hooks shared] ds3ReadAdventureBonus];
                                  CW3LogInfo(@"DS3", @"bonus=%lld", v);
                                  [weakSelf showFeedback:[NSString stringWithFormat:@"Adventure bonus: %@",
                                                          [weakSelf formatValue:(double)v step:1]] error:NO];
                              },
                              ^{
                                  long long v = (long long)[[CW3Hooks shared] ds3ReadAdventureEarned];
                                  CW3LogInfo(@"DS3", @"earned=%lld", v);
                                  [weakSelf showFeedback:[NSString stringWithFormat:@"Adventure earned: %@",
                                                          [weakSelf formatValue:(double)v step:1]] error:NO];
                              }]
                        y:y];

    y = [self addSection:@"SPAM WIN — GỬI LẠI THẮNG" y:y];
    y = [self addNote:@"Gửi lại frame thắng cmd 108 đã bắt, cách nhau 0,7 giây, seq mới + playtime lệch. Server có thể từ chối." y:y];
    y = [self addButtonRow:@[@"x3", @"x5", @"x10"]
                     colors:@[[UIColor colorWithRed:0.30 green:0.22 blue:0.10 alpha:1.0],
                              [UIColor colorWithRed:0.36 green:0.24 blue:0.10 alpha:1.0],
                              [UIColor colorWithRed:0.42 green:0.26 blue:0.10 alpha:1.0]]
                    actions:@[^{
                                  DS3Exploits *e = [DS3Exploits shared];
                                  if (![e hasWinPayload]) {
                                      [weakSelf showFeedback:@"Chưa bắt được frame thắng cmd 108 — đánh 1 trận Adventure trước" error:YES];
                                      return;
                                  }
                                  [e spamWin:3];
                                  [weakSelf showFeedback:@"Đã xếp hàng gửi lại thắng x3 (cách 0,7 giây)" error:NO];
                              },
                              ^{
                                  DS3Exploits *e = [DS3Exploits shared];
                                  if (![e hasWinPayload]) {
                                      [weakSelf showFeedback:@"Chưa bắt được frame thắng cmd 108 — đánh 1 trận Adventure trước" error:YES];
                                      return;
                                  }
                                  [e spamWin:5];
                                  [weakSelf showFeedback:@"Đã xếp hàng gửi lại thắng x5 (cách 0,7 giây)" error:NO];
                              },
                              ^{
                                  DS3Exploits *e = [DS3Exploits shared];
                                  if (![e hasWinPayload]) {
                                      [weakSelf showFeedback:@"Chưa bắt được frame thắng cmd 108 — đánh 1 trận Adventure trước" error:YES];
                                      return;
                                  }
                                  [e spamWin:10];
                                  [weakSelf showFeedback:@"Đã xếp hàng gửi lại thắng x10 (cách 0,7 giây)" error:NO];
                              }]
                        y:y];

    y = [self addSection:@"MODE KHÁC — GUNNER / TOWER" y:y];
    y = [self addToggle:@"Gunner kills (Mode 33)" key:@"gunnerKillsOn" setter:^(BOOL on) {
        [DS3Config shared].gunnerKillsOn = on;
    } y:y];
    y = [self addSlider:@"Số kill Gunner" key:@"gunnerKills" min:0 max:2000000000 step:1000
                 setter:^(double v) { [DS3Config shared].gunnerKills = (NSInteger)v; } y:y];
    y = [self addToggle:@"Gunner raw p0 (cmd278)" key:@"gunnerP0On" setter:^(BOOL on) {
        [DS3Config shared].gunnerP0On = on;
    } y:y];
    y = [self addSlider:@"Gunner p0 value" key:@"gunnerP0Value" min:0 max:2000000000 step:1000
                 setter:^(double v) { [DS3Config shared].gunnerP0Value = (NSInteger)v; } y:y];
    y = [self addToggle:@"Gunner raw p2 (cmd278)" key:@"gunnerP2On" setter:^(BOOL on) {
        [DS3Config shared].gunnerP2On = on;
    } y:y];
    y = [self addSlider:@"Gunner p2 value" key:@"gunnerP2Value" min:0 max:2000000000 step:1000
                 setter:^(double v) { [DS3Config shared].gunnerP2Value = (NSInteger)v; } y:y];
    y = [self addToggle:@"Tower floor (Mode 131/132)" key:@"towerFloorOn" setter:^(BOOL on) {
        [DS3Config shared].towerFloorOn = on;
    } y:y];
    y = [self addSlider:@"Tầng Tower" key:@"towerFloor" min:0 max:100000 step:10
                 setter:^(double v) { [DS3Config shared].towerFloor = (NSInteger)v; } y:y];
    y = [self addNote:@"Gunner kills ghi cmd278 p3; raw p0/p2 (GS+0x1519DC/0x24AE5C) nằm ngoài checksum, chỉ áp dụng Mode 33. Tower floor ghi cmd304 p1 Mode 131/132. Server có thể từ chối." y:y];
    return y;
}

#pragma mark - loot

- (CGFloat)buildCrystalTab:(CGFloat)y {
    __weak typeof(self) weakSelf = self;

    y = [self addSection:@"CRYSTAL — MODE 23" y:y];
    y = [self addNote:@"Chỉ Mode 23 gửi crystal lên server (Drops[1]). Muốn đổi số ví hiển thị (vàng/tím/xanh) hãy dùng tab BYPASS; giao dịch thật vẫn do server quyết định." y:y];
    y = [self addButton:@"Bật test Mode 23 (5 crystal/trận)" color:[UIColor colorWithRed:0.36 green:0.22 blue:0.62 alpha:1.0]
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
        [weakSelf showFeedback:@"Đã bật test Mode 23 (5 crystal/trận)" error:NO];
    } y:y];
    y = [self addToggle:@"Bật ghi đè crystal" key:@"dropOverrideOn" setter:^(BOOL on) {
        [DS3Config shared].dropOverrideOn = on;
    } y:y];
    y = [self addToggle:@"Tự dò ngưỡng (ăn ×2 / bị chặn ÷2)" key:@"dropAutoOn" setter:^(BOOL on) {
        [DS3Config shared].dropAutoOn = on;
    } y:y];
    y = [self addToggle:@"Thêm Mode 22/24/68 (drop qua cmd122)" key:@"dropExtraModesOn" setter:^(BOOL on) {
        [DS3Config shared].dropExtraModesOn = on;
    } y:y];
    y = [self addNote:@"Drop extra chỉ ghi slot 0..3; cmd 122 tự gửi sau reply Adventure theo IDA, server có thể dùng hoặc bỏ qua." y:y];
    y = [self addNote:@"Mode 23 nhận slot 0..3; Mode 33 nhận slot 0, 2, 3, 4 (slot 1 bị bỏ qua ở Mode 33, slot 4 ở Mode 23)." y:y];

    y = [self addSection:@"SLOT 1 — CRYSTAL" y:y];
    y = [self addToggle:@"Bật slot 1" key:@"slotCrystal" setter:^(BOOL on) {
        [DS3Config shared].slotCrystal = on;
    } y:y];
    y = [self addSlider:@"Số crystal mỗi trận" key:@"dropAmount1" min:0 max:500 step:1
                 setter:^(double v) { [DS3Config shared].dropAmount1 = (NSInteger)v; } y:y];

    y = [self addSection:@"SLOT 0 — GOLD BOX" y:y];
    y = [self addToggle:@"Bật slot 0" key:@"slotGoldBox" setter:^(BOOL on) {
        [DS3Config shared].slotGoldBox = on;
    } y:y];
    y = [self addSlider:@"Số gold box" key:@"dropAmount0" min:0 max:500 step:1
                 setter:^(double v) { [DS3Config shared].dropAmount0 = (NSInteger)v; } y:y];

    y = [self addSection:@"SLOT 2 — DROP 2" y:y];
    y = [self addToggle:@"Bật slot 2" key:@"slotDrop3" setter:^(BOOL on) {
        [DS3Config shared].slotDrop3 = on;
    } y:y];
    y = [self addSlider:@"Số lượng slot 2" key:@"dropAmount2" min:0 max:500 step:1
                 setter:^(double v) { [DS3Config shared].dropAmount2 = (NSInteger)v; } y:y];

    y = [self addSection:@"SLOT 3 — DROP 3" y:y];
    y = [self addToggle:@"Bật slot 3" key:@"slotDrop4" setter:^(BOOL on) {
        [DS3Config shared].slotDrop4 = on;
    } y:y];
    y = [self addSlider:@"Số lượng slot 3" key:@"dropAmount3" min:0 max:500 step:1
                 setter:^(double v) { [DS3Config shared].dropAmount3 = (NSInteger)v; } y:y];

    y = [self addSection:@"SLOT 4 — MẢNH GUNNER (Mode 33)" y:y];
    y = [self addToggle:@"Bật slot 4" key:@"slotGunnerPiece" setter:^(BOOL on) {
        [DS3Config shared].slotGunnerPiece = on;
    } y:y];
    y = [self addSlider:@"Số mảnh" key:@"dropAmount4" min:0 max:500 step:1
                 setter:^(double v) { [DS3Config shared].dropAmount4 = (NSInteger)v; } y:y];

    y = [self addButton:@"Bơm loot ngay (trận này)" color:[UIColor colorWithRed:0.30 green:0.20 blue:0.55 alpha:1.0]
                 action:^{
        NSString *r = [[DS3Exploits shared] injectDropsNow];
        BOOL failed = ![r hasPrefix:@"loot: đã bơm"];
        [weakSelf showFeedback:(r.length ? r : @"Không có phản hồi") error:failed];
    } y:y];
    return y;
}

#pragma mark - bypass

- (CGFloat)buildBypassTab:(CGFloat)y {
    DS3Config *c = [DS3Config shared];
    DS3Exploits *ex = [DS3Exploits shared];
    __weak typeof(self) weakSelf = self;
    UIColor *violet = [UIColor colorWithRed:0.40 green:0.22 blue:0.70 alpha:1.0];
    UIColor *grey = [UIColor colorWithWhite:0.22 alpha:1.0];
    UIColor *green = [UIColor colorWithRed:0.20 green:0.45 blue:0.32 alpha:1.0];
    UIColor *amber = [UIColor colorWithRed:0.45 green:0.32 blue:0.12 alpha:1.0];

    y = [self addSection:@"BYPASS NHANH" y:y];
    y = [self addButton:@"Bật preset: ví + daily + score" color:violet action:^{
        [[DS3Exploits shared] enableBypassPreset];
        [weakSelf rebuildTabContent];
        [weakSelf showFeedback:@"Đã bật preset bypass (ví + daily + score; client-visible)" error:NO];
    } y:y];
    y = [self addButton:@"Tắt bypass" color:grey action:^{
        [[DS3Exploits shared] disableBypass];
        [weakSelf rebuildTabContent];
        [weakSelf showFeedback:@"Đã tắt bypass" error:NO];
    } y:y];
    y = [self addNote:@"Ví/Daily chỉ sửa phản hồi server trả về + ghim GameState phía client (chỉ hiển thị trên máy, số dư thật trên server không đổi). Score/Raid sửa giá trị gửi đi; server vẫn quyết định chấp nhận." y:y];

    y = [self addSection:@"WALLET — VÀNG / XANH / TÍM" y:y];
    y = [self addToggle:@"Bật Wallet bypass" key:@"walletBypassOn" setter:^(BOOL on) {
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
                                  NSString *r = [[DS3Exploits shared] applyWalletBypassNow];
                                  [weakSelf rebuildTabContent];
                                  [weakSelf showFeedback:r error:[[r rangeOfString:@"unavailable"] location] != NSNotFound];
                              },
                              ^{
                                  DS3Config *cc = [DS3Config shared];
                                  cc.walletGreenTarget = 99999LL;
                                  [cc save];
                                  NSString *r = [[DS3Exploits shared] applyWalletBypassNow];
                                  [weakSelf rebuildTabContent];
                                  [weakSelf showFeedback:r error:[[r rangeOfString:@"unavailable"] location] != NSNotFound];
                              },
                              ^{
                                  DS3Config *cc = [DS3Config shared];
                                  cc.walletPurpleTarget = 999999LL;
                                  [cc save];
                                  NSString *r = [[DS3Exploits shared] applyWalletBypassNow];
                                  [weakSelf rebuildTabContent];
                                  [weakSelf showFeedback:r error:[[r rangeOfString:@"unavailable"] location] != NSNotFound];
                              }]
                        y:y];
    y = [self addNote:[NSString stringWithFormat:@"Target ví: vàng %@ · xanh %@ · tím %@. Chỉ sửa phản hồi JSON và ghim GameState phía client — client-visible, server không đổi.",
                       [self formatValue:(double)c.walletGoldTarget step:1],
                       [self formatValue:(double)c.walletGreenTarget step:1],
                       [self formatValue:(double)c.walletPurpleTarget step:1]] y:y];
    y = [self addTextBlock:[ex walletReport] height:44 y:y];

    y = [self addSection:@"DAILY — ĐIỂM QUEST / CHALLENGE" y:y];
    y = [self addToggle:@"Bật Daily/Quest point bypass" key:@"dailyBypassOn" setter:^(BOOL on) {
        DS3Config *cc = [DS3Config shared];
        cc.dailyBypassOn = on;
        [cc save];
    } y:y];
    y = [self addButton:@"Đặt 999,999 điểm & áp dụng" color:violet action:^{
        DS3Config *cc = [DS3Config shared];
        cc.dailyBypassOn = YES;
        cc.dailyPointTarget = 999999LL;
        [cc save];
        NSString *r = [[DS3Exploits shared] applyDailyBypassNow];
        [weakSelf rebuildTabContent];
        [weakSelf showFeedback:r error:[[r rangeOfString:@"unavailable"] location] != NSNotFound];
    } y:y];
    y = [self addNote:[NSString stringWithFormat:@"Target daily = %@ điểm. Ghi đè epoint/npoint/hpoint/qstpoint/point trong phản hồi và ghim GameState phía client; client-visible, điểm thật trên server không đổi.",
                       [self formatValue:(double)c.dailyPointTarget step:1]] y:y];
    y = [self addTextBlock:[ex dailyReport] height:44 y:y];

    y = [self addSection:@"SCORE — SIEGE / RAID / BATTLE" y:y];
    y = [self addToggle:@"Bật Score boost (Mode 23/39/41...)" key:@"scoreOn" setter:^(BOOL on) {
        DS3Config *cc = [DS3Config shared];
        cc.scoreOn = on;
        [cc save];
    } y:y];
    y = [self addButtonRow:@[@"100M", @"1B", @"2B", @"9.99B"]
                     colors:@[green, green, amber, violet]
                    actions:@[^{
                                  DS3Config *cc = [DS3Config shared];
                                  cc.scoreOn = YES;
                                  cc.scoreTarget = 100000000LL;
                                  [cc save];
                                  [weakSelf rebuildTabContent];
                                  [weakSelf showFeedback:@"Đã đặt Score mục tiêu 100M (server tự quyết định)" error:NO];
                              },
                              ^{
                                  DS3Config *cc = [DS3Config shared];
                                  cc.scoreOn = YES;
                                  cc.scoreTarget = 1000000000LL;
                                  [cc save];
                                  [weakSelf rebuildTabContent];
                                  [weakSelf showFeedback:@"Đã đặt Score mục tiêu 1B (server tự quyết định)" error:NO];
                              },
                              ^{
                                  DS3Config *cc = [DS3Config shared];
                                  cc.scoreOn = YES;
                                  cc.scoreTarget = 2000000000LL;
                                  [cc save];
                                  [weakSelf rebuildTabContent];
                                  [weakSelf showFeedback:@"Đã đặt Score mục tiêu 2B (server tự quyết định)" error:NO];
                              },
                              ^{
                                  DS3Config *cc = [DS3Config shared];
                                  cc.scoreOn = YES;
                                  cc.scoreTarget = 9990000000LL;
                                  [cc save];
                                  [weakSelf rebuildTabContent];
                                  [weakSelf showFeedback:@"Đã đặt Score mục tiêu 9.99B (server tự quyết định)" error:NO];
                              }]
                        y:y];
    y = [self addNote:[NSString stringWithFormat:@"Mục tiêu hiện tại: %@ điểm (sàn; điểm cao hơn được giữ). Mode 23/39/41 ghim qua màn kết quả; 39/41 giới hạn 2B. Server vẫn quyết định.",
                       [self formatValue:(double)c.scoreTarget step:1]] y:y];
    y = [self addToggle:@"Bật Raid curstep boost (Mode 104)" key:@"raidStepOn" setter:^(BOOL on) {
        [DS3Config shared].raidStepOn = on;
    } y:y];
    y = [self addSlider:@"Raid curstep target" key:@"raidStepTarget" min:0 max:2000000000 step:1000
                 setter:^(double v) { [DS3Config shared].raidStepTarget = (int64_t)v; } y:y];
    y = [self addNote:@"Mode 104 cmd 222 p2 = curstep. Server có thể cap/từ chối; chỉ thử acc phụ và xem reward log." y:y];
    return y;
}

#pragma mark - extra

- (CGFloat)buildDeepTab:(CGFloat)y {
    __weak typeof(self) weakSelf = self;

    y = [self addSection:@"ADVENTURE — STAGE SPOOF" y:y];
    y = [self addToggle:@"Bật stage spoof" key:@"stageSpoofOn" setter:^(BOOL on) {
        [DS3Config shared].stageSpoofOn = on;
    } y:y];
    y = [self addSlider:@"Stage gửi lên server" key:@"stageSpoofValue" min:1 max:300 step:1
                 setter:^(double v) { [DS3Config shared].stageSpoofValue = (NSInteger)v; } y:y];
    y = [self addToggle:@"Ép expected-stage cho nhánh p6 (local)" key:@"expectedStageOn" setter:^(BOOL on) {
        [DS3Config shared].expectedStageOn = on;
    } y:y];
    y = [self addSlider:@"Input stage cần khớp expected+1" key:@"expectedStageValue" min:1 max:300 step:1
                 setter:^(double v) { [DS3Config shared].expectedStageValue = (NSInteger)v; } y:y];
    y = [self addNote:@"Đánh màn thật nhưng packet win gửi stage = stage spoof (cmd 108 p3, Mode 3). Expected-stage ghi stage-1 vào cả 0x1FF4B0/C0/D0 để check local (expected+1 == input_stage) qua; chỉ là progress/UI consistency + có thể trigger cmd72, không tự forge reward." y:y];

    y = [self addSection:@"CMD 108 — SLOT 4 / 5 / 7 / 8" y:y];
    y = [self addToggle:@"Bật slot 4" key:@"slot4On" setter:^(BOOL on) {
        [DS3Config shared].slot4On = on;
    } y:y];
    y = [self addSlider:@"Giá trị slot 4 (0..1)" key:@"slot4Value" min:0 max:1 step:1
                 setter:^(double v) { [DS3Config shared].slot4Value = (NSInteger)v; } y:y];
    y = [self addToggle:@"Bật slot 5" key:@"slot5On" setter:^(BOOL on) {
        [DS3Config shared].slot5On = on;
    } y:y];
    y = [self addSlider:@"Giá trị slot 5 (0..1)" key:@"slot5Value" min:0 max:1 step:1
                 setter:^(double v) { [DS3Config shared].slot5Value = (NSInteger)v; } y:y];
    y = [self addToggle:@"Bật slot 7 (int khác 0)" key:@"slot7On" setter:^(BOOL on) {
        [DS3Config shared].slot7On = on;
    } y:y];
    y = [self addSlider:@"Giá trị slot 7" key:@"slot7Value" min:0 max:2000000000 step:1
                 setter:^(double v) { [DS3Config shared].slot7Value = (NSInteger)v; } y:y];
    y = [self addToggle:@"Bật slot 8" key:@"slot8On" setter:^(BOOL on) {
        [DS3Config shared].slot8On = on;
    } y:y];
    y = [self addSlider:@"Giá trị slot 8" key:@"slot8Value" min:0 max:2000000000 step:1
                 setter:^(double v) { [DS3Config shared].slot8Value = (NSInteger)v; } y:y];
    y = [self addNote:@"Slot 4: byte ^ 1; slot 5: byte; slot 7: int != 0; slot 8: int + 1. Chỉ áp dụng Mode 3 / cmd 108; server có thể bỏ qua." y:y];

    y = [self addSection:@"CMD 108 — SLOT 6 / 9" y:y];
    y = [self addToggle:@"Bật slot 6 (p6 branch)" key:@"slot6On" setter:^(BOOL on) {
        [DS3Config shared].slot6On = on;
    } y:y];
    y = [self addSlider:@"Slot 6 selector (0..2)" key:@"slot6Value" min:0 max:2 step:1
                 setter:^(double v) { [DS3Config shared].slot6Value = (NSInteger)v; } y:y];
    y = [self addToggle:@"Bật slot 9" key:@"slot9On" setter:^(BOOL on) {
        [DS3Config shared].slot9On = on;
    } y:y];
    y = [self addSlider:@"Giá trị slot 9 (int32)" key:@"slot9Value" min:-2147483648.0 max:2147483647.0 step:1
                 setter:^(double v) {
        DS3Config *cc = [DS3Config shared];
        cc.slot9Value = (NSInteger)MAX(-2147483648.0, MIN(2147483647.0, (double)llround(v)));
    } y:y];
    y = [self addNote:@"Slot 6 chỉ nhận 0..2 (nhánh p6); slot 9 là int32. Chỉ áp dụng Mode 3 / cmd 108; server có thể bỏ qua." y:y];

    y = [self addSection:@"SCORE RAW FIELDS — MODE 23/39/41" y:y];
    y = [self addToggle:@"Mode 23 — wave/kill (cmd102 p5)" key:@"mode23WaveOn" setter:^(BOOL on) {
        [DS3Config shared].mode23WaveOn = on;
    } y:y];
    y = [self addSlider:@"Wave/kill value" key:@"mode23WaveValue" min:0 max:100000 step:1
                 setter:^(double v) { [DS3Config shared].mode23WaveValue = (NSInteger)v; } y:y];
    y = [self addToggle:@"Token 0x21D160 (cmd122 p5)" key:@"token160On" setter:^(BOOL on) {
        [DS3Config shared].token160On = on;
    } y:y];
    y = [self addSlider:@"token160 source" key:@"token160Value" min:0 max:1000000 step:1
                 setter:^(double v) { [DS3Config shared].token160Value = (NSInteger)v; } y:y];
    y = [self addToggle:@"Token 0x21D170 (cmd122 p6 / p9)" key:@"token170On" setter:^(BOOL on) {
        [DS3Config shared].token170On = on;
    } y:y];
    y = [self addSlider:@"token170 source" key:@"token170Value" min:0 max:1000000 step:1
                 setter:^(double v) { [DS3Config shared].token170Value = (NSInteger)v; } y:y];
    y = [self addToggle:@"Mode 39 — field p2" key:@"mode39FieldOn" setter:^(BOOL on) {
        [DS3Config shared].mode39FieldOn = on;
    } y:y];
    y = [self addSlider:@"Mode 39 p2 value" key:@"mode39FieldValue" min:0 max:2000000000 step:1000
                 setter:^(double v) { [DS3Config shared].mode39FieldValue = (NSInteger)v; } y:y];
    y = [self addToggle:@"Mode 41 — field p0" key:@"mode41FieldAOn" setter:^(BOOL on) {
        [DS3Config shared].mode41FieldAOn = on;
    } y:y];
    y = [self addSlider:@"Mode 41 p0 value" key:@"mode41FieldAValue" min:0 max:2000000000 step:1000
                 setter:^(double v) { [DS3Config shared].mode41FieldAValue = (NSInteger)v; } y:y];
    y = [self addToggle:@"Mode 41 — field p2" key:@"mode41FieldBOn" setter:^(BOOL on) {
        [DS3Config shared].mode41FieldBOn = on;
    } y:y];
    y = [self addSlider:@"Mode 41 p2 value" key:@"mode41FieldBValue" min:0 max:2000000000 step:1000
                 setter:^(double v) { [DS3Config shared].mode41FieldBValue = (NSInteger)v; } y:y];
    y = [self addNote:@"Các field raw không nằm trong checksum (p1/p8 mode23, p1/p3 mode41). Token 160/170 chỉ ghi ở mode 22/23/24/68; token170 cũng đổi mode23 cmd102 p9. Server có thể bỏ qua hoặc từ chối — chưa live-proven, thử acc phụ. Slider thô; dùng /cfg nếu cần giá trị chính xác." y:y];

    y = [self addSection:@"RAID 104 — RECORD TAMPER" y:y];
    y = [self addToggle:@"Bật sửa record Raid 104" key:@"raidTamperOn" setter:^(BOOL on) {
        [DS3Config shared].raidTamperOn = on;
    } y:y];
    y = [self addSlider:@"Stage record" key:@"raidStage" min:0 max:300 step:1
                 setter:^(double v) { [DS3Config shared].raidStage = (NSInteger)v; } y:y];
    y = [self addSlider:@"Level record" key:@"raidLevel" min:0 max:999 step:1
                 setter:^(double v) { [DS3Config shared].raidLevel = (NSInteger)v; } y:y];
    y = [self addSlider:@"Limit record (giây)" key:@"raidLimit" min:0 max:99999 step:10
                 setter:^(double v) { [DS3Config shared].raidLimit = (NSInteger)v; } y:y];
    y = [self addNote:@"Raid: ghi record stage/level/limit + tính lại chksum chỉ để qua local checksum gate trước khi gửi cmd 222. Cmd 222 vẫn mang stg_seq/state/curstep hiện có — không tự tạo thêm phần thưởng; server có thể từ chối." y:y];
    y = [self addNote:@"Mode 106 là Daily Challenge: 0x246024 = độ khó, 0x2460DC = stage (không phải score). Dùng tab BYPASS cho daily points." y:y];

    y = [self addSection:@"SHOP — SỐ LƯỢNG MUA" y:y];
    y = [self addToggle:@"Bật shop quantity" key:@"shopQtyOn" setter:^(BOOL on) {
        [DS3Config shared].shopQtyOn = on;
    } y:y];
    y = [self addSlider:@"Số lượng mua (p1)" key:@"shopQty" min:2 max:99 step:1
                 setter:^(double v) { [DS3Config shared].shopQty = (NSInteger)v; } y:y];
    y = [self addNote:@"Mua 1 món trong shop → hook bắt cmd 130 → gửi lại packet với p1 = số này, seq mới." y:y];

    y = [self addSection:@"MAIL — GỬI LẠI CLAIM" y:y];
    y = [self addButtonRow:@[@"MAIL x3", @"MAIL x5", @"MAIL x10"]
                     colors:@[[UIColor colorWithRed:0.30 green:0.22 blue:0.10 alpha:1.0],
                              [UIColor colorWithRed:0.36 green:0.24 blue:0.10 alpha:1.0],
                              [UIColor colorWithRed:0.42 green:0.26 blue:0.10 alpha:1.0]]
                    actions:@[^{
                                  DS3Exploits *e = [DS3Exploits shared];
                                  if (![e hasMailPayload]) {
                                      [weakSelf showFeedback:@"Chưa bắt được mail claim — mở 1 mail trước" error:YES];
                                      return;
                                  }
                                  [e mailSpam:3];
                                  [weakSelf showFeedback:@"Đã gửi lại mail x3" error:NO];
                              },
                              ^{
                                  DS3Exploits *e = [DS3Exploits shared];
                                  if (![e hasMailPayload]) {
                                      [weakSelf showFeedback:@"Chưa bắt được mail claim — mở 1 mail trước" error:YES];
                                      return;
                                  }
                                  [e mailSpam:5];
                                  [weakSelf showFeedback:@"Đã gửi lại mail x5" error:NO];
                              },
                              ^{
                                  DS3Exploits *e = [DS3Exploits shared];
                                  if (![e hasMailPayload]) {
                                      [weakSelf showFeedback:@"Chưa bắt được mail claim — mở 1 mail trước" error:YES];
                                      return;
                                  }
                                  [e mailSpam:10];
                                  [weakSelf showFeedback:@"Đã gửi lại mail x10" error:NO];
                              }]
                        y:y];
    y = [self addNote:@"Bấm claim 1 mail trước (để hook bắt cmd 86), xong bấm MAIL xN để gửi lại cùng số mail với seq mới." y:y];

    y = [self addSection:@"LOBBY CLAIM — CMD 306 (PROBE)" y:y];
    y = [self addButton:@"Gửi thử claim lobby 306" color:[UIColor colorWithRed:0.36 green:0.25 blue:0.12 alpha:1.0]
                 action:^{
        NSString *r = [[DS3Exploits shared] probeCmd306];
        BOOL failed = [r rangeOfString:@"đã gửi"].location == NSNotFound;
        [weakSelf showFeedback:r error:failed];
    } y:y];
    y = [self addNote:@"Action này gọi trực tiếp sendNetCmd(306), bỏ qua gate arm/done/khoảng thời gian phía client. Request chỉ mang token server-issued; server quyết định có cộng money/crystal/p_money/p_crystal hay không. Chỉ bấm thử có chủ đích." y:y];

    y = [self addSection:@"UNLOCK STARS — LOCAL" y:y];
    y = [self addButton:@"Mở tối đa sao (3 × mọi màn)" color:[UIColor colorWithRed:0.25 green:0.42 blue:0.30 alpha:1.0]
                 action:^{
        int n = [[DS3Exploits shared] unlockAllStars];
        NSString *msg = n > 0 ? [NSString stringWithFormat:@"Đã mở %d sao (chỉ local)", n]
                              : @"Không có sao nào thay đổi";
        [weakSelf showFeedback:msg error:(n <= 0)];
    } y:y];
    y = [self addNote:@"Ghi star grid client (20 chương × 10 màn × 3 loại) = 3. Chỉ local, không lên server." y:y];
    return y;
}

#pragma mark - log

- (CGFloat)buildNetTab:(CGFloat)y {
    __weak typeof(self) weakSelf = self;

    y = [self addSection:@"LOG SERVER (LIVE)" y:y];
    y = [self addToggle:@"Bắt log server" key:@"netRingOn" setter:^(BOOL on) {
        [DS3Config shared].netRingOn = on;
    } y:y];
    y = [self addToggle:@"Log money Δ" key:@"logMoneyDelta" setter:^(BOOL on) {
        [DS3Config shared].logMoneyDelta = on;
    } y:y];
    y = [self addToggle:@"Auto-copy sau trận" key:@"autoCopySvr" setter:^(BOOL on) {
        [DS3Config shared].autoCopySvr = on;
    } y:y];

    _netView = [[UITextView alloc] initWithFrame:CGRectMake(2, y, _content.bounds.size.width - 4, 220.0)];
    _netView.editable = NO;
    _netView.selectable = YES;
    _netView.backgroundColor = [UIColor colorWithWhite:0.0 alpha:0.45];
    _netView.textColor = [UIColor colorWithRed:0.65 green:0.90 blue:0.70 alpha:1.0];
    UIFont *mono = [UIFont fontWithName:@"Menlo" size:10.0];
    _netView.font = mono ?: [UIFont systemFontOfSize:10.0];
    _netView.layer.cornerRadius = 8;
    _netView.text = @"";
    _netText = nil;
    [_content addSubview:_netView];
    y += 228.0;

    y = [self addButtonRow:@[@"Làm mới", @"Xoá log", @"Copy log"]
                     colors:@[[UIColor darkGrayColor], [UIColor darkGrayColor], [UIColor colorWithRed:0.24 green:0.30 blue:0.62 alpha:1.0]]
                    actions:@[^{
                                  [weakSelf refreshIfVisible];
                                  [weakSelf showFeedback:@"Đã làm mới log & packet" error:NO];
                              },
                              ^{
                                  [weakSelf clearLogView];
                                  [weakSelf showFeedback:@"Đã xoá log" error:NO];
                              },
                              ^{
                                  NSString *joined = [[[DS3Exploits shared] netLines] componentsJoinedByString:@"\n"];
                                  if (joined.length == 0) {
                                      [weakSelf showFeedback:@"Log đang trống" error:YES];
                                      return;
                                  }
                                  [UIPasteboard generalPasteboard].string = joined;
                                  [weakSelf showFeedback:[NSString stringWithFormat:@"Đã sao chép log (%lu ký tự)", (unsigned long)joined.length] error:NO];
                              }]
                        y:y];

    y = [self addSection:@"PACKET WIRE" y:y];
    _packetView = [[UITextView alloc] initWithFrame:CGRectMake(2, y, _content.bounds.size.width - 4, 64.0)];
    _packetView.editable = NO;
    _packetView.selectable = YES;
    _packetView.backgroundColor = [UIColor colorWithWhite:0.0 alpha:0.40];
    _packetView.textColor = [UIColor colorWithRed:0.70 green:0.88 blue:0.75 alpha:1.0];
    _packetView.font = mono ?: [UIFont systemFontOfSize:10.0];
    _packetView.layer.cornerRadius = 7;
    _packetView.text = @"";
    _packetText = nil;
    [_content addSubview:_packetView];
    y += 72.0;

    y = [self addButtonRow:@[@"Gửi lại frame", @"Copy packet"]
                     colors:@[[UIColor colorWithRed:0.24 green:0.30 blue:0.62 alpha:1.0],
                              [UIColor colorWithRed:0.24 green:0.30 blue:0.62 alpha:1.0]]
                    actions:@[^{
                                  BOOL ok = [[DS3Exploits shared] replayCapturedPacket];
                                  NSString *msg = ok ? @"Đã gửi lại frame wire gần nhất"
                                                     : @"Chưa bắt được frame wire để gửi lại";
                                  [weakSelf showFeedback:msg error:!ok];
                              },
                              ^{
                                  NSString *pkt = [[DS3Exploits shared] capturedPacketHex] ?: @"";
                                  BOOL ok = pkt.length > 0 && ![pkt hasPrefix:@"("];
                                  if (ok) [UIPasteboard generalPasteboard].string = pkt;
                                  NSString *msg = ok ? @"Đã sao chép packet"
                                                     : @"Chưa có packet hợp lệ để sao chép";
                                  [weakSelf showFeedback:msg error:!ok];
                              }]
                        y:y];

    y = [self addSection:@"CMD 122 — AUTO REPORT" y:y];
    UILabel *c122 = [[UILabel alloc] initWithFrame:CGRectMake(2, y, _content.bounds.size.width - 4, 46)];
    c122.numberOfLines = 0;
    c122.font = mono ?: [UIFont systemFontOfSize:10.0];
    c122.textColor = [UIColor colorWithRed:0.70 green:0.88 blue:0.75 alpha:1.0];
    c122.backgroundColor = [UIColor colorWithWhite:0.0 alpha:0.40];
    c122.layer.cornerRadius = 7;
    c122.text = [[DS3Exploits shared] cmd122Line];
    _cmd122Label = c122;
    _cmd122Text = c122.text;
    [_content addSubview:c122];
    y += 54.0;
    y = [self addNote:@"Packet tự động p0..p6: score reply, 4 drop slot, token160/token170. Ghi log để A/B xem server phản ứng thế nào; chưa rõ nghĩa phía server." y:y];

    y = [self addSection:@"BURST — GỬI LẠI SAU CLEAR" y:y];
    y = [self addToggle:@"Bật burst khi clear" key:@"burstOn" setter:^(BOOL on) {
        [DS3Config shared].burstOn = on;
    } y:y];
    y = [self addSlider:@"Số lần gửi lại" key:@"burstCount" min:1 max:10 step:1
                 setter:^(double v) { [DS3Config shared].burstCount = (NSInteger)v; } y:y];
    y = [self addSlider:@"Khoảng cách (ms)" key:@"burstIntervalMs" min:300 max:5000 step:100
                 setter:^(double v) { [DS3Config shared].burstIntervalMs = (NSInteger)v; } y:y];
    y = [self addNote:@"Sau mỗi clear reward, tự gửi lại frame thắng cmd 108 đã bắt N lần, cách nhau theo ms. Thử nghiệm, server có thể từ chối." y:y];

    y = [self addSection:@"CẤU HÌNH (CLIPBOARD)" y:y];
    y = [self addNote:@"Export/import dùng JSON trong clipboard. Import chỉ ghi các trường có trong JSON; các trường không có vẫn giữ nguyên." y:y];
    y = [self addButtonRow:@[@"Export cfg", @"Import cfg"]
                     colors:@[[UIColor colorWithRed:0.24 green:0.30 blue:0.62 alpha:1.0],
                              [UIColor colorWithRed:0.24 green:0.30 blue:0.62 alpha:1.0]]
                    actions:@[^{
                                  NSString *json = [[DS3Config shared] exportJSON] ?: @"";
                                  BOOL ok = json.length > 0;
                                  if (ok) [UIPasteboard generalPasteboard].string = json;
                                  NSString *msg = ok ? [NSString stringWithFormat:@"Đã sao chép cấu hình (%lu ký tự)", (unsigned long)json.length]
                                                     : @"Không xuất được cấu hình";
                                  [weakSelf showFeedback:msg error:!ok];
                              },
                              ^{
                                  NSString *clip = [UIPasteboard generalPasteboard].string ?: @"";
                                  BOOL ok = [[DS3Config shared] importJSON:clip];
                                  if (ok) {
                                      [weakSelf rebuildTabContent];
                                      [weakSelf showFeedback:@"Đã nhập cấu hình từ clipboard" error:NO];
                                  } else {
                                      [weakSelf showFeedback:@"Import thất bại — clipboard phải là JSON cấu hình hợp lệ" error:YES];
                                  }
                              }]
                        y:y];

    return y;
}

@end
