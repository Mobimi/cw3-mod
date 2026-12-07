#import "CW3MenuUI.h"
#import "CW3Config.h"
#import "CW3Hooks.h"
#import "CW3QoL.h"
#import "CW3Logger.h"

@interface CW3MenuUI ()
@property (nonatomic, weak) UIWindow *hostWindow;
@property (nonatomic, strong) UIButton *floatingPill;
@property (nonatomic, strong) UIView *panelView;
@property (nonatomic, strong) UISegmentedControl *tabControl;
@property (nonatomic, strong) UIScrollView *contentScroll;
@property (nonatomic, strong) UILabel *qolStatusLabel;
@property (nonatomic, strong) UITextView *debugTextView;
@property (nonatomic, strong) NSTimer *debugTimer;
@end

@implementation CW3MenuUI

+ (instancetype)shared {
    static CW3MenuUI *inst = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        inst = [[CW3MenuUI alloc] init];
    });
    return inst;
}

- (void)attachToWindow:(UIWindow *)window {
    if (!window || self.floatingPill) return;
    self.hostWindow = window;

    // 1. Draggable floating pill button
    UIButton *pill = [UIButton buttonWithType:UIButtonTypeCustom];
    pill.frame = CGRectMake(16, 48, 56, 30);
    pill.backgroundColor = [[UIColor colorWithRed:0.09 green:0.11 blue:0.16 alpha:0.92] colorWithAlphaComponent:0.92];
    pill.layer.cornerRadius = 15;
    pill.layer.borderWidth = 1.2;
    pill.layer.borderColor = [UIColor colorWithRed:0.25 green:0.75 blue:0.98 alpha:0.9].CGColor;
    [pill setTitle:@"CW3" forState:UIControlStateNormal];
    [pill setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    pill.titleLabel.font = [UIFont boldSystemFontOfSize:12];
    [pill addTarget:self action:@selector(toggleMenu) forControlEvents:UIControlEventTouchUpInside];

    UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(handlePillPan:)];
    [pill addGestureRecognizer:pan];
    [window addSubview:pill];
    self.floatingPill = pill;

    // 2. Main overlay panel
    CGSize scr = window.bounds.size;
    CGFloat pw = MIN(360.0, scr.width - 28.0);
    CGFloat ph = MIN(320.0, scr.height - 44.0);
    UIView *panel = [[UIView alloc] initWithFrame:CGRectMake((scr.width - pw) * 0.5, (scr.height - ph) * 0.5, pw, ph)];
    panel.backgroundColor = [UIColor colorWithRed:0.07 green:0.08 blue:0.12 alpha:0.95];
    panel.layer.cornerRadius = 14;
    panel.layer.borderWidth = 1.0;
    panel.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.15].CGColor;
    panel.hidden = YES;

    // Header
    UILabel *title = [[UILabel alloc] initWithFrame:CGRectMake(12, 8, pw - 56, 24)];
    title.text = @"CW3Client v2.0 MAX";
    title.textColor = [UIColor whiteColor];
    title.font = [UIFont boldSystemFontOfSize:14];
    [panel addSubview:title];

    UIButton *closeBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    closeBtn.frame = CGRectMake(pw - 36, 6, 28, 28);
    [closeBtn setTitle:@"✕" forState:UIControlStateNormal];
    [closeBtn setTitleColor:[UIColor lightGrayColor] forState:UIControlStateNormal];
    [closeBtn addTarget:self action:@selector(toggleMenu) forControlEvents:UIControlEventTouchUpInside];
    [panel addSubview:closeBtn];

    // Tabs: Combat / Army / World / Debug
    UISegmentedControl *tabs = [[UISegmentedControl alloc] initWithItems:@[@"Combat", @"Army", @"World", @"Debug"]];
    tabs.frame = CGRectMake(10, 36, pw - 20, 28);
    tabs.selectedSegmentIndex = 0;
    [tabs addTarget:self action:@selector(rebuildTabContent) forControlEvents:UIControlEventValueChanged];
    [panel addSubview:tabs];
    self.tabControl = tabs;

    // Content scroll view
    UIScrollView *scroll = [[UIScrollView alloc] initWithFrame:CGRectMake(10, 70, pw - 20, ph - 78)];
    scroll.showsVerticalScrollIndicator = YES;
    [panel addSubview:scroll];
    self.contentScroll = scroll;

    [window addSubview:panel];
    self.panelView = panel;

    [self rebuildTabContent];
    CW3LogInfo(@"UI", @"Floating menu attached to window %.0fx%.0f", scr.width, scr.height);
}

