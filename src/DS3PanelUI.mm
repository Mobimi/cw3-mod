#import "DS3PanelUI.h"
#import <objc/runtime.h>
#import "DS3Config.h"
#import "DS3Exploits.h"
#import "CW3Config.h"
#import "CW3Hooks.h"
#import "CW3Logger.h"

static NSString *const kDS3FabX = @"ds3.fab.x";
static NSString *const kDS3FabY = @"ds3.fab.y";

typedef NS_ENUM(NSInteger, DS3Tab) {
    DS3TabAuto = 0,
    DS3TabGold,
    DS3TabDrops,
    DS3TabCombat,
    DS3TabTurret,
    DS3TabArmy,
    DS3TabWorld,
    DS3TabBattle,
    DS3TabNet,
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
    hud.textAlignment = NSTextAlignmentLeft;
    [window addSubview:hud];
    _hud = hud;

    [self buildPanelWithWindow:window];
    [[DS3Exploits shared] start];
    CW3LogInfo(@"DS3", @"DeepSeek Mod CW3 panel attached (%.0fx%.0f)", scr.width, scr.height);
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

#pragma mark - panel shell

- (void)buildPanelWithWindow:(UIWindow *)window {
    CGFloat w = MIN(430.0, window.bounds.size.width - 30.0);
    CGFloat h = window.bounds.size.height - 66.0;

    UIView *panel = [[UIView alloc] initWithFrame:CGRectMake(window.bounds.size.width, 33, w, h)];
    panel.backgroundColor = [UIColor colorWithRed:0.045 green:0.055 blue:0.10 alpha:0.97];
    panel.layer.cornerRadius = 14;
    panel.layer.borderWidth = 1.0;
    panel.layer.borderColor = [UIColor colorWithRed:0.45 green:0.35 blue:0.95 alpha:0.55].CGColor;
    panel.hidden = YES;

    UILabel *title = [[UILabel alloc] initWithFrame:CGRectMake(14, 8, w - 60, 24)];
    title.text = @"DeepSeek Mod CW3";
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
    _statusLabel.text = @"DS3 ready";
    [panel addSubview:_statusLabel];

    _tabBar = [[UIScrollView alloc] initWithFrame:CGRectMake(8, 52, w - 16, 32)];
    _tabBar.showsHorizontalScrollIndicator = NO;
    [panel addSubview:_tabBar];

    _content = [[UIScrollView alloc] initWithFrame:CGRectMake(10, 90, w - 20, h - 96)];
    _content.showsVerticalScrollIndicator = YES;
    [panel addSubview:_content];

    [window addSubview:panel];
    _panel = panel;

    [self buildTabBar];
    _tab = DS3TabAuto;
    [self rebuildTabContent];

    __weak typeof(self) weakSelf = self;
    _uiTimer = [NSTimer scheduledTimerWithTimeInterval:0.6 repeats:YES block:^(NSTimer *t) {
        [weakSelf refreshIfVisible];
    }];
}

- (void)buildTabBar {
    NSArray<NSString *> *names = @[@"AUTO", @"GOLD", @"DROPS", @"COMBAT", @"TURRET", @"ARMY", @"WORLD", @"BATTLE", @"NET"];
    CGFloat x = 0;
    for (NSInteger i = 0; i < (NSInteger)names.count; i++) {
        UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
        b.tag = i;
        [b setTitle:names[i] forState:UIControlStateNormal];
        b.titleLabel.font = [UIFont boldSystemFontOfSize:10.5];
        CGSize size = [names[i] sizeWithAttributes:@{NSFontAttributeName: [UIFont boldSystemFontOfSize:10.5]}];
        CGFloat bw = MAX(52.0, size.width + 16.0);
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

- (void)togglePanelFromFab {
    if (_isOpen) [self closePanel];
    else [self openPanel];
}

- (void)scheduleSave {
    [_saveTimer invalidate];
    __weak typeof(self) weakSelf = self;
    _saveTimer = [NSTimer scheduledTimerWithTimeInterval:0.6 repeats:NO block:^(NSTimer *t) {
        [weakSelf flushSave];
    }];
}

- (void)flushSave {
    [[DS3Config shared] save];
}

- (void)openPanel {
    if (_isOpen || _isAnimating || !_panel) return;
    _isOpen = YES;
    _isAnimating = YES;
    _panel.hidden = NO;
    [self rebuildTabContent];
    [UIView animateWithDuration:0.28 animations:^{
        self->_panel.frame = CGRectMake(15, 33, self->_panel.bounds.size.width, self->_panel.bounds.size.height);
    } completion:^(BOOL finished) {
        self->_isAnimating = NO;
        [self refreshIfVisible];
    }];
    CW3LogInfo(@"DS3", @"panel opened");
}

- (void)closePanel {
    if (!_isOpen || _isAnimating) return;
    _isAnimating = YES;
    CGFloat offX = _panel.superview.bounds.size.width;
    [UIView animateWithDuration:0.24 animations:^{
        self->_panel.frame = CGRectMake(offX, 33, self->_panel.bounds.size.width, self->_panel.bounds.size.height);
    } completion:^(BOOL finished) {
        self->_panel.hidden = YES;
        self->_isOpen = NO;
        self->_isAnimating = NO;
        [[DS3Config shared] save];
    }];
}

- (void)refreshIfVisible {
    DS3Exploits *ex = [DS3Exploits shared];
    CW3RuntimeSnapshot s = [[CW3Hooks shared] snapshot];

    _hud.hidden = !s.inBattle;
    if (s.inBattle) _hud.text = [ex hudLine];

    if (!_panel || _panel.hidden) return;
    _statusLabel.text = [ex statusLine];
    if (_tab == DS3TabNet && _netView) {
        NSArray<NSString *> *lines = [ex netLines];
        _netView.text = [lines componentsJoinedByString:@"\n"];
        if (_netView.text.length > 0) [_netView scrollRangeToVisible:NSMakeRange(_netView.text.length - 1, 1)];
    }
    if (_liveLabel) {
        _liveLabel.text = [NSString stringWithFormat:@"mode %d | scene %d | allies %d | enemies %d | 7⭐ %d | gold %lld | Δ %+lld",
                           s.battleMode, s.sceneId, s.activeAllies, s.activeEnemies, s.sevenStarCount,
                           (long long)s.battleGold, (long long)[ex lastMoneyDelta]];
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

#pragma mark - tab content

- (void)rebuildTabContent {
    for (UIView *v in _content.subviews) [v removeFromSuperview];
    _toggleSetters = [NSMutableArray array];
    _sliderSetters = [NSMutableArray array];
    _liveLabel = nil;
    _netView = nil;

    [self highlightTabs];

    CGFloat y = 4;
    switch (_tab) {
        case DS3TabAuto:    y = [self buildAutoTab:y]; break;
        case DS3TabGold:    y = [self buildGoldTab:y]; break;
        case DS3TabDrops:   y = [self buildDropsTab:y]; break;
        case DS3TabCombat:  y = [self buildCombatTab:y]; break;
        case DS3TabTurret:  y = [self buildTurretTab:y]; break;
        case DS3TabArmy:    y = [self buildArmyTab:y]; break;
        case DS3TabWorld:   y = [self buildWorldTab:y]; break;
        case DS3TabBattle:  y = [self buildBattleTab:y]; break;
        case DS3TabNet:     y = [self buildNetTab:y]; break;
        default: break;
    }
    _content.contentSize = CGSizeMake(_content.bounds.size.width, y + 20);
    [self refreshIfVisible];
}

- (CGFloat)buildAutoTab:(CGFloat)y {
    DS3Config *c = [DS3Config shared];
    DS3Exploits *ex = [DS3Exploits shared];
    __weak typeof(self) weakSelf = self;

    y = [self addSection:@"MỘT NÚT — BẬT RỒI CHƠI" y:y];
    y = [self addNote:@"Bật công tắc dưới, vào map hard chơi bình thường. Mỗi trận app tự ghi log. Xong bấm COPY REPORT rồi dán cho tôi." y:y];

    y = [self addToggle:@"BẬT HẾT (AUTO)" value:c.autoMode setter:^(BOOL on) {
        DS3Config *cc = [DS3Config shared];
        CW3Config *main = [CW3Config shared];
        cc.autoMode = on;
        if (on) {
            cc.goldOverrideOn = YES;
            cc.autoCalOn = YES;
            if (cc.goldTarget < 8000) cc.goldTarget = 8000;
            cc.dropOverrideOn = YES;
            cc.slotGoldBox = YES;
            cc.slotCrystal = YES;
            cc.slotDrop3 = YES;
            cc.slotDrop4 = YES;
            cc.slotGunnerPiece = YES;
            cc.playtimeProbeOn = YES;
            cc.autoLogOn = YES;
            cc.netRingOn = YES;
            cc.burstOn = YES;
            cc.burstCount = 2;
            cc.burstIntervalMs = 1800;
            // Safety stack only: never kill the tower early (server skips the result screen),
            // never touch damage/attack speed.
            cc.autoKillTower = NO;
            main.towerGodMode = YES;
            main.antiFreeze = YES;
            main.enemyZeroAtk = YES;
            if (main.gameSpeed < 10.0f) main.gameSpeed = 10.0f;
            main.skipAnimation = YES;
        } else {
            cc.goldOverrideOn = NO;
            cc.autoCalOn = NO;
            cc.dropOverrideOn = NO;
            cc.burstOn = NO;
        }
        [cc save];
        [[DS3Exploits shared] applyOnce];
        [weakSelf rebuildTabContent];
    } y:y];

    y = [self addToggle:@"Auto-kill CHỈ NGOÀI map (test Siege/Gunner)" value:c.autoKillNonMap
                setter:^(BOOL on) {
                    DS3Config *cc = [DS3Config shared];
                    cc.autoKillNonMap = on;
                    if (on && cc.autoKillDelayTicks < 200) cc.autoKillDelayTicks = 300;
                } y:y];

    _liveLabel = [[UILabel alloc] initWithFrame:CGRectMake(2, y, _content.bounds.size.width - 4, 16)];
    _liveLabel.font = [UIFont systemFontOfSize:10.0];
    _liveLabel.textColor = [UIColor colorWithWhite:0.62 alpha:1.0];
    [_content addSubview:_liveLabel];
    y += 20;

    y = [self addButtonRow:@[@"COPY REPORT", @"LƯU REPORT", @"XOÁ LOG"]
                     colors:@[[UIColor colorWithRed:0.24 green:0.30 blue:0.62 alpha:1.0],
                              [UIColor darkGrayColor],
                              [UIColor darkGrayColor]]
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
                                  CW3LogInfo(@"DS3", @"report saved to %@", path);
                               },
                              ^{
                                  [[DS3Exploits shared] clearHistory];
                                  [[DS3Exploits shared] clearNetLines];
                                  [weakSelf rebuildTabContent];
                               }]
                          y:y];

    y = [self addSection:@"REPORT (tự tổng hợp)" y:y];
    y = [self addTextBlock:[ex autoReport] height:230 y:y];
    y = [self addNote:@"AUTO bật sẵn: vàng 8k + tự dò trần, drop Mode 23 tự tăng khi ăn, playtime x4 khi bị nuốt, God Mode + heal để khỏi chết, game speed 10x, burst 2 lần, log tự động. KHÔNG auto-kill trụ và KHÔNG tăng damage để trận kết thúc đúng thứ tự, vẫn có bảng chọn chơi tiếp." y:y];
    y = [self addNote:@"Không cần hiểu tab nào khác. Chỉ dùng tab AUTO." y:y];
    return y;
}

- (CGFloat)buildGoldTab:(CGFloat)y {
    DS3Config *c = [DS3Config shared];
    DS3Exploits *ex = [DS3Exploits shared];
    __weak typeof(self) weakSelf = self;

    y = [self addSection:@"VÀNG TRẬN — Adventure Mode 3/24 (cmd 108)" y:y];
    _liveLabel = [[UILabel alloc] initWithFrame:CGRectMake(2, y, _content.bounds.size.width - 4, 16)];
    _liveLabel.font = [UIFont systemFontOfSize:10.0];
    _liveLabel.textColor = [UIColor colorWithWhite:0.62 alpha:1.0];
    [_content addSubview:_liveLabel];
    y += 20;

    y = [self addToggle:@"Bật override vàng" value:c.goldOverrideOn setter:^(BOOL on) {
        c.goldOverrideOn = on;
        if (on) [[DS3Exploits shared] applyOnce];
    } y:y];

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

    y = [self addSection:@"TỰ DÒ TRẦN (auto-calibrate)" y:y];
    y = [self addToggle:@"Bật tự dò (mỗi trận +bước)" value:c.autoCalOn setter:^(BOOL on) {
        c.autoCalOn = on;
        if (on) { c.goldOverrideOn = YES; }
    } y:y];
    y = [self addSlider:@"Bước tăng" min:50 max:1000 value:(double)c.autoCalStep step:50
                 setter:^(double v) { c.autoCalStep = (NSInteger)v; } y:y];
    y = [self addSlider:@"Trần tối đa" min:1000 max:50000 value:(double)c.autoCalMax step:500
                 setter:^(double v) { c.autoCalMax = (int64_t)v; } y:y];
    y = [self addNote:@"Auto: thắng trận → nếu money Δ >= target thì +bước; nếu bị nuốt (Δ=0) thì khoá trần đã học và tự tắt. Trần lưu theo stage." y:y];

    y = [self addSection:@"TRẦN ĐÃ HỌC" y:y];
    y = [self addTextBlock:[ex stageCapsText] height:76 y:y];
    y = [self addButtonRow:@[@"Xoá trần", @"Copy lịch sử"]
                     colors:@[[UIColor darkGrayColor], [UIColor colorWithRed:0.24 green:0.30 blue:0.62 alpha:1.0]]
                    actions:@[^{ [[DS3Config shared] clearCaps]; [weakSelf rebuildTabContent]; },
                              ^{ [UIPasteboard generalPasteboard].string = [[[DS3Exploits shared] history] componentsJoinedByString:@"\n"]; }]
                          y:y];
    y = [self addTextBlock:[[ex history] componentsJoinedByString:@"\n"] height:86 y:y];

    y = [self addSection:@"PLAYTIME & AUTO" y:y];
    y = [self addToggle:@"Playtime boost" value:c.playtimeBoostOn setter:^(BOOL on) { c.playtimeBoostOn = on; } y:y];
    y = [self addSlider:@"Playtime ×" min:1 max:10 value:c.playtimeMult step:1 setter:^(double v) { c.playtimeMult = v; } y:y];
    y = [self addToggle:@"Auto-kill tower" value:c.autoKillTower setter:^(BOOL on) { c.autoKillTower = on; } y:y];
    y = [self addSlider:@"Auto-kill sau (giây)" min:1 max:60 value:(c.autoKillDelayTicks / 10.0) step:1
                 setter:^(double v) { c.autoKillDelayTicks = (NSInteger)v * 10; } y:y];
    y = [self addToggle:@"Auto heal quân" value:c.autoHealAllies setter:^(BOOL on) { c.autoHealAllies = on; } y:y];

    y = [self addSection:@"BƠM NGAY" y:y];
    y = [self addButtonRow:@[@"Bơm vàng", @"Đọc bonus", @"Đọc earned"]
                     colors:@[[UIColor colorWithRed:0.24 green:0.30 blue:0.62 alpha:1.0],
                              [UIColor darkGrayColor], [UIColor darkGrayColor]]
                    actions:@[^{
                                 NSString *msg = [[DS3Exploits shared] injectGoldNow:[DS3Config shared].goldTarget];
                                 CW3LogInfo(@"DS3", @"%@", msg);
                               },
                              ^{ CW3LogInfo(@"DS3", @"bonus=%lld", (long long)[[CW3Hooks shared] ds3ReadAdventureBonus]); },
                              ^{ CW3LogInfo(@"DS3", @"earned=%lld", (long long)[[CW3Hooks shared] ds3ReadAdventureEarned]); }]
                          y:y];
    return y;
}

- (CGFloat)buildDropsTab:(CGFloat)y {
    DS3Config *c = [DS3Config shared];
    y = [self addSection:@"DROP / CRYSTAL (Mode 23 & 33)" y:y];
    y = [self addNote:@"Mode 23: slot 0..3 (slot 1 = crystal xanh). Mode 33: slot 0,2,3,4 (slot 4 = mảnh Gunner). Crystal tím server-side, không bơm được." y:y];
    y = [self addToggle:@"Bật override drop" value:c.dropOverrideOn setter:^(BOOL on) { c.dropOverrideOn = on; } y:y];

    y = [self addSection:@"SLOT 0 — GOLD BOX (×100)" y:y];
    y = [self addToggle:@"Bật slot 0" value:c.slotGoldBox setter:^(BOOL on) { c.slotGoldBox = on; } y:y];
    y = [self addSlider:@"Số lượng slot 0" min:0 max:500 value:(double)c.dropAmount0 step:1 setter:^(double v) { c.dropAmount0 = (NSInteger)v; } y:y];

    y = [self addSection:@"SLOT 1 — CRYSTAL (Mode 23)" y:y];
    y = [self addToggle:@"Bật slot 1" value:c.slotCrystal setter:^(BOOL on) { c.slotCrystal = on; } y:y];
    y = [self addSlider:@"Số lượng slot 1" min:0 max:500 value:(double)c.dropAmount1 step:1 setter:^(double v) { c.dropAmount1 = (NSInteger)v; } y:y];

    y = [self addSection:@"SLOT 2 — DROP #3" y:y];
    y = [self addToggle:@"Bật slot 2" value:c.slotDrop3 setter:^(BOOL on) { c.slotDrop3 = on; } y:y];
    y = [self addSlider:@"Số lượng slot 2" min:0 max:500 value:(double)c.dropAmount2 step:1 setter:^(double v) { c.dropAmount2 = (NSInteger)v; } y:y];

    y = [self addSection:@"SLOT 3 — DROP #4" y:y];
    y = [self addToggle:@"Bật slot 3" value:c.slotDrop4 setter:^(BOOL on) { c.slotDrop4 = on; } y:y];
    y = [self addSlider:@"Số lượng slot 3" min:0 max:500 value:(double)c.dropAmount3 step:1 setter:^(double v) { c.dropAmount3 = (NSInteger)v; } y:y];

    y = [self addSection:@"SLOT 4 — MẢNH GUNNER (Mode 33)" y:y];
    y = [self addToggle:@"Bật slot 4" value:c.slotGunnerPiece setter:^(BOOL on) { c.slotGunnerPiece = on; } y:y];
    y = [self addSlider:@"Số lượng slot 4" min:0 max:500 value:(double)c.dropAmount4 step:1 setter:^(double v) { c.dropAmount4 = (NSInteger)v; } y:y];

    y = [self addButton:@"Bơm loot ngay (trận này)" color:[UIColor colorWithRed:0.30 green:0.20 blue:0.55 alpha:1.0]
                 action:^{
        NSString *msg = [[DS3Exploits shared] injectDropsNow];
        CW3LogInfo(@"DS3", @"%@", msg);
    } y:y];
    return y;
}

- (CGFloat)buildCombatTab:(CGFloat)y {
    CW3Config *c = [CW3Config shared];
    y = [self addSection:@"COMBAT" y:y];
    y = [self addSlider:@"Damage Mult" min:1 max:100 value:c.damageMultiplier step:0.5 setter:^(double v) { c.damageMultiplier = (float)v; } y:y];
    y = [self addSlider:@"Ally HP Mult" min:1 max:500 value:c.hpMultiplier step:1 setter:^(double v) { c.hpMultiplier = (float)v; } y:y];
    y = [self addSlider:@"Attack Speed" min:1 max:50 value:c.attackSpeedMult step:0.5 setter:^(double v) { c.attackSpeedMult = (float)v; } y:y];
    y = [self addSlider:@"Move Speed" min:1 max:5 value:c.moveSpeedMult step:0.1 setter:^(double v) { c.moveSpeedMult = (float)v; } y:y];
    y = [self addToggle:@"Kill Aura" value:c.killAura setter:^(BOOL on) { c.killAura = on; } y:y];
    y = [self addToggle:@"1-Hit Kill" value:c.oneHitKill setter:^(BOOL on) { c.oneHitKill = on; } y:y];
    y = [self addToggle:@"God Mode" value:c.towerGodMode setter:^(BOOL on) { c.towerGodMode = on; } y:y];
    y = [self addToggle:@"Enemy 1 DMG" value:c.enemyZeroAtk setter:^(BOOL on) { c.enemyZeroAtk = on; } y:y];
    y = [self addToggle:@"Freeze quái" value:c.enemyFreeze setter:^(BOOL on) { c.enemyFreeze = on; } y:y];
    y = [self addToggle:@"Xoá đạn quái" value:c.deleteEnemyProj setter:^(BOOL on) { c.deleteEnemyProj = on; } y:y];
    y = [self addToggle:@"Anti Freeze (miễn CC)" value:c.antiFreeze setter:^(BOOL on) { c.antiFreeze = on; } y:y];
    y = [self addToggle:@"Always Unit Ult" value:c.alwaysUnitUlt setter:^(BOOL on) { c.alwaysUnitUlt = on; } y:y];
    y = [self addToggle:@"Mega Knockback" value:c.megaKnockback setter:^(BOOL on) { c.megaKnockback = on; } y:y];
    y = [self addToggle:@"Super Armor" value:c.superArmor setter:^(BOOL on) { c.superArmor = on; } y:y];
    y = [self addToggle:@"No Cooldown (Hero/Gunner)" value:c.noCooldown setter:^(BOOL on) { c.noCooldown = on; } y:y];
    y = [self addToggle:@"Auto Cast Skills" value:c.autoCastSkills setter:^(BOOL on) { c.autoCastSkills = on; } y:y];
    return y;
}

- (CGFloat)buildTurretTab:(CGFloat)y {
    CW3Config *c = [CW3Config shared];
    y = [self addSection:@"TURRET & STORM" y:y];
    y = [self addSlider:@"Turret DMG Mult" min:1 max:50 value:c.turretDmgMult step:0.5 setter:^(double v) { c.turretDmgMult = (float)v; } y:y];
    y = [self addToggle:@"Turret Auto Aim" value:c.turretAutoAim setter:^(BOOL on) { c.turretAutoAim = on; } y:y];
    y = [self addToggle:@"Turret Auto Fire" value:c.turretAutoFire setter:^(BOOL on) { c.turretAutoFire = on; } y:y];
    y = [self addToggle:@"Turret Rapid Fire" value:c.turretRapidFire setter:^(BOOL on) { c.turretRapidFire = on; } y:y];
    y = [self addToggle:@"Turret Multi-Shot" value:c.turretMultiShot setter:^(BOOL on) { c.turretMultiShot = on; } y:y];
    y = [self addToggle:@"Infinite Arrows" value:c.infiniteArrows setter:^(BOOL on) { c.infiniteArrows = on; } y:y];
    y = [self addToggle:@"Tắt turret quái" value:c.disableEnemyTurret setter:^(BOOL on) { c.disableEnemyTurret = on; } y:y];
    y = [self addToggle:@"Storm vĩnh viễn" value:c.permSpecStorm setter:^(BOOL on) { c.permSpecStorm = on; } y:y];
    y = [self addButtonRow:@[@"Meteor", @"Lightning+Ice", @"Apocalypse"]
                     colors:@[[UIColor brownColor], [UIColor colorWithRed:0.20 green:0.32 blue:0.55 alpha:1.0], [UIColor purpleColor]]
                    actions:@[^{ [[DS3Exploits shared] stormPreset:0]; },
                              ^{ [[DS3Exploits shared] stormPreset:1]; },
                              ^{ [[DS3Exploits shared] stormPreset:2]; }]
                          y:y];
    return y;
}

- (CGFloat)buildArmyTab:(CGFloat)y {
    CW3Config *c = [CW3Config shared];
    y = [self addSection:@"MANA & SPAWN" y:y];
    y = [self addToggle:@"Free Mana Spawn" value:c.freeManaSpawn setter:^(BOOL on) { c.freeManaSpawn = on; } y:y];
    y = [self addToggle:@"Zero Mana Cost" value:c.zeroManaCost setter:^(BOOL on) { c.zeroManaCost = on; } y:y];
    y = [self addToggle:@"Khoá mana quái" value:c.lockEnemyMana setter:^(BOOL on) { c.lockEnemyMana = on; } y:y];
    y = [self addToggle:@"No Unit Cooldown" value:c.noUnitCooldown setter:^(BOOL on) { c.noUnitCooldown = on; } y:y];
    y = [self addToggle:@"Double Spawn (x2)" value:c.doubleSpawn setter:^(BOOL on) { c.doubleSpawn = on; } y:y];
    y = [self addToggle:@"Spawn Shield" value:c.spawnShield setter:^(BOOL on) { c.spawnShield = on; } y:y];
    y = [self addToggle:@"Bỏ giới hạn 200 quân" value:c.noUnitLimit setter:^(BOOL on) { c.noUnitLimit = on; } y:y];
    y = [self addToggle:@"Auto Spam quân" value:c.autoSpamUnits setter:^(BOOL on) { c.autoSpamUnits = on; } y:y];
    y = [self addToggle:@"Full Aura" value:c.allCombatAuras setter:^(BOOL on) { c.allCombatAuras = on; } y:y];
    y = [self addToggle:@"Enemy Curse Aura" value:c.enemyCurseAura setter:^(BOOL on) { c.enemyCurseAura = on; } y:y];
    y = [self addToggle:@"Seal Enemy Spawn" value:c.sealEnemySpawn setter:^(BOOL on) { c.sealEnemySpawn = on; } y:y];
    y = [self addToggle:@"Perm Skill Buffs" value:c.permSkillBuffs setter:^(BOOL on) { c.permSkillBuffs = on; } y:y];

    y = [self addSection:@"DECK & 7★" y:y];
    y = [self addToggle:@"Max Level (30)" value:c.unitMaxLevel setter:^(BOOL on) { c.unitMaxLevel = on; } y:y];
    y = [self addToggle:@"Max Enchant (+20)" value:c.unitMaxEnchant setter:^(BOOL on) { c.unitMaxEnchant = on; } y:y];
    y = [self addToggle:@"Max Giant (Tier 5)" value:c.unitMaxGiant setter:^(BOOL on) { c.unitMaxGiant = on; } y:y];
    y = [self addToggle:@"Max Pet" value:c.unitMaxPet setter:^(BOOL on) { c.unitMaxPet = on; } y:y];
    y = [self addToggle:@"Swap 7★ Unit" value:c.swap7StarUnit setter:^(BOOL on) { c.swap7StarUnit = on; } y:y];
    y = [self addButtonRow:@[@"7★ trước", @"7★ sau"]
                     colors:@[[UIColor darkGrayColor], [UIColor darkGrayColor]]
                    actions:@[^{ [[DS3Exploits shared] step7Star:-1]; },
                              ^{ [[DS3Exploits shared] step7Star:1]; }]
                          y:y];
    y = [self addSection:@"SLOT DECK (0 = tất cả, 1..7)" y:y];
    y = [self addSlider:@"Slot áp buff/swap" min:0 max:7 value:(double)c.targetDeckSlot step:1
                 setter:^(double v) { c.targetDeckSlot = (NSInteger)v; } y:y];
    y = [self addButton:@"Heal toàn bộ quân" color:[UIColor colorWithRed:0.18 green:0.42 blue:0.30 alpha:1.0]
                 action:^{ [[DS3Exploits shared] healAllies]; } y:y];
    return y;
}

- (CGFloat)buildWorldTab:(CGFloat)y {
    CW3Config *c = [CW3Config shared];
    y = [self addSection:@"WORLD" y:y];
    y = [self addSlider:@"Game Speed" min:1 max:20 value:c.gameSpeed step:0.5 setter:^(double v) { c.gameSpeed = (float)v; } y:y];
    y = [self addSlider:@"Camera Zoom" min:0.6 max:1.6 value:c.cameraZoom step:0.1 setter:^(double v) { c.cameraZoom = (float)v; } y:y];
    y = [self addSlider:@"Ally Visual Scale" min:1 max:3 value:c.allyVisualScale step:0.1 setter:^(double v) { c.allyVisualScale = (float)v; } y:y];
    y = [self addToggle:@"Skip Animation" value:c.skipAnimation setter:^(BOOL on) { c.skipAnimation = on; } y:y];
    y = [self addToggle:@"Mini Enemies" value:c.miniEnemies setter:^(BOOL on) { c.miniEnemies = on; } y:y];
    y = [self addToggle:@"Auto Win Farm" value:c.autoWinFarm setter:^(BOOL on) { c.autoWinFarm = on; } y:y];
    y = [self addToggle:@"Verbose Net Log" value:c.verboseNetLog setter:^(BOOL on) { c.verboseNetLog = on; } y:y];
    y = [self addButtonRow:@[@"FPS 30", @"FPS 60", @"FPS 120"]
                     colors:@[[UIColor darkGrayColor], [UIColor darkGrayColor], [UIColor darkGrayColor]]
                    actions:@[^{ c.targetFps = 0; }, ^{ c.targetFps = 60; }, ^{ c.targetFps = 120; }]
                          y:y];
    y = [self addButton:@"Reset camera zoom" color:[UIColor darkGrayColor]
                 action:^{ [[DS3Exploits shared] resetCameraZoom]; } y:y];
    return y;
}

- (CGFloat)buildBattleTab:(CGFloat)y {
    DS3Config *c = [DS3Config shared];
    __weak typeof(self) weakSelf = self;

    y = [self addSection:@"BATTLE — live actions" y:y];
    _liveLabel = [[UILabel alloc] initWithFrame:CGRectMake(2, y, _content.bounds.size.width - 4, 16)];
    _liveLabel.font = [UIFont systemFontOfSize:10.0];
    _liveLabel.textColor = [UIColor colorWithWhite:0.62 alpha:1.0];
    [_content addSubview:_liveLabel];
    y += 22;

    y = [self addButtonRow:@[@"Instant Win", @"Heal", @"Push"]
                     colors:@[[UIColor colorWithRed:0.52 green:0.20 blue:0.20 alpha:1.0],
                              [UIColor colorWithRed:0.18 green:0.42 blue:0.30 alpha:1.0],
                              [UIColor colorWithRed:0.24 green:0.30 blue:0.55 alpha:1.0]]
                    actions:@[^{ [[DS3Exploits shared] instantWin]; },
                              ^{ [[DS3Exploits shared] healAllies]; },
                              ^{ [[DS3Exploits shared] pushEnemiesBack]; }]
                          y:y];
    y = [self addButtonRow:@[@"Pull", @"7★ trước", @"7★ sau"]
                     colors:@[[UIColor colorWithRed:0.24 green:0.30 blue:0.55 alpha:1.0],
                              [UIColor darkGrayColor], [UIColor darkGrayColor]]
                    actions:@[^{ [[DS3Exploits shared] pullEnemiesFront]; },
                              ^{ [[DS3Exploits shared] step7Star:-1]; },
                              ^{ [[DS3Exploits shared] step7Star:1]; }]
                          y:y];

    y = [self addSection:@"SCORE — Mode 23 / 39 / 41" y:y];
    y = [self addToggle:@"Bật score" value:c.scoreOn setter:^(BOOL on) { c.scoreOn = on; } y:y];
    y = [self addSlider:@"Score (×10 triệu)" min:0 max:999 value:(c.scoreTarget / 10000000.0) step:1
                 setter:^(double v) { c.scoreTarget = (int64_t)v * 10000000LL; } y:y];
    y = [self addButtonRow:@[@"100M", @"1B", @"9.99B"]
                     colors:@[[UIColor darkGrayColor], [UIColor darkGrayColor], [UIColor darkGrayColor]]
                    actions:@[^{ c.scoreTarget = 100000000LL; [weakSelf rebuildTabContent]; },
                              ^{ c.scoreTarget = 1000000000LL; [weakSelf rebuildTabContent]; },
                              ^{ c.scoreTarget = 9990000000LL; [weakSelf rebuildTabContent]; }]
                          y:y];
    y = [self addButton:@"Áp score ngay" color:[UIColor colorWithRed:0.30 green:0.20 blue:0.55 alpha:1.0]
                 action:^{ [[DS3Exploits shared] applyScoreNow]; } y:y];

    y = [self addSection:@"GUNNER (Mode 33)" y:y];
    y = [self addToggle:@"Bật kill count" value:c.gunnerKillsOn setter:^(BOOL on) { c.gunnerKillsOn = on; } y:y];
    y = [self addSlider:@"Kill count" min:0 max:99999 value:(double)c.gunnerKills step:1
                 setter:^(double v) { c.gunnerKills = (NSInteger)v; } y:y];
    y = [self addButton:@"Áp kill count ngay" color:[UIColor darkGrayColor] action:^{ [[DS3Exploits shared] applyGunnerKillsNow]; } y:y];

    y = [self addSection:@"TOWER 132" y:y];
    y = [self addToggle:@"Bật floor" value:c.towerFloorOn setter:^(BOOL on) { c.towerFloorOn = on; } y:y];
    y = [self addSlider:@"Floor" min:0 max:100000 value:(double)c.towerFloor step:100
                 setter:^(double v) { c.towerFloor = (NSInteger)v; } y:y];
    y = [self addButton:@"Áp floor ngay" color:[UIColor darkGrayColor] action:^{ [[DS3Exploits shared] applyTowerFloorNow]; } y:y];

    y = [self addSection:@"THỬ NGHIỆM (rủi ro)" y:y];
    y = [self addToggle:@"cmd108 slot6 (GS+0x233154)" value:c.slot6On setter:^(BOOL on) { c.slot6On = on; } y:y];
    y = [self addSlider:@"slot6 value" min:0 max:64 value:(double)c.slot6Value step:1
                 setter:^(double v) { c.slot6Value = (NSInteger)v; } y:y];
    y = [self addToggle:@"cmd108 slot9 (GS+0x24479C)" value:c.slot9On setter:^(BOOL on) { c.slot9On = on; } y:y];
    y = [self addSlider:@"slot9 value" min:0 max:64 value:(double)c.slot9Value step:1
                 setter:^(double v) { c.slot9Value = (NSInteger)v; } y:y];
    y = [self addToggle:@"Raid record stg_seq (cmd 222)" value:c.raidSeqOn setter:^(BOOL on) { c.raidSeqOn = on; } y:y];
    y = [self addSlider:@"Raid seq (×1 triệu)" min:0 max:9999 value:(c.raidSeqValue / 1000000.0) step:1
                 setter:^(double v) { c.raidSeqValue = (int64_t)v * 1000000LL; } y:y];
    y = [self addButton:@"Áp raid seq ngay" color:[UIColor colorWithRed:0.35 green:0.20 blue:0.20 alpha:1.0]
                 action:^{ [[DS3Exploits shared] applyRaidSeqNow]; } y:y];
    y = [self addNote:@"Các mục trên ghi thẳng vào bộ nhớ trận đang mở, chưa xác minh server chấp nhận. Bật cái nào chịu rủi ro mất reward trận đó." y:y];
    return y;
}

- (CGFloat)buildNetTab:(CGFloat)y {
    DS3Config *c = [DS3Config shared];
    __weak typeof(self) weakSelf = self;

    y = [self addSection:@"NET / SERVER LOG (live)" y:y];
    y = [self addToggle:@"Bắt log server (ring)" value:c.netRingOn setter:^(BOOL on) { c.netRingOn = on; } y:y];
    y = [self addToggle:@"Log money Δ" value:c.logMoneyDelta setter:^(BOOL on) { c.logMoneyDelta = on; } y:y];
    y = [self addToggle:@"Auto-copy [NET][SVR] sau trận" value:c.autoCopySvr setter:^(BOOL on) { c.autoCopySvr = on; } y:y];

    _netView = [[UITextView alloc] initWithFrame:CGRectMake(2, y, _content.bounds.size.width - 4, 220)];
    _netView.editable = NO;
    _netView.backgroundColor = [UIColor colorWithWhite:0.0 alpha:0.45];
    _netView.textColor = [UIColor colorWithRed:0.65 green:0.90 blue:0.70 alpha:1.0];
    UIFont *mono = [UIFont fontWithName:@"Menlo" size:9.0];
    _netView.font = mono ?: [UIFont systemFontOfSize:9.0];
    _netView.layer.cornerRadius = 8;
    _netView.text = [[[DS3Exploits shared] netLines] componentsJoinedByString:@"\n"];
    [_content addSubview:_netView];
    y += 228;

    y = [self addSection:@"PACKET / BURST (thử nghiệm)" y:y];
    y = [self addTextBlock:[[DS3Exploits shared] capturedPacketHex] height:44 y:y];
    y = [self addToggle:@"Burst replay sau trận" value:c.burstOn setter:^(BOOL on) { c.burstOn = on; } y:y];
    y = [self addSlider:@"Số lần replay" min:1 max:10 value:(double)c.burstCount step:1
                 setter:^(double v) { c.burstCount = (NSInteger)v; } y:y];
    y = [self addSlider:@"Giãn cách (ms)" min:300 max:5000 value:(double)c.burstIntervalMs step:100
                 setter:^(double v) { c.burstIntervalMs = (NSInteger)v; } y:y];
    y = [self addButtonRow:@[@"Replay 1 lần", @"Refresh", @"Clear"]
                     colors:@[[UIColor colorWithRed:0.40 green:0.20 blue:0.20 alpha:1.0],
                              [UIColor darkGrayColor], [UIColor darkGrayColor]]
                    actions:@[^{ [[DS3Exploits shared] replayCapturedPacket]; },
                              ^{ [weakSelf refreshIfVisible]; },
                              ^{ [[DS3Exploits shared] clearNetLines]; }]
                          y:y];

    y = [self addSection:@"CONFIG" y:y];
    y = [self addButtonRow:@[@"Export", @"Import", @"Copy NET"]
                     colors:@[[UIColor colorWithRed:0.24 green:0.30 blue:0.62 alpha:1.0],
                              [UIColor colorWithRed:0.24 green:0.30 blue:0.62 alpha:1.0],
                              [UIColor darkGrayColor]]
                    actions:@[^{ [UIPasteboard generalPasteboard].string = [[DS3Config shared] exportJSON]; },
                              ^{
                                  NSString *clip = [UIPasteboard generalPasteboard].string;
                                  BOOL ok = [[DS3Config shared] importJSON:clip ?: @""];
                                  CW3LogInfo(@"DS3", @"import=%@", ok ? @"OK" : @"FAIL");
                                  [weakSelf rebuildTabContent];
                              },
                              ^{ [UIPasteboard generalPasteboard].string = [[[DS3Exploits shared] netLines] componentsJoinedByString:@"\n"]; }]
                          y:y];
    return y;
}

@end