- (void)handlePillPan:(UIPanGestureRecognizer *)gr {
    UIView *v = gr.view;
    CGPoint t = [gr translationInView:v.superview];
    v.center = CGPointMake(v.center.x + t.x, v.center.y + t.y);
    [gr setTranslation:CGPointZero inView:v.superview];
}

- (void)toggleMenu {
    self.panelView.hidden = !self.panelView.hidden;
    [self.hostWindow bringSubviewToFront:self.panelView];
    [self.hostWindow bringSubviewToFront:self.floatingPill];

    if (!self.panelView.hidden) {
        [self rebuildTabContent];
    } else {
        [self.debugTimer invalidate];
        self.debugTimer = nil;
    }
}

#pragma mark - Tab Builders

- (void)rebuildTabContent {
    [self.debugTimer invalidate];
    self.debugTimer = nil;
    for (UIView *sub in self.contentScroll.subviews) [sub removeFromSuperview];

    NSInteger idx = self.tabControl.selectedSegmentIndex;
    if (idx == 0) [self buildCombatTab];
    else if (idx == 1) [self buildArmyTab];
    else if (idx == 2) [self buildWorldTab];
    else [self buildDebugTab];
}

- (CGFloat)addToggle:(NSString *)title initial:(BOOL)val y:(CGFloat)y tag:(NSInteger)tag {
    CGFloat w = self.contentScroll.bounds.size.width;
    UILabel *lbl = [[UILabel alloc] initWithFrame:CGRectMake(4, y + 4, w - 64, 24)];
    lbl.text = title;
    lbl.textColor = [UIColor colorWithWhite:0.92 alpha:1.0];
    lbl.font = [UIFont systemFontOfSize:13];
    [self.contentScroll addSubview:lbl];

    UISwitch *sw = [[UISwitch alloc] initWithFrame:CGRectMake(w - 54, y, 50, 30)];
    sw.on = val;
    sw.tag = tag;
    sw.transform = CGAffineTransformMakeScale(0.8, 0.8);
    [sw addTarget:self action:@selector(onToggleChanged:) forControlEvents:UIControlEventValueChanged];
    [self.contentScroll addSubview:sw];
    return y + 34;
}

- (CGFloat)addSlider:(NSString *)title min:(float)mn max:(float)mx val:(float)val y:(CGFloat)y tag:(NSInteger)tag {
    CGFloat w = self.contentScroll.bounds.size.width;
    UILabel *lbl = [[UILabel alloc] initWithFrame:CGRectMake(4, y, w - 8, 18)];
    lbl.text = [NSString stringWithFormat:@"%@: %.1fx", title, val];
    lbl.textColor = [UIColor colorWithRed:0.65 green:0.86 blue:1.0 alpha:1.0];
    lbl.font = [UIFont systemFontOfSize:12];
    lbl.tag = tag + 1000;
    [self.contentScroll addSubview:lbl];

    UISlider *sl = [[UISlider alloc] initWithFrame:CGRectMake(4, y + 18, w - 8, 24)];
    sl.minimumValue = mn;
    sl.maximumValue = mx;
    sl.value = val;
    sl.tag = tag;
    [sl addTarget:self action:@selector(onSliderChanged:) forControlEvents:UIControlEventValueChanged];
    [self.contentScroll addSubview:sl];
    return y + 46;
}

- (UIButton *)makeButton:(NSString *)title frame:(CGRect)frame bg:(UIColor *)bg action:(SEL)sel {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
    b.frame = frame;
    b.backgroundColor = bg;
    b.layer.cornerRadius = 8;
    [b setTitle:title forState:UIControlStateNormal];
    [b setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    b.titleLabel.font = [UIFont boldSystemFontOfSize:12];
    [b addTarget:self action:sel forControlEvents:UIControlEventTouchUpInside];
    return b;
}

- (void)buildCombatTab {
    CW3Config *c = [CW3Config shared];
    CGFloat w = self.contentScroll.bounds.size.width;
    CGFloat halfW = (w - 12) * 0.5;
    CGFloat y = 4;

    // Quick 1-tap battle actions
    UIColor *red    = [UIColor colorWithRed:0.78 green:0.18 blue:0.22 alpha:1.0];
    UIColor *orange = [UIColor colorWithRed:0.80 green:0.42 blue:0.10 alpha:1.0];
    UIColor *purple = [UIColor colorWithRed:0.52 green:0.22 blue:0.78 alpha:1.0];
    [self.contentScroll addSubview:[self makeButton:@"Instant Win (Phá Trụ)" frame:CGRectMake(4, y, halfW, 30) bg:red action:@selector(onInstantWin)]];
    [self.contentScroll addSubview:[self makeButton:@"Đẩy Lùi Quái" frame:CGRectMake(8 + halfW, y, halfW, 30) bg:orange action:@selector(onPushbackEnemies)]];
    y += 35;
    [self.contentScroll addSubview:[self makeButton:@"Gọi Bão Thiên Thạch (Meteor Storm)" frame:CGRectMake(4, y, w - 8, 30) bg:purple action:@selector(onMeteorStorm)]];
    y += 36;

    y = [self addSlider:@"Damage Mult"     min:1.0f max:100.0f val:c.damageMultiplier y:y tag:2];
    y = [self addSlider:@"Ally HP Mult"    min:1.0f max:50.0f  val:c.hpMultiplier     y:y tag:3];
    y = [self addSlider:@"Move Speed Mult" min:1.0f max:5.0f   val:c.moveSpeedMult    y:y tag:4];
    y = [self addSlider:@"Attack Speed (Unit+Gun)" min:1.0f max:5.0f val:c.attackSpeedMult y:y tag:7];
    y = [self addToggle:@"Kill Aura (Quái tự chết)"   initial:c.killAura        y:y tag:34];
    y = [self addToggle:@"1-Hit Kill (Enemy HP = 1)"  initial:c.oneHitKill      y:y tag:21];
    y = [self addToggle:@"Tower / Ally God Mode"      initial:c.towerGodMode    y:y tag:11];
    y = [self addToggle:@"Enemy 1 DMG (Quái yếu xìu)" initial:c.enemyZeroAtk    y:y tag:22];
    y = [self addToggle:@"Enemy Freeze (Đóng băng)"   initial:c.enemyFreeze     y:y tag:23];
    y = [self addToggle:@"Xóa Đạn / AoE Quái"         initial:c.deleteEnemyProj y:y tag:24];
    y = [self addToggle:@"Miễn Nhiễm Đóng Băng"       initial:c.antiFreeze      y:y tag:25];
    y = [self addToggle:@"No Cooldown (Skill/Gunner)" initial:c.noCooldown      y:y tag:12];
    y = [self addToggle:@"Gunner Overdrive"           initial:c.gunnerOverdrive y:y tag:13];
    y = [self addToggle:@"Infinite Gunner Arrows"     initial:c.infiniteArrows  y:y tag:27];
    self.contentScroll.contentSize = CGSizeMake(w, y + 10);
}

- (void)buildArmyTab {
    CW3Config *c = [CW3Config shared];
    CGFloat w = self.contentScroll.bounds.size.width;
    CGFloat y = 4;

    y = [self addToggle:@"Instant Full Mana (100%)"   initial:c.freeManaSpawn   y:y tag:14];
    y = [self addToggle:@"Lock Enemy Mana = 0"        initial:c.lockEnemyMana   y:y tag:26];
    y = [self addToggle:@"No Cooldown Unit (Spam)"    initial:c.noUnitCooldown  y:y tag:15];
    y = [self addToggle:@"Không Giới Hạn Quân (200+)" initial:c.noUnitLimit     y:y tag:28];
    y = [self addToggle:@"Auto-Spam Units (Tự thả)"   initial:c.autoSpamUnits   y:y tag:29];
    y = [self addToggle:@"Auto-Cast Skills (Tự tung)" initial:c.autoCastSkills  y:y tag:30];
    y = [self addToggle:@"Full Buff Chủ Động (9 Buff)" initial:c.permSkillBuffs y:y tag:31];
    y = [self addToggle:@"Bão Skill Vĩnh Viễn"        initial:c.permSpecStorm   y:y tag:32];

    // Battle Deck Slot selector + Unit Buffs
    UILabel *slotHdr = [[UILabel alloc] initWithFrame:CGRectMake(4, y + 4, w - 8, 18)];
    slotHdr.text = @"Chọn ô đội hình (Buff + Auto-Spam):";
    slotHdr.textColor = [UIColor colorWithRed:0.98 green:0.82 blue:0.42 alpha:1.0];
    slotHdr.font = [UIFont boldSystemFontOfSize:12];
    [self.contentScroll addSubview:slotHdr];
    y += 24;

    UISegmentedControl *slotSeg = [[UISegmentedControl alloc] initWithItems:@[@"All", @"1", @"2", @"3", @"4", @"5", @"6", @"7"]];
    slotSeg.frame = CGRectMake(4, y, w - 8, 26);
    slotSeg.selectedSegmentIndex = (c.targetDeckSlot >= 0 && c.targetDeckSlot <= 7) ? c.targetDeckSlot : 0;
    [slotSeg addTarget:self action:@selector(onDeckSlotChanged:) forControlEvents:UIControlEventValueChanged];
    [self.contentScroll addSubview:slotSeg];
    y += 32;

    y = [self addToggle:@"Unit Max Level (Lv30)"      initial:c.unitMaxLevel    y:y tag:16];
    y = [self addToggle:@"Unit Max Enchant (+20)"     initial:c.unitMaxEnchant  y:y tag:17];
    y = [self addToggle:@"Unit Giant Max"             initial:c.unitMaxGiant    y:y tag:18];
    y = [self addToggle:@"Unit Pet Max (trong trận)"  initial:c.unitMaxPet      y:y tag:19];
    self.contentScroll.contentSize = CGSizeMake(w, y + 10);
}

- (void)buildWorldTab {
    CW3Config *c = [CW3Config shared];
    CGFloat w = self.contentScroll.bounds.size.width;
    CGFloat y = 4;

    y = [self addSlider:@"Game Speed"        min:1.0f max:5.0f val:c.gameSpeed       y:y tag:1];
    y = [self addSlider:@"Camera Zoom"       min:0.6f max:1.6f val:c.cameraZoom      y:y tag:5];
    y = [self addSlider:@"Ally Giant Scale"  min:1.0f max:3.0f val:c.allyVisualScale y:y tag:6];
    y = [self addToggle:@"Skip Animation (2x Anim)"   initial:c.skipAnimation y:y tag:10];
    y = [self addToggle:@"Mini Enemies (Quái tí hon)" initial:c.miniEnemies   y:y tag:33];

    UIColor *teal  = [UIColor colorWithRed:0.10 green:0.55 blue:0.58 alpha:1.0];
    UIColor *blue  = [UIColor colorWithRed:0.15 green:0.45 blue:0.80 alpha:1.0];
    UIColor *amber = [UIColor colorWithRed:0.75 green:0.45 blue:0.12 alpha:1.0];
    UIColor *red   = [UIColor colorWithRed:0.72 green:0.20 blue:0.22 alpha:1.0];

    [self.contentScroll addSubview:[self makeButton:@"Reset Camera Zoom (1.0x)" frame:CGRectMake(4, y + 2, w - 8, 30) bg:teal action:@selector(onResetCameraZoom)]];
    y += 38;

    UILabel *status = [[UILabel alloc] initWithFrame:CGRectMake(4, y, w - 8, 30)];
    status.numberOfLines = 2;
    status.textColor = [UIColor colorWithRed:0.55 green:0.95 blue:0.65 alpha:1.0];
    status.font = [UIFont systemFontOfSize:11];
    status.text = [NSString stringWithFormat:@"Locked Units: %lu | Locked Skills: %lu | Presets: %lu",
                   (unsigned long)c.lockedUnitIds.count,
                   (unsigned long)c.lockedSkillIds.count,
                   (unsigned long)c.teamPresets.count];
    [self.contentScroll addSubview:status];
    self.qolStatusLabel = status;
    y += 34;

    [self.contentScroll addSubview:[self makeButton:@"Nhận Mail + Daily Quest (1 chạm)" frame:CGRectMake(4, y, w - 8, 32) bg:blue action:@selector(onBatchClaim)]];
    y += 38;
    [self.contentScroll addSubview:[self makeButton:@"Multi-Sell (tự né Unit/Skill đã khóa)" frame:CGRectMake(4, y, w - 8, 32) bg:amber action:@selector(onMultiSellDemo)]];
    y += 38;
    [self.contentScroll addSubview:[self makeButton:@"Hủy hàng đợi đang chạy" frame:CGRectMake(4, y, w - 8, 30) bg:red action:@selector(onCancelQoL)]];
    y += 38;

    y = [self addToggle:@"Verbose Network Log (dò cmdId)" initial:c.verboseNetLog y:y tag:20];
    self.contentScroll.contentSize = CGSizeMake(w, y + 12);
}

- (void)buildDebugTab {
    CGFloat w = self.contentScroll.bounds.size.width;
    CGFloat h = self.contentScroll.bounds.size.height;
    CGFloat btnW = (w - 16) / 3.0;

    UIColor *teal = [UIColor colorWithRed:0.10 green:0.55 blue:0.58 alpha:1.0];
    UIColor *gray = [UIColor colorWithWhite:0.25 alpha:1.0];

    [self.contentScroll addSubview:[self makeButton:@"Copy Report" frame:CGRectMake(4, 4, btnW, 28) bg:teal action:@selector(onCopyReport)]];
    [self.contentScroll addSubview:[self makeButton:@"Save logs/"  frame:CGRectMake(8 + btnW, 4, btnW, 28) bg:teal action:@selector(onSaveReport)]];
    [self.contentScroll addSubview:[self makeButton:@"Clear View"  frame:CGRectMake(12 + btnW * 2, 4, btnW, 28) bg:gray action:@selector(onClearLogs)]];

    UITextView *tv = [[UITextView alloc] initWithFrame:CGRectMake(4, 38, w - 8, MAX((CGFloat)140.0, h - 42.0))];
    tv.backgroundColor = [UIColor colorWithWhite:0.04 alpha:1.0];
    tv.textColor = [UIColor colorWithRed:0.78 green:0.95 blue:0.82 alpha:1.0];
    tv.font = [UIFont fontWithName:@"Menlo" size:10] ?: [UIFont systemFontOfSize:10];
    tv.editable = NO;
    tv.layer.cornerRadius = 6;
    [self.contentScroll addSubview:tv];
    self.debugTextView = tv;
    self.contentScroll.contentSize = CGSizeMake(w, h);

    [self refreshDebugView];
    self.debugTimer = [NSTimer scheduledTimerWithTimeInterval:1.0
                                                       target:self
                                                     selector:@selector(refreshDebugView)
                                                     userInfo:nil
                                                      repeats:YES];
}

- (void)refreshDebugView {
    if (!self.debugTextView) return;
    CW3RuntimeSnapshot s = [[CW3Hooks shared] snapshot];
    NSDictionary *hooks = [[CW3Logger shared] hookStatuses];
    NSMutableString *txt = [NSMutableString string];

    [txt appendFormat:@"GameState*: 0x%lx | Scene: %d | Mode: %d\n",
        (unsigned long)s.gameStatePtr, s.sceneId, s.battleMode];
    [txt appendFormat:@"Entities: Ally=%d Enemy=%d | LastCmd: 0x%x | Ticks: %llu\n",
        s.activeAllies, s.activeEnemies, s.lastNetCmdId, (unsigned long long)s.tickCount];
    [txt appendFormat:@"Log dir: %@\n", [[CW3Logger shared] logsDirectoryPath]];
    [txt appendString:@"Hooks:"];
    for (NSString *k in [[hooks allKeys] sortedArrayUsingSelector:@selector(compare:)]) {
        BOOL ok = [hooks[k][@"ok"] boolValue];
        [txt appendFormat:@" [%@:%@]", k, ok ? @"OK" : @"FAIL"];
    }
    [txt appendString:@"\n----------------------------------------\n"];

    NSArray<NSString *> *lines = [[CW3Logger shared] recentLines];
    NSUInteger start = lines.count > 40 ? (lines.count - 40) : 0;
    for (NSUInteger i = start; i < lines.count; i++) {
        [txt appendFormat:@"%@\n", lines[i]];
    }
    self.debugTextView.text = txt;
}

#pragma mark - Actions

- (void)onToggleChanged:(UISwitch *)sw {
    CW3Config *c = [CW3Config shared];
    switch (sw.tag) {
        case 10: c.skipAnimation   = sw.on; break;
        case 11: c.towerGodMode    = sw.on; break;
        case 12: c.noCooldown      = sw.on; break;
        case 13: c.gunnerOverdrive = sw.on; break;
        case 14: c.freeManaSpawn   = sw.on; break;
        case 15: c.noUnitCooldown  = sw.on; break;
        case 16: c.unitMaxLevel    = sw.on; break;
        case 17: c.unitMaxEnchant  = sw.on; break;
        case 18: c.unitMaxGiant    = sw.on; break;
        case 19: c.unitMaxPet      = sw.on; break;
        case 20: c.verboseNetLog   = sw.on; break;
        case 21: c.oneHitKill      = sw.on; break;
        case 22: c.enemyZeroAtk    = sw.on; break;
        case 23: c.enemyFreeze     = sw.on; break;
        case 24: c.deleteEnemyProj = sw.on; break;
        case 25: c.antiFreeze      = sw.on; break;
        case 26: c.lockEnemyMana   = sw.on; break;
        case 27: c.infiniteArrows  = sw.on; break;
        case 28: c.noUnitLimit     = sw.on; break;
        case 29: c.autoSpamUnits   = sw.on; break;
        case 30: c.autoCastSkills  = sw.on; break;
        case 31: c.permSkillBuffs  = sw.on; break;
        case 32: c.permSpecStorm   = sw.on; break;
        case 33: c.miniEnemies     = sw.on; break;
        case 34: c.killAura        = sw.on; break;
    }
    [c save];
    CW3LogInfo(@"UI", @"Toggle tag=%ld -> %@", (long)sw.tag, sw.on ? @"ON" : @"OFF");
}

- (void)onDeckSlotChanged:(UISegmentedControl *)seg {
    CW3Config *c = [CW3Config shared];
    c.targetDeckSlot = seg.selectedSegmentIndex;
    [c save];
    CW3LogInfo(@"UI", @"Target deck slot -> %ld (0=All)", (long)c.targetDeckSlot);
}

- (void)onSliderChanged:(UISlider *)sl {
    CW3Config *c = [CW3Config shared];
    NSString *name = @"Val";
    switch (sl.tag) {
        case 1: c.gameSpeed = sl.value; name = @"Game Speed"; break;
        case 2: c.damageMultiplier = sl.value; name = @"Damage Mult"; break;
        case 3: c.hpMultiplier = sl.value; name = @"Ally HP Mult"; break;
        case 4: c.moveSpeedMult = sl.value; name = @"Move Speed Mult"; break;
        case 5: c.cameraZoom = sl.value; name = @"Camera Zoom"; break;
        case 6: c.allyVisualScale = sl.value; name = @"Ally Giant Scale"; break;
        case 7: c.attackSpeedMult = sl.value; name = @"Attack Speed (Unit+Gun)"; break;
    }
    UIView *v = [self.contentScroll viewWithTag:sl.tag + 1000];
    if ([v isKindOfClass:[UILabel class]]) {
        ((UILabel *)v).text = [NSString stringWithFormat:@"%@: %.1fx", name, sl.value];
    }
    [c save];
}

- (void)onInstantWin {
    [[CW3Hooks shared] instantWinBattle];
}

- (void)onPushbackEnemies {
    [[CW3Hooks shared] pushbackEnemies];
}

- (void)onMeteorStorm {
    [[CW3Hooks shared] triggerMeteorStorm];
}

- (void)onResetCameraZoom {
    [[CW3Hooks shared] resetCameraZoom];
    [self rebuildTabContent];
}

- (void)onBatchClaim {
    __weak CW3MenuUI *ws = self;
    [[CW3QoL shared] runBatchClaimMailAndQuests:^(NSInteger done, NSInteger total, NSString *statusText) {
        ws.qolStatusLabel.text = statusText;
    }];
}

- (void)onMultiSellDemo {
    CW3LogInfo(@"QOL", @"Multi-Sell requested (open inventory & check NET log for exact sell payload)");
    self.qolStatusLabel.text = @"Bật Verbose Net Log và bán thử 1 con để log payload, sau đó nối vào Multi-Sell.";
}

- (void)onCancelQoL {
    [[CW3QoL shared] cancelQueue];
}

- (void)onCopyReport {
    NSString *report = [[CW3Logger shared] buildDiagnosticReport];
    [UIPasteboard generalPasteboard].string = report;
    CW3LogInfo(@"DEBUG", @"Copied diagnostic report (%lu chars) to clipboard", (unsigned long)report.length);
    [self refreshDebugView];
}

- (void)onSaveReport {
    NSString *report = [[CW3Logger shared] buildDiagnosticReport];
    NSDateFormatter *fmt = [[NSDateFormatter alloc] init];
    fmt.dateFormat = @"yyyyMMdd_HHmmss";
    NSString *fn = [NSString stringWithFormat:@"report_%@.txt", [fmt stringFromDate:[NSDate date]]];
    NSString *path = [[[CW3Logger shared] logsDirectoryPath] stringByAppendingPathComponent:fn];
    NSError *err = nil;
    [report writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:&err];
    if (err) {
        CW3LogErr(@"DEBUG", @"Save report failed: %@", err.localizedDescription);
    } else {
        CW3LogInfo(@"DEBUG", @"Saved report to logs/%@", fn);
    }
    [self refreshDebugView];
}

- (void)onClearLogs {
    [[CW3Logger shared] clearMemoryBuffer];
    [self refreshDebugView];
}

@end
