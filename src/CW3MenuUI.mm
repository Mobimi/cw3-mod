#import "CW3MenuUI.h"
#import "CW3FluentUI.h"
#import "CW3Config.h"
#import "CW3Hooks.h"
#import "CW3Logger.h"
#import "CW3ModeNames.h"
#import "DS3Config.h"
#import "DS3Exploits.h"
#import "DS3Link.h"
#import "DS3Macro.h"
#include <math.h>

static NSString *const kPillPosXKey = @"cw3fluent_pill_x";
static NSString *const kPillPosYKey = @"cw3fluent_pill_y";

static CGRect CW3SafeBounds(UIWindow *window) {
    if (!window) return CGRectZero;
    UIEdgeInsets insets = window.safeAreaInsets;
    CGRect b = window.bounds;
    return CGRectMake(CGRectGetMinX(b) + insets.left,
                      CGRectGetMinY(b) + insets.top,
                      MAX(0.0, CGRectGetWidth(b) - insets.left - insets.right),
                      MAX(0.0, CGRectGetHeight(b) - insets.top - insets.bottom));
}

static CGPoint CW3ClampCenter(CGPoint c, CGSize size, CGRect bounds) {
    CGFloat hw = size.width * 0.5, hh = size.height * 0.5;
    CGFloat minX = CGRectGetMinX(bounds) + hw, maxX = CGRectGetMaxX(bounds) - hw;
    CGFloat minY = CGRectGetMinY(bounds) + hh, maxY = CGRectGetMaxY(bounds) - hh;
    c.x = (maxX < minX) ? CGRectGetMidX(bounds) : MIN(MAX(c.x, minX), maxX);
    c.y = (maxY < minY) ? CGRectGetMidY(bounds) : MIN(MAX(c.y, minY), maxY);
    return c;
}

@interface CW3MenuUI ()
@property (nonatomic, weak) UIWindow *hostWindow;
@property (nonatomic, strong) UIButton *floatingPill;
@property (nonatomic, strong) UIView *errorBadge;
@property (nonatomic, strong) UILabel *battleHud;
@property (nonatomic, strong) CW3FluentWindow *fluentWindow;
@property (nonatomic, strong) CW3FluentTheme *activeTheme;
@property (nonatomic, strong) NSTimer *refreshTimer;
@property (nonatomic, strong) NSTimer *saveTimer;
@property (nonatomic, assign) NSUInteger lastAckErrorCount;
@property (nonatomic, assign) double suppressToggleUntil;

// Dynamic live labels/consoles owned by the active tab (cleared on every rebuild)
@property (nonatomic, weak) UILabel *sevenStarLabel;
@property (nonatomic, weak) UILabel *liveTelemetryLabel;
@property (nonatomic, weak) UILabel *macroStatusLabel;
@property (nonatomic, weak) UILabel *walletStatusLabel;
@property (nonatomic, weak) UILabel *dailyStatusLabel;
@property (nonatomic, weak) UITextView *capsStatusView;
@property (nonatomic, weak) UILabel *linkStatusLabel;
@property (nonatomic, weak) UILabel *cmd122Label;
@property (nonatomic, weak) UITextView *netLogView;
@property (nonatomic, weak) UITextView *packetWireView;
@property (nonatomic, weak) UITextView *debugConsoleView;
@property (nonatomic, copy) NSString *lastNetLogText;
@property (nonatomic, copy) NSString *lastPacketText;
@property (nonatomic, copy) NSString *lastCmd122Text;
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
    [[DS3Exploits shared] start];

    CW3Config *c = [CW3Config shared];
    self.activeTheme = [CW3FluentTheme themeAtIndex:c.fluentThemeIndex];

    // 1. Single Fluent Floating Pill
    UIButton *pill = [UIButton buttonWithType:UIButtonTypeCustom];
    pill.frame = CGRectMake(16.0, 48.0, 68.0, 32.0);
    pill.layer.cornerRadius = 16.0;
    pill.layer.borderWidth = 1.2;
    pill.layer.shadowColor = [UIColor blackColor].CGColor;
    pill.layer.shadowOpacity = 0.45;
    pill.layer.shadowRadius = 7.0;
    pill.layer.shadowOffset = CGSizeMake(0, 2);
    [pill setTitle:@"CW3" forState:UIControlStateNormal];
    pill.titleLabel.font = [UIFont boldSystemFontOfSize:12.5];
    [pill addTarget:self action:@selector(toggleMenu) forControlEvents:UIControlEventTouchUpInside];

    UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(handlePillPan:)];
    pan.cancelsTouchesInView = NO;
    [pill addGestureRecognizer:pan];
    [window addSubview:pill];
    self.floatingPill = pill;

    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    CGRect safe = CW3SafeBounds(window);
    if ([ud objectForKey:kPillPosXKey] != nil) {
        CGPoint saved = CGPointMake([ud doubleForKey:kPillPosXKey], [ud doubleForKey:kPillPosYKey]);
        pill.center = CW3ClampCenter(saved, pill.bounds.size, safe);
    } else {
        pill.center = CW3ClampCenter(CGPointMake(CGRectGetMinX(safe) + 46.0, CGRectGetMinY(safe) + 34.0), pill.bounds.size, safe);
    }

    UIView *badge = [[UIView alloc] initWithFrame:CGRectMake(pill.bounds.size.width - 9.0, -2.0, 10.0, 10.0)];
    badge.backgroundColor = [UIColor colorWithRed:0.95 green:0.25 blue:0.28 alpha:1.0];
    badge.layer.cornerRadius = 5.0;
    badge.layer.borderWidth = 1.0;
    badge.layer.borderColor = [UIColor whiteColor].CGColor;
    badge.hidden = YES;
    badge.userInteractionEnabled = NO;
    [pill addSubview:badge];
    self.errorBadge = badge;
    self.lastAckErrorCount = [[CW3Logger shared] errorCount];

    // 2. Subtle bottom HUD strip shown only during active battle
    CGFloat hudW = MAX(180.0, CGRectGetWidth(safe) - 16.0);
    UILabel *hud = [[UILabel alloc] initWithFrame:CGRectMake(CGRectGetMinX(safe) + 8.0,
                                                             CGRectGetMaxY(safe) - 20.0,
                                                             hudW,
                                                             18.0)];
    hud.font = [UIFont boldSystemFontOfSize:10.0];
    hud.textAlignment = NSTextAlignmentLeft;
    hud.layer.cornerRadius = 5.0;
    hud.layer.masksToBounds = YES;
    hud.userInteractionEnabled = NO;
    hud.hidden = YES;
    [window addSubview:hud];
    self.battleHud = hud;

    [self applyPillAndHudTheme];

    // 3. Build unified 8-tab Fluent Window
    __weak typeof(self) weakSelf = self;
    NSArray<CW3FluentTabItem *> *tabs = @[
        [CW3FluentTabItem itemWithGlyph:@"⚔" title:@"Chiến Đấu" builder:^(CW3FluentPage *p) { [weakSelf buildCombatPage:p]; }],
        [CW3FluentTabItem itemWithGlyph:@"◎" title:@"Pháo & Bão" builder:^(CW3FluentPage *p) { [weakSelf buildTurretPage:p]; }],
        [CW3FluentTabItem itemWithGlyph:@"♟" title:@"Quân & 7★" builder:^(CW3FluentPage *p) { [weakSelf buildArmyPage:p]; }],
        [CW3FluentTabItem itemWithGlyph:@"↻" title:@"Auto & Farm" builder:^(CW3FluentPage *p) { [weakSelf buildAutoFarmPage:p]; }],
        [CW3FluentTabItem itemWithGlyph:@"◈" title:@"Vàng & Điểm" builder:^(CW3FluentPage *p) { [weakSelf buildGoldScorePage:p]; }],
        [CW3FluentTabItem itemWithGlyph:@"✦" title:@"Loot & Ví" builder:^(CW3FluentPage *p) { [weakSelf buildLootWalletPage:p]; }],
        [CW3FluentTabItem itemWithGlyph:@"⚙" title:@"Nâng Cao" builder:^(CW3FluentPage *p) { [weakSelf buildAdvancedPage:p]; }],
        [CW3FluentTabItem itemWithGlyph:@"▤" title:@"Hệ Thống" builder:^(CW3FluentPage *p) { [weakSelf buildSystemPage:p]; }],
    ];

    CW3FluentWindow *win = [[CW3FluentWindow alloc] initWithTitle:@"CW3 Fluent"
                                                             tabs:tabs
                                                            theme:self.activeTheme
                                                          acrylic:c.acrylicEnabled];
    win.hidden = YES;
    win.onCloseRequested = ^{ [weakSelf setMenuOpen:NO]; };
    win.onMinimizeRequested = ^{ [weakSelf setMenuOpen:NO]; };
    win.onTabChanged = ^(NSInteger idx) {
        [weakSelf.fluentWindow endEditing:YES];
        [weakSelf clearDynamicRefs];
        if (idx == 7) {
            weakSelf.lastAckErrorCount = [[CW3Logger shared] errorCount];
            weakSelf.errorBadge.hidden = YES;
        }
        [weakSelf refreshLiveTelemetry];
    };
    [win layoutForHostBounds:window.bounds safeInsets:window.safeAreaInsets];
    [window addSubview:win];
    self.fluentWindow = win;
    [win selectTabIndex:0 preserveScroll:NO];

    // 4. Unified low-cost UI refresh timer (0.8s)
    self.refreshTimer = [NSTimer scheduledTimerWithTimeInterval:0.8 repeats:YES block:^(NSTimer *t) {
        [weakSelf refreshLiveTelemetry];
    }];

    CW3LogInfo(@"UI", @"Unified CW3 Fluent menu attached (theme=%@, %.0fx%.0f)",
               self.activeTheme.name, window.bounds.size.width, window.bounds.size.height);
}

#pragma mark - Helpers

- (void)applyPillAndHudTheme {
    CW3FluentTheme *t = self.activeTheme ?: [CW3FluentTheme themeAtIndex:0];
    self.floatingPill.backgroundColor = [t.gradientBottom colorWithAlphaComponent:0.92];
    self.floatingPill.layer.borderColor = t.accent.CGColor;
    [self.floatingPill setTitleColor:t.text forState:UIControlStateNormal];

    self.battleHud.textColor = t.accent;
    self.battleHud.backgroundColor = [t.gradientBottom colorWithAlphaComponent:0.65];
}

- (void)switchTheme:(NSInteger)themeIndex acrylic:(BOOL)acrylic {
    CW3Config *c = [CW3Config shared];
    c.fluentThemeIndex = MAX(0, MIN(5, themeIndex));
    c.acrylicEnabled = acrylic;
    [self scheduleSave];

    self.activeTheme = [CW3FluentTheme themeAtIndex:c.fluentThemeIndex];
    [self applyPillAndHudTheme];
    [self clearDynamicRefs];
    [self.fluentWindow applyTheme:self.activeTheme acrylic:c.acrylicEnabled];
    [self refreshLiveTelemetry];
    [self toast:@"Giao diện đã cập nhật" detail:[NSString stringWithFormat:@"%@ · Kính mờ: %@", self.activeTheme.name, acrylic ? @"Bật" : @"Tắt"] error:NO];
}

- (void)clearDynamicRefs {
    self.sevenStarLabel = nil;
    self.liveTelemetryLabel = nil;
    self.macroStatusLabel = nil;
    self.walletStatusLabel = nil;
    self.dailyStatusLabel = nil;
    self.capsStatusView = nil;
    self.linkStatusLabel = nil;
    self.cmd122Label = nil;
    self.netLogView = nil;
    self.packetWireView = nil;
    self.debugConsoleView = nil;
    self.lastNetLogText = nil;
    self.lastPacketText = nil;
    self.lastCmd122Text = nil;
}

- (void)scheduleSave {
    [self.saveTimer invalidate];
    self.saveTimer = [NSTimer scheduledTimerWithTimeInterval:0.35 repeats:NO block:^(NSTimer *t) {
        [[CW3Config shared] save];
        [[DS3Config shared] save];
    }];
}

- (void)toast:(NSString *)title detail:(NSString *)detail error:(BOOL)isError {
    [CW3FluentWindow showToast:title detail:detail isError:isError theme:self.activeTheme inWindow:self.hostWindow];
    CW3LogInfo(@"UI", @"%@: %@", isError ? @"ERR" : @"OK", detail ?: title);
}

- (void)rebuildTab {
    [self clearDynamicRefs];
    [self.fluentWindow rebuildActiveTabPreserveScroll:YES];
    [self refreshLiveTelemetry];
}

#pragma mark - Pill Drag & Toggle

- (void)handlePillPan:(UIPanGestureRecognizer *)gr {
    UIWindow *win = self.hostWindow;
    UIButton *pill = self.floatingPill;
    if (!win || !pill) return;

    if (gr.state == UIGestureRecognizerStateEnded ||
        gr.state == UIGestureRecognizerStateCancelled ||
        gr.state == UIGestureRecognizerStateFailed) {
        self.suppressToggleUntil = [NSProcessInfo processInfo].systemUptime + 0.25;
        NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
        [ud setDouble:pill.center.x forKey:kPillPosXKey];
        [ud setDouble:pill.center.y forKey:kPillPosYKey];
        [ud synchronize];
        return;
    }
    if (gr.state != UIGestureRecognizerStateBegan && gr.state != UIGestureRecognizerStateChanged) return;
    CGPoint d = [gr translationInView:win];
    [gr setTranslation:CGPointZero inView:win];
    pill.center = CW3ClampCenter(CGPointMake(pill.center.x + d.x, pill.center.y + d.y),
                                 pill.bounds.size,
                                 CW3SafeBounds(win));
}

- (void)toggleMenu {
    if (self.suppressToggleUntil > 0.0) {
        double until = self.suppressToggleUntil;
        self.suppressToggleUntil = 0.0;
        if ([NSProcessInfo processInfo].systemUptime < until) return;
    }
    [self setMenuOpen:self.fluentWindow.hidden];
}

- (void)setMenuOpen:(BOOL)open {
    CW3FluentWindow *w = self.fluentWindow;
    if (!w) return;
    w.hidden = !open;
    if (open) {
        if (self.hostWindow) {
            [w layoutForHostBounds:self.hostWindow.bounds safeInsets:self.hostWindow.safeAreaInsets];
            [self.hostWindow bringSubviewToFront:w];
            [self.hostWindow bringSubviewToFront:self.floatingPill];
        }
        [self rebuildTab];
    } else {
        [w endEditing:YES];
        [[CW3Config shared] save];
        [[DS3Config shared] save];
    }
}

#pragma mark - Live Telemetry

- (NSString *)formatTelemetryText {
    CW3RuntimeSnapshot s = [[CW3Hooks shared] snapshot];
    DS3Exploits *ex = [DS3Exploits shared];
    return [NSString stringWithFormat:
            @"Chế độ: %@ | Trạng thái: %@\n"
            @"Vàng trận: %@ | Ví Δ: %@ | Đá xanh: %@ | Đá tím: %@\n"
            @"Đồng minh: %d | Địch: %d | Điểm: %@ | Vật phẩm: [%d, %d, %d, %d, %d]",
            CW3ModeDisplayName(s.battleMode),
            s.inBattle ? @"Đang Chiến Đấu" : @"Ngoài Trận",
            [CW3FluentPage formatValue:(double)s.battleGold step:1 unit:nil],
            [CW3FluentPage formatValue:(double)[ex lastMoneyDelta] step:1 unit:nil],
            [CW3FluentPage formatValue:(double)[ex lastGreen] step:1 unit:nil],
            [CW3FluentPage formatValue:(double)[ex lastPurple] step:1 unit:nil],
            s.activeAllies, s.activeEnemies,
            [CW3FluentPage formatValue:(double)s.battleScore step:1 unit:nil],
            s.battleDrops[0], s.battleDrops[1], s.battleDrops[2], s.battleDrops[3], s.battleDrops[4]];
}

- (NSString *)format7StarText {
    CW3Config *c = [CW3Config shared];
    CW3RuntimeSnapshot s = [[CW3Hooks shared] snapshot];
    if (s.sevenStarCount > 0) {
        return [NSString stringWithFormat:@"Tướng 7★ #%ld / %d  (ID: %d)",
                (long)(c.sevenStarIndex % s.sevenStarCount) + 1, s.sevenStarCount, s.current7StarDefId];
    }
    return @"Vào trận để tự quét danh sách 7★";
}

- (void)refreshLiveTelemetry {
    NSUInteger errs = [[CW3Logger shared] errorCount];
    self.errorBadge.hidden = !(errs > self.lastAckErrorCount);

    CW3RuntimeSnapshot s = [[CW3Hooks shared] snapshot];
    if (self.battleHud) {
        self.battleHud.hidden = !s.inBattle;
        if (s.inBattle) {
            CGRect safe = CW3SafeBounds(self.hostWindow);
            self.battleHud.frame = CGRectMake(CGRectGetMinX(safe) + 8.0, CGRectGetMaxY(safe) - 19.0, MAX(180.0, CGRectGetWidth(safe) - 16.0), 17.0);
            self.battleHud.text = [NSString stringWithFormat:@"  %@  ·  Vàng: %@  ·  Điểm: %@  ·  Quân: %d vs %d",
                                   CW3ModeShortName(s.battleMode),
                                   [CW3FluentPage formatValue:(double)s.battleGold step:1 unit:nil],
                                   [CW3FluentPage formatValue:(double)s.battleScore step:1 unit:nil],
                                   s.activeAllies, s.activeEnemies];
        }
    }

    if (!self.fluentWindow || self.fluentWindow.hidden) return;
    [self.fluentWindow updateModeBadge:CW3ModeShortName(s.battleMode) inBattle:s.inBattle];

    if (self.sevenStarLabel) self.sevenStarLabel.text = [self format7StarText];
    if (self.liveTelemetryLabel) self.liveTelemetryLabel.text = [self formatTelemetryText];
    if (self.macroStatusLabel) self.macroStatusLabel.text = [[DS3Macro shared] statusLine];
    if (self.walletStatusLabel) self.walletStatusLabel.text = [[DS3Exploits shared] walletReport];
    if (self.dailyStatusLabel) self.dailyStatusLabel.text = [[DS3Exploits shared] dailyReport];
    if (self.capsStatusView) self.capsStatusView.text = [[DS3Exploits shared] stageCapsText];
    if (self.linkStatusLabel) self.linkStatusLabel.text = [[DS3Link shared] statusLine];

    if (self.netLogView) {
        NSString *txt = [[[DS3Exploits shared] netLines] componentsJoinedByString:@"\n"];
        if (!self.lastNetLogText || ![self.lastNetLogText isEqualToString:txt]) {
            self.lastNetLogText = [txt copy];
            self.netLogView.text = txt;
        }
    }
    if (self.packetWireView) {
        NSString *pkt = [[DS3Exploits shared] capturedPacketHex] ?: @"";
        if (!self.lastPacketText || ![self.lastPacketText isEqualToString:pkt]) {
            self.lastPacketText = [pkt copy];
            self.packetWireView.text = pkt;
        }
    }
    if (self.cmd122Label) {
        NSString *c122 = [[DS3Exploits shared] cmd122Line] ?: @"";
        if (!self.lastCmd122Text || ![self.lastCmd122Text isEqualToString:c122]) {
            self.lastCmd122Text = [c122 copy];
            self.cmd122Label.text = c122;
        }
    }
    if (self.debugConsoleView) {
        [self refreshDebugConsole];
    }
}

- (UIColor *)colorForLogLine:(NSString *)line {
    if ([line containsString:@"[CRSH]"]) return [UIColor colorWithRed:1.00 green:0.30 blue:0.30 alpha:1.0];
    if ([line containsString:@"[ERR "])  return [UIColor colorWithRed:1.00 green:0.48 blue:0.42 alpha:1.0];
    if ([line containsString:@"[WARN]"]) return [UIColor colorWithRed:0.98 green:0.78 blue:0.28 alpha:1.0];
    if ([line containsString:@"[HOOK]"]) return [UIColor colorWithRed:0.45 green:0.80 blue:1.00 alpha:1.0];
    if ([line containsString:@"[NET "])  return [UIColor colorWithRed:0.68 green:0.68 blue:0.96 alpha:1.0];
    return self.activeTheme.consoleText;
}

- (void)refreshDebugConsole {
    if (!self.debugConsoleView) return;
    CW3RuntimeSnapshot s = [[CW3Hooks shared] snapshot];
    NSDictionary *hooks = [[CW3Logger shared] hookStatuses];
    UIFont *mono = [UIFont fontWithName:@"Menlo" size:9.5] ?: [UIFont systemFontOfSize:9.5];
    UIColor *base = self.activeTheme.consoleText;
    NSMutableAttributedString *out = [[NSMutableAttributedString alloc] init];
    void (^line)(NSString *, UIColor *) = ^(NSString *txt, UIColor *col) {
        [out appendAttributedString:[[NSAttributedString alloc] initWithString:[txt stringByAppendingString:@"\n"]
                                                                    attributes:@{NSForegroundColorAttributeName: col, NSFontAttributeName: mono}]];
    };

    line([[CW3Logger shared] aslrSummaryLine], base);
    line([NSString stringWithFormat:@"GameState*: 0x%lx | Scene: %d | %@ | Trong trận: %@",
          (unsigned long)s.gameStatePtr, s.sceneId, CW3ModeDisplayName(s.battleMode), s.inBattle ? @"CÓ" : @"KHÔNG"], base);
    line([NSString stringWithFormat:@"Quân: %d ta / %d địch | 7★: %d | Vàng: %lld | Điểm: %lld",
          s.activeAllies, s.activeEnemies, s.sevenStarCount, (long long)s.battleGold, (long long)s.battleScore], base);
    line([NSString stringWithFormat:@"Vật phẩm [0..4]: [%d, %d, %d, %d, %d]",
          s.battleDrops[0], s.battleDrops[1], s.battleDrops[2], s.battleDrops[3], s.battleDrops[4]], base);

    NSUInteger errs = [[CW3Logger shared] errorCount];
    NSUInteger warns = [[CW3Logger shared] warnCount];
    line([NSString stringWithFormat:@"Lỗi: %lu | Cảnh báo: %lu | Thư mục: %@",
          (unsigned long)errs, (unsigned long)warns, [[CW3Logger shared] logsDirectoryPath]],
         errs > 0 ? [self colorForLogLine:@"[ERR "] : base);

    NSMutableString *hs = [NSMutableString stringWithString:@"Hooks:"];
    for (NSString *k in [[hooks allKeys] sortedArrayUsingSelector:@selector(compare:)]) {
        BOOL ok = [hooks[k][@"ok"] boolValue];
        [hs appendFormat:@" [%@:%@]", k, ok ? @"OK" : @"FAIL"];
    }
    line(hs, base);
    line(@"----------------------------------------", base);

    NSArray<NSString *> *recent = [[CW3Logger shared] recentLines];
    NSUInteger start = recent.count > 45 ? (recent.count - 45) : 0;
    for (NSUInteger i = start; i < recent.count; i++) {
        line(recent[i], [self colorForLogLine:recent[i]]);
    }
    self.debugConsoleView.attributedText = out;
}

#pragma mark - Tab 1: Chiến Đấu

- (void)buildCombatPage:(CW3FluentPage *)p {
    CW3Config *c = [CW3Config shared];
    __weak typeof(self) weakSelf = self;

    [p addSection:@"Thao Tác Nhanh Trong Trận" subtitle:@"Dùng ngay khi đang trong trận đấu."];
    [p addButtonRow:@[@"Phá Trụ (Thắng)", @"Thành Địch 1 HP", @"Hồi Full Máu"]
             styles:@[@(CW3FluentButtonStyleDanger), @(CW3FluentButtonStyleWarning), @(CW3FluentButtonStyleSuccess)]
            actions:@[^{ [[CW3Hooks shared] instantWinBattle]; [weakSelf toast:@"Phá trụ" detail:@"Đã đưa trụ địch về 0 HP" error:NO]; },
                      ^{ int n = [[CW3Hooks shared] softenEnemyCastle]; [weakSelf toast:@"Hạ thành địch" detail:[NSString stringWithFormat:@"Đã đưa %d trụ địch về 1 HP", n] error:(n == 0)]; },
                      ^{ [[CW3Hooks shared] healAllAllies]; [weakSelf toast:@"Hồi máu" detail:@"Đã hồi đầy máu & xóa hiệu ứng xấu" error:NO]; }]];
    [p addButtonRow:@[@"Đẩy Lùi Toàn Bộ Quái", @"Kéo Quái Về Trước Trụ"]
             styles:@[@(CW3FluentButtonStyleWarning), @(CW3FluentButtonStylePrimary)]
            actions:@[^{ [[CW3Hooks shared] pushbackEnemies]; [weakSelf toast:@"Đẩy lùi" detail:@"Đã đẩy quái địch ra xa" error:NO]; },
                      ^{ [[CW3Hooks shared] pullEnemiesFront]; [weakSelf toast:@"Kéo quái" detail:@"Đã kéo quái về trước trụ ta" error:NO]; }]];

    [p addSection:@"Chỉ Số Sức Mạnh" subtitle:nil];
    [p addNumberInput:@"Hệ Số Sát Thương" desc:@"Nhân sát thương gây ra lên quái địch." min:1 max:INFINITY allowDecimal:YES value:c.damageMultiplier unit:@"×"
             onChange:^(double v) { [CW3Config shared].damageMultiplier = (float)v; [weakSelf scheduleSave]; }];
    [p addNumberInput:@"Hệ Số Máu Đồng Minh" desc:@"Tăng máu tối đa tính từ máu gốc (gồm lính & xạ thủ), tự giữ lại nếu game tính lại máu." min:1 max:INFINITY allowDecimal:YES value:c.hpMultiplier unit:@"×"
             onChange:^(double v) { [CW3Config shared].hpMultiplier = (float)v; [weakSelf scheduleSave]; }];
    [p addNumberInput:@"Tốc Độ Đánh (Lính & Xạ Thủ)" desc:@"Bỏ qua khung hình chờ giữa các đòn đánh (kể cả khi xạ thủ vừa chạy vừa bắn) mà vẫn giữ khung gây sát thương." min:1 max:INFINITY allowDecimal:YES value:c.attackSpeedMult unit:@"×"
             onChange:^(double v) { [CW3Config shared].attackSpeedMult = (float)v; [weakSelf scheduleSave]; }];
    [p addNumberInput:@"Tốc Độ Di Chuyển" desc:@"Tăng tốc chạy quân đồng minh & xạ thủ (không giới hạn)." min:1 max:INFINITY allowDecimal:YES value:c.moveSpeedMult unit:@"×"
             onChange:^(double v) { [CW3Config shared].moveSpeedMult = (float)v; [weakSelf scheduleSave]; }];

    [p addSection:@"Bất Tử & Khống Chế Địch" subtitle:nil];
    [p addToggle:@"Kill Aura (Quái Tự Chết)" desc:@"Đưa máu mọi lính địch về 0 ngay khi xuất hiện." value:c.killAura
        onChange:^(BOOL on) { [CW3Config shared].killAura = on; [weakSelf scheduleSave]; }];
    [p addToggle:@"1-Hit Kill (Máu Quái = 1)" desc:@"Hạ máu toàn bộ địch xuống 1 HP." value:c.oneHitKill
        onChange:^(BOOL on) { [CW3Config shared].oneHitKill = on; [weakSelf scheduleSave]; }];
    [p addToggle:@"Bất Tử Trụ & Quân (God Mode)" desc:@"Giữ trụ nhà và đồng minh luôn đầy máu." value:c.towerGodMode
        onChange:^(BOOL on) { [CW3Config shared].towerGodMode = on; [weakSelf scheduleSave]; }];
    [p addToggle:@"Quái Đánh 1 Sát Thương" desc:@"Khóa chỉ số ATK của quái, đạn và phép địch xuống 1." value:c.enemyZeroAtk
        onChange:^(BOOL on) { [CW3Config shared].enemyZeroAtk = on; [weakSelf scheduleSave]; }];
    [p addToggle:@"Đóng Băng Cứng 100% (True Freeze)" desc:@"Áp trạng thái đóng băng + khóa vị trí X của địch." value:c.enemyFreeze
        onChange:^(BOOL on) { [CW3Config shared].enemyFreeze = on; [weakSelf scheduleSave]; }];
    [p addToggle:@"Đóng Băng Toàn Đội Địch (Bản Gốc)" desc:@"MỚI (IDA): Khóa bộ đếm đóng băng gốc của phe địch." value:c.nativeTeamFreeze
        onChange:^(BOOL on) { [CW3Config shared].nativeTeamFreeze = on; [weakSelf scheduleSave]; }];
    [p addToggle:@"Xóa Đạn & Vùng AoE Địch" desc:@"Hủy mũi tên, đạn bay và hiệu ứng sát thương của địch." value:c.deleteEnemyProj
        onChange:^(BOOL on) { [CW3Config shared].deleteEnemyProj = on; [weakSelf scheduleSave]; }];
    [p addToggle:@"Miễn Nhiễm Hiệu Ứng (Anti-CC)" desc:@"Xóa bỏ bỏng, độc, choáng, làm chậm, đóng băng trên phe ta." value:c.antiFreeze
        onChange:^(BOOL on) { [CW3Config shared].antiFreeze = on; [weakSelf scheduleSave]; }];

    [p addSection:@"Lợi Thế Ẩn (IDA) & Kỹ Năng" subtitle:nil];
    [p addToggle:@"Khắc Chế Mọi Hệ (Kéo-Búa-Bao Vạn Năng)" desc:@"MỚI (IDA): Gán thuộc tính vạn năng giúp khắc chế mọi hệ địch." value:c.alwaysElementAdvantage
        onChange:^(BOOL on) { [CW3Config shared].alwaysElementAdvantage = on; [weakSelf scheduleSave]; }];
    [p addToggle:@"Hào Quang Chiến Thần (+20% DMG / -20% Nhận)" desc:@"MỚI (IDA): Bật cờ lợi thế toàn cục cho phe ta." value:c.globalBattleAdvantage
        onChange:^(BOOL on) { [CW3Config shared].globalBattleAdvantage = on; [weakSelf scheduleSave]; }];
    [p addToggle:@"Xóa Sạch Buff & Bão Của Địch" desc:@"MỚI (IDA): Tắt toàn bộ 200 ô kỹ năng đặc biệt & hào quang phía địch." value:c.stripEnemySpecSkills
        onChange:^(BOOL on) { [CW3Config shared].stripEnemySpecSkills = on; [weakSelf scheduleSave]; }];
    [p addToggle:@"100% Chiêu Cuối Unit (Ult Liên Tục)" desc:@"Xóa hồi chiêu kỹ năng chủ động & nội tại của lính." value:c.alwaysUnitUlt
        onChange:^(BOOL on) { [CW3Config shared].alwaysUnitUlt = on; [weakSelf scheduleSave]; }];
    [p addToggle:@"Đẩy Lùi Cực Mạnh (Mega Knockback)" desc:@"Tăng lực đẩy lùi của lính & đạn phe ta lên tối đa." value:c.megaKnockback
        onChange:^(BOOL on) { [CW3Config shared].megaKnockback = on; [weakSelf scheduleSave]; }];
    [p addToggle:@"Siêu Giáp Chống Đẩy Lùi (Super Armor)" desc:@"Lính đồng minh đứng vững, không bị bật lùi." value:c.superArmor
        onChange:^(BOOL on) { [CW3Config shared].superArmor = on; [weakSelf scheduleSave]; }];
    [p addToggle:@"Không Hồi Chiêu Hero / Xạ Thủ" desc:@"Áp dụng cho Chiến Dịch Xạ Thủ, Xạ Thủ Đột Kích, Đấu Trường Xạ Thủ, Tháp Vô Tận (Tầng Xạ Thủ)." value:c.noCooldown
        onChange:^(BOOL on) { [CW3Config shared].noCooldown = on; [weakSelf scheduleSave]; }];
    [p addToggle:@"Tự Tung Chiêu Hero / Xạ Thủ" desc:@"Tự động kích hoạt kỹ năng ở các chế độ Xạ Thủ." value:c.autoCastSkills
        onChange:^(BOOL on) { [CW3Config shared].autoCastSkills = on; [weakSelf scheduleSave]; }];
}

#pragma mark - Tab 2: Pháo & Bão

- (void)buildTurretPage:(CW3FluentPage *)p {
    CW3Config *c = [CW3Config shared];
    __weak typeof(self) weakSelf = self;

    [p addSection:@"Tháp Pháo & Cung Thủ (Tower Gunner)" subtitle:nil];
    [p addNumberInput:@"Hệ Số Sát Thương Tên Pháo" desc:@"Nhân sát thương mũi tên bắn từ tháp nhà." min:1 max:INFINITY allowDecimal:YES value:c.turretDmgMult unit:@"×"
             onChange:^(double v) { [CW3Config shared].turretDmgMult = (float)v; [weakSelf scheduleSave]; }];
    [p addToggle:@"Tự Ngắm Địch (Auto-Aim)" desc:@"Bật chế độ tự nhắm và tự đánh bản gốc." value:c.turretAutoAim
        onChange:^(BOOL on) { [CW3Config shared].turretAutoAim = on; [weakSelf scheduleSave]; }];
    [p addToggle:@"Tự Bắn Liên Tục (Auto-Fire)" desc:@"Tháp pháo nhà khai hỏa liên tục không cần giữ tay." value:c.turretAutoFire
        onChange:^(BOOL on) { [CW3Config shared].turretAutoFire = on; [weakSelf scheduleSave]; }];
    [p addToggle:@"Tốc Bắn Súng Máy (Max 2 Frame)" desc:@"Giảm độ trễ bắn về mức tối đa của game." value:c.turretRapidFire
        onChange:^(BOOL on) { [CW3Config shared].turretRapidFire = on; [weakSelf scheduleSave]; }];
    [p addToggle:@"Bắn 5 Tia + 1.5× Sát Thương" desc:@"Mở khóa đa tia cực đại cho cung thủ trên tháp." value:c.turretMultiShot
        onChange:^(BOOL on) { [CW3Config shared].turretMultiShot = on; [weakSelf scheduleSave]; }];
    [p addToggle:@"Vô Hạn Tên (Infinite Ammo)" desc:@"Tự nạp đầy tên và giữ buff đạn vô hạn." value:c.infiniteArrows
        onChange:^(BOOL on) { [CW3Config shared].infiniteArrows = on; [weakSelf scheduleSave]; }];
    [p addToggle:@"Khóa Tháp Pháo Địch (Silence)" desc:@"Ngắt hỏa lực và làm trống tên của trụ địch." value:c.disableEnemyTurret
        onChange:^(BOOL on) { [CW3Config shared].disableEnemyTurret = on; [weakSelf scheduleSave]; }];

    [p addSection:@"Gọi Bão Special Skill (1 Chạm)" subtitle:@"Kích hoạt tức thì kỹ năng diện rộng ngay giữa trận."];
    [p addButtonRow:@[@"Bão Thiên Thạch", @"Mưa Sét & Băng"]
             styles:@[@(CW3FluentButtonStyleWarning), @(CW3FluentButtonStylePrimary)]
            actions:@[^{ [[CW3Hooks shared] triggerStormPreset:0]; [weakSelf toast:@"Bão Thiên Thạch" detail:@"Đã gọi mưa thiên thạch diện rộng" error:NO]; },
                      ^{ [[CW3Hooks shared] triggerStormPreset:1]; [weakSelf toast:@"Mưa Sét & Băng" detail:@"Đã gọi sấm sét & băng tuyết" error:NO]; }]];
    [p addButton:@"TẬN THẾ (Gọi Cả 12 Bão Cùng Lúc!)" desc:@"Kích hoạt đồng thời toàn bộ kỹ năng thời tiết tấn công của phe ta." style:CW3FluentButtonStyleDanger
           onTap:^{ [[CW3Hooks shared] triggerStormPreset:2]; [weakSelf toast:@"TẬN THẾ" detail:@"Đã kích hoạt cả 12 bão!" error:NO]; }];
    [p addToggle:@"Giữ Bão Vĩnh Viễn (Không Tắt)" desc:@"Tự gia hạn bộ đếm để các cơn bão đang chạy không bao giờ kết thúc." value:c.permSpecStorm
        onChange:^(BOOL on) { [CW3Config shared].permSpecStorm = on; [weakSelf scheduleSave]; }];
}

#pragma mark - Tab 3: Quân & 7★

- (void)buildArmyPage:(CW3FluentPage *)p {
    CW3Config *c = [CW3Config shared];
    __weak typeof(self) weakSelf = self;

    [p addSection:@"Mana & Triệu Hồi Quân" subtitle:nil];
    [p addToggle:@"Đầy Mana Tức Thì (100%)" desc:@"Giữ mana phe ta luôn ở mức tối đa." value:c.freeManaSpawn
        onChange:^(BOOL on) { [CW3Config shared].freeManaSpawn = on; [weakSelf scheduleSave]; }];
    [p addToggle:@"Thả Quân 0 Mana (Free Spawn)" desc:@"Bật buff gốc giúp triệu hồi miễn phí." value:c.zeroManaCost
        onChange:^(BOOL on) { [CW3Config shared].zeroManaCost = on; [weakSelf scheduleSave]; }];
    [p addToggle:@"Khóa Mana Địch = 0" desc:@"Khiến đối phương không có mana thả quân." value:c.lockEnemyMana
        onChange:^(BOOL on) { [CW3Config shared].lockEnemyMana = on; [weakSelf scheduleSave]; }];
    [p addToggle:@"Không Hồi Chiêu Thả Quân" desc:@"Xóa toàn bộ thời gian chờ của cả 7 ô quân." value:c.noUnitCooldown
        onChange:^(BOOL on) { [CW3Config shared].noUnitCooldown = on; [weakSelf scheduleSave]; }];
    [p addToggle:@"Nhân Đôi Quân Khi Thả (×2)" desc:@"Mỗi lần bấm triệu hồi xuất hiện 2 lính." value:c.doubleSpawn
        onChange:^(BOOL on) { [CW3Config shared].doubleSpawn = on; [weakSelf scheduleSave]; }];
    [p addToggle:@"Khiên Năng Lượng Khi Thả" desc:@"Lính mới thả nhận bong bóng khiên bảo vệ." value:c.spawnShield
        onChange:^(BOOL on) { [CW3Config shared].spawnShield = on; [weakSelf scheduleSave]; }];
    [p addToggle:@"Bỏ Giới Hạn 200 Quân" desc:@"Đưa bộ đếm giới hạn quân về 0 liên tục." value:c.noUnitLimit
        onChange:^(BOOL on) { [CW3Config shared].noUnitLimit = on; [weakSelf scheduleSave]; }];
    [p addToggle:@"Tự Động Spam Thả Quân" desc:@"Tự gọi ô quân đang chọn (an toàn dưới 120 lính)." value:c.autoSpamUnits
        onChange:^(BOOL on) { [CW3Config shared].autoSpamUnits = on; [weakSelf scheduleSave]; }];

    [p addSection:@"Hào Quang Tier-3 & Buff Bản Gốc" subtitle:nil];
    [p addToggle:@"Full Hào Quang Tier-3 + Buff Ẩn" desc:@"Tấn công +30%, tốc chạy +50%, phòng thủ, chí mạng, hồi mana, thưởng vàng hạ quái." value:c.allCombatAuras
        onChange:^(BOOL on) { [CW3Config shared].allCombatAuras = on; [weakSelf scheduleSave]; }];
    [p addToggle:@"Nguyền Phá Giáp Địch" desc:@"Địch giảm 20% tấn công và nhận thêm 20% sát thương." value:c.enemyCurseAura
        onChange:^(BOOL on) { [CW3Config shared].enemyCurseAura = on; [weakSelf scheduleSave]; }];
    [p addToggle:@"Phong Ấn Trụ Địch (Khóa Đẻ Quái)" desc:@"Ngăn trụ địch triệu hồi thêm quân." value:c.sealEnemySpawn
        onChange:^(BOOL on) { [CW3Config shared].sealEnemySpawn = on; [weakSelf scheduleSave]; }];
    [p addToggle:@"Full 9 Buff Hero / Xạ Thủ Vĩnh Viễn" desc:@"ĐÃ SỬA LỖI: Ghi đúng vị trí bộ nhớ theo chỉ số Hero/Xạ Thủ đang ra trận." value:c.permSkillBuffs
        onChange:^(BOOL on) { [CW3Config shared].permSkillBuffs = on; [weakSelf scheduleSave]; }];

    [p addSection:@"Đội Hình Chiến Đấu & Biến Hóa 7★" subtitle:@"Chỉ sửa bản sao trong trận, an toàn tuyệt đối cho kho tướng thật."];
    [p addPicker:@"Chọn Ô Áp Dụng" desc:nil
         options:@[@"Tất Cả 7 Ô", @"Ô 1", @"Ô 2", @"Ô 3", @"Ô 4", @"Ô 5", @"Ô 6", @"Ô 7"]
   selectedIndex:(c.targetDeckSlot >= 0 && c.targetDeckSlot <= 7) ? c.targetDeckSlot : 0
        onChange:^(NSInteger idx) { [CW3Config shared].targetDeckSlot = idx; [weakSelf scheduleSave]; }];
    [p addToggle:@"Max Cấp Độ (Lv 30)" desc:nil value:c.unitMaxLevel
        onChange:^(BOOL on) { [CW3Config shared].unitMaxLevel = on; [weakSelf scheduleSave]; }];
    [p addToggle:@"Max Cường Hóa (+20)" desc:nil value:c.unitMaxEnchant
        onChange:^(BOOL on) { [CW3Config shared].unitMaxEnchant = on; [weakSelf scheduleSave]; }];
    [p addToggle:@"Khổng Lồ Tối Đa (Giant Tier 5)" desc:nil value:c.unitMaxGiant
        onChange:^(BOOL on) { [CW3Config shared].unitMaxGiant = on; [weakSelf scheduleSave]; }];
    [p addToggle:@"Thú Cưng Max Cấp (Pet Lv 30)" desc:@"Áp dụng cho tướng 7★ có ô thú cưng." value:c.unitMaxPet
        onChange:^(BOOL on) { [CW3Config shared].unitMaxPet = on; [weakSelf scheduleSave]; }];
    [p addToggle:@"Biến Hóa Tướng 7★ Trong Trận" desc:@"Thay tướng ở ô đang chọn bằng tướng 7★ trong danh sách quét được." value:c.swap7StarUnit
        onChange:^(BOOL on) {
            [CW3Config shared].swap7StarUnit = on;
            if (!on) [[CW3Hooks shared] restoreOriginalDeckIfNeeded];
            [weakSelf scheduleSave];
        }];

    UIView *row = [[UIView alloc] initWithFrame:CGRectZero];
    row.backgroundColor = self.activeTheme.elementBg;
    row.layer.cornerRadius = 7.0;
    row.layer.borderWidth = 0.8;
    row.layer.borderColor = self.activeTheme.elementBorder.CGColor;
    CGFloat rw = p.width - 16.0;

    UIButton *prevBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    prevBtn.frame = CGRectMake(6.0, 5.0, 44.0, 28.0);
    prevBtn.backgroundColor = self.activeTheme.tabActiveBg;
    prevBtn.layer.cornerRadius = 6.0;
    [prevBtn setTitle:@"◀" forState:UIControlStateNormal];
    [prevBtn setTitleColor:self.activeTheme.text forState:UIControlStateNormal];
    [prevBtn addTarget:self action:@selector(onPrev7Star) forControlEvents:UIControlEventTouchUpInside];

    UIButton *nextBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    nextBtn.frame = CGRectMake(rw - 50.0, 5.0, 44.0, 28.0);
    nextBtn.backgroundColor = self.activeTheme.tabActiveBg;
    nextBtn.layer.cornerRadius = 6.0;
    [nextBtn setTitle:@"▶" forState:UIControlStateNormal];
    [nextBtn setTitleColor:self.activeTheme.text forState:UIControlStateNormal];
    [nextBtn addTarget:self action:@selector(onNext7Star) forControlEvents:UIControlEventTouchUpInside];

    UILabel *lbl = [[UILabel alloc] initWithFrame:CGRectMake(54.0, 0.0, rw - 108.0, 38.0)];
    lbl.textAlignment = NSTextAlignmentCenter;
    lbl.font = [UIFont boldSystemFontOfSize:11.0];
    lbl.textColor = self.activeTheme.accent;
    lbl.text = [self format7StarText];
    lbl.adjustsFontSizeToFitWidth = YES;
    lbl.minimumScaleFactor = 0.78;
    self.sevenStarLabel = lbl;

    [row addSubview:prevBtn];
    [row addSubview:lbl];
    [row addSubview:nextBtn];
    [p addCustomView:row height:38.0];
}

- (void)onPrev7Star {
    [[CW3Hooks shared] step7StarUnit:-1];
    if (self.sevenStarLabel) self.sevenStarLabel.text = [self format7StarText];
}

- (void)onNext7Star {
    [[CW3Hooks shared] step7StarUnit:1];
    if (self.sevenStarLabel) self.sevenStarLabel.text = [self format7StarText];
}

#pragma mark - Tab 4: Auto & Farm

- (void)buildAutoFarmPage:(CW3FluentPage *)p {
    CW3Config *c = [CW3Config shared];
    DS3Config *d = [DS3Config shared];
    __weak typeof(self) weakSelf = self;

    [p addSection:@"Theo Dõi Trực Tiếp" subtitle:nil];
    self.liveTelemetryLabel = [p addParagraph:@"Trạng Thái Hiện Tại" body:[self formatTelemetryText] mono:YES];

    [p addSection:@"Combo Cài Nhanh (1 Chạm)" subtitle:nil];
    [p addButtonRow:@[@"Full Buff An Toàn", @"Combo Càn Tháp & Boss ×5"]
             styles:@[@(CW3FluentButtonStyleSuccess), @(CW3FluentButtonStylePrimary)]
            actions:@[^{
                CW3Config *cc = [CW3Config shared];
                DS3Config *dd = [DS3Config shared];
                cc.battleGoldMode = 1; // 8,000
                cc.scoreBoostMode = 0; // Tắt tránh server từ chối thưởng
                cc.dropAmountIdx = 1;  // +1
                cc.dropSlot0Gold = YES;
                cc.dropSlot1Crystal = YES;
                cc.dropSlot4Piece = YES;
                dd.goldOverrideOn = NO;
                dd.autoMode = NO;
                dd.dropOverrideOn = NO;
                [cc save]; [dd save];
                [weakSelf toast:@"Full Buff An Toàn" detail:@"Vàng Thám Hiểm 8,000 + Loot +1 tự lọc an toàn" error:NO];
            }, ^{
                CW3Config *cc = [CW3Config shared];
                cc.towerGodMode = YES;
                cc.oneHitKill = YES;
                cc.allCombatAuras = YES;
                cc.enemyCurseAura = YES;
                if (cc.gameSpeed < 5.0f) cc.gameSpeed = 5.0f;
                if (cc.targetFps == 0) cc.targetFps = 60;
                [cc save];
                [weakSelf toast:@"Combo Càn Tháp & Boss" detail:@"Bất tử + 1-Hit + Hào Quang + Nguyền + 5× + 60 FPS" error:NO];
            }]];
    [p addToggle:@"Preset Thưởng Vàng + Đá Xanh (Tự Dò Trần)"
            desc:@"Bật đồng bộ bộ 8 cờ tự dò trần vàng, bơm vật phẩm rơi và tự hồi máu đồng minh."
           value:d.autoMode
        onChange:^(BOOL on) {
            DS3Config *dd = [DS3Config shared];
            dd.autoMode = on;
            dd.goldOverrideOn = on;
            dd.autoCalOn = on;
            dd.dropOverrideOn = on;
            dd.slotGoldBox = on;
            dd.slotCrystal = on;
            dd.slotDrop3 = on;
            dd.slotGunnerPiece = on;
            [dd save];
            [[DS3Exploits shared] applyOnce];
            [weakSelf toast:@"Preset thưởng" detail:(on ? @"Đã bật (ưu tiên hơn mức nhanh)" : @"Đã tắt") error:NO];
        }];

    [p addSection:@"Tự Thắng & Tự Hồi Máu" subtitle:nil];
    [p addToggle:@"Tự Thắng Thám Hiểm / Team Battle (Hạ Thành 1 HP)"
            desc:@"Hạ thành địch còn 1 máu để lính tự dứt điểm, giữ nguyên bảng thưởng."
           value:d.autoWinMap
        onChange:^(BOOL on) { [DS3Config shared].autoWinMap = on; [weakSelf scheduleSave]; }];
    [p addNumberInput:@"Độ Trễ Hạ Thành Địch" desc:nil min:0 max:INFINITY allowDecimal:YES value:(d.autoWinMapDelayTicks / 10.0) unit:@" giây"
             onChange:^(double v) { [DS3Config shared].autoWinMapDelayTicks = (NSInteger)llround(v * 10.0); [weakSelf scheduleSave]; }];
    [p addButton:@"Hạ Thành Địch Còn 1 HP Ngay" desc:nil style:CW3FluentButtonStylePrimary onTap:^{
        int n = [[DS3Exploits shared] softenWinMap];
        [weakSelf toast:@"Hạ thành địch" detail:(n > 0 ? [NSString stringWithFormat:@"Đã hạ %d mục tiêu", n] : @"Chưa vào trận hoặc không thấy trụ") error:(n == 0)];
    }];
    [p addToggle:@"Auto-Win Farm Nhanh (Phá Trụ Sau 3 Giây)" desc:@"Tự đưa trụ địch về 0 HP sau ~3 giây vào trận." value:c.autoWinFarm
        onChange:^(BOOL on) { [CW3Config shared].autoWinFarm = on; [weakSelf scheduleSave]; }];
    [p addToggle:@"Tự Phá Trụ (Mọi Chế Độ)" desc:@"Phá trụ sau độ trễ cài đặt bên dưới." value:d.autoKillTower
        onChange:^(BOOL on) { [DS3Config shared].autoKillTower = on; [weakSelf scheduleSave]; }];
    [p addToggle:@"Chỉ Tự Phá Trụ Ngoài Thám Hiểm & Team Battle" desc:@"Dùng để thử nghiệm an toàn ở các chế độ phụ." value:d.autoKillNonMap
        onChange:^(BOOL on) { [DS3Config shared].autoKillNonMap = on; [weakSelf scheduleSave]; }];
    [p addNumberInput:@"Độ Trễ Tự Phá Trụ" desc:nil min:0 max:INFINITY allowDecimal:NO value:MAX(0, d.autoKillDelayTicks / 10) unit:@" giây"
             onChange:^(double v) { [DS3Config shared].autoKillDelayTicks = (NSInteger)llround(v * 10.0); [weakSelf scheduleSave]; }];
    [p addToggle:@"Tự Hồi Máu Đồng Minh Mỗi Giây" desc:@"Hồi máu toàn đội định kỳ 1 lần/giây trong trận." value:d.autoHealAllies
        onChange:^(BOOL on) { [DS3Config shared].autoHealAllies = on; [weakSelf scheduleSave]; }];

    [p addSection:@"Macro Tự Lặp Vòng Đánh" subtitle:@"Bản ghi chỉ lưu trên RAM (mất khi thoát game)."];
    self.macroStatusLabel = [p addParagraph:@"Trạng Thái Macro" body:[[DS3Macro shared] statusLine] mono:YES];
    [p addButtonRow:@[@"Học Vào Trận (ENTRY)", @"Học Màn Tiếp (NEXT)", @"Dừng Học"]
             styles:@[@(CW3FluentButtonStylePrimary), @(CW3FluentButtonStylePrimary), @(CW3FluentButtonStyleDanger)]
            actions:@[^{ [[DS3Macro shared] startLearning:0]; [weakSelf refreshLiveTelemetry]; [weakSelf toast:@"Macro" detail:@"Đang học ENTRY — thao tác vào trận rồi bấm Dừng" error:NO]; },
                      ^{ [[DS3Macro shared] startLearning:1]; [weakSelf refreshLiveTelemetry]; [weakSelf toast:@"Macro" detail:@"Đang học NEXT — thao tác ở bảng kết quả rồi bấm Dừng" error:NO]; },
                      ^{
                          DS3Macro *m = [DS3Macro shared];
                          if (![m isLearning]) { [weakSelf toast:@"Macro" detail:@"Chưa bật chế độ học" error:YES]; return; }
                          NSInteger slot = [m learningSlot];
                          [m stopLearning];
                          NSInteger frames = [m frameCountForSlot:slot];
                          [weakSelf refreshLiveTelemetry];
                          [weakSelf toast:@"Đã dừng học" detail:[NSString stringWithFormat:@"Slot %@: %ld frame", slot == 0 ? @"ENTRY" : @"NEXT", (long)frames] error:(frames == 0)];
                      }]];
    [p addButtonRow:@[@"Chạy Vào Trận", @"Chạy Màn Tiếp"]
             styles:@[@(CW3FluentButtonStyleSecondary), @(CW3FluentButtonStyleSecondary)]
            actions:@[^{ NSInteger n = [[DS3Macro shared] replaySlot:0]; [weakSelf toast:@"Chạy ENTRY" detail:(n > 0 ? [NSString stringWithFormat:@"Đang phát %ld frame", (long)n] : @"Slot trống") error:(n <= 0)]; },
                      ^{ NSInteger n = [[DS3Macro shared] replaySlot:1]; [weakSelf toast:@"Chạy NEXT" detail:(n > 0 ? [NSString stringWithFormat:@"Đang phát %ld frame", (long)n] : @"Slot trống") error:(n <= 0)]; }]];
    [p addButtonRow:@[@"Bật Lặp Tự Động", @"Tắt Lặp", @"Xóa Macro"]
             styles:@[@(CW3FluentButtonStyleSuccess), @(CW3FluentButtonStyleSecondary), @(CW3FluentButtonStyleDanger)]
            actions:@[^{ [[DS3Macro shared] setLoopOn:YES]; [weakSelf refreshLiveTelemetry]; [weakSelf toast:@"Macro Loop" detail:([[DS3Macro shared] frameCountForSlot:1] > 0 ? @"Đã bật lặp tự động" : @"Đã bật nhưng NEXT đang trống") error:([[DS3Macro shared] frameCountForSlot:1] == 0)]; },
                      ^{ [[DS3Macro shared] setLoopOn:NO]; [weakSelf refreshLiveTelemetry]; [weakSelf toast:@"Macro Loop" detail:@"Đã tắt lặp" error:NO]; },
                      ^{ [[DS3Macro shared] clearSlot:0]; [[DS3Macro shared] clearSlot:1]; [weakSelf refreshLiveTelemetry]; [weakSelf toast:@"Macro" detail:@"Đã xóa cả 2 slot" error:NO]; }]];
}

#pragma mark - Tab 5: Vàng & Điểm

- (void)buildGoldScorePage:(CW3FluentPage *)p {
    CW3Config *c = [CW3Config shared];
    DS3Config *d = [DS3Config shared];
    __weak typeof(self) weakSelf = self;

    [p addSection:@"Thám Hiểm & Team Battle — Vàng Trận" subtitle:@"Mức 8,000 đã được xác nhận cộng thật vào ví. Ghi đè tùy chỉnh sẽ ưu tiên cao hơn mức nhanh."];
    [p addPicker:@"Mức Trần Nhanh (CW3)" desc:nil
         options:@[@"Tắt", @"8,000 (Đã Pass)", @"12,000", @"15,000", @"20,000"]
   selectedIndex:(c.battleGoldMode >= 0 && c.battleGoldMode <= 4) ? c.battleGoldMode : 0
        onChange:^(NSInteger idx) { [CW3Config shared].battleGoldMode = idx; [weakSelf scheduleSave]; }];
    [p addToggle:@"Ghi Đè Vàng Tùy Chỉnh (Ưu Tiên Cao)" desc:@"Dùng ô nhập số bên dưới thay cho mức trần nhanh." value:d.goldOverrideOn
        onChange:^(BOOL on) { [DS3Config shared].goldOverrideOn = on; [weakSelf scheduleSave]; }];
    [p addNumberInput:@"Mục Tiêu Vàng Mỗi Trận" desc:nil min:0 max:2147483647 allowDecimal:NO value:d.goldTarget unit:@" vàng"
          actionTitle:@"Bơm" actionStyle:CW3FluentButtonStylePrimary
             onChange:^(double v) { [DS3Config shared].goldTarget = (int64_t)llround(v); [weakSelf scheduleSave]; }
             onAction:^(double v) {
                 int64_t amt = (int64_t)llround(v);
                 [DS3Config shared].goldTarget = amt;
                 [DS3Config shared].goldOverrideOn = YES;
                 [[DS3Config shared] save];
                 NSString *r = [[DS3Exploits shared] injectGoldNow:amt];
                 [weakSelf toast:@"Bơm vàng trận" detail:r error:![r hasPrefix:@"Đã bơm vàng"]];
             }];
    [p addButtonRow:@[@"8,000", @"10,000", @"12,000", @"20,000"]
             styles:@[@(CW3FluentButtonStyleSuccess), @(CW3FluentButtonStyleWarning), @(CW3FluentButtonStyleDanger), @(CW3FluentButtonStyleDanger)]
            actions:@[^{ [DS3Config shared].goldTarget = 8000; [weakSelf rebuildTab]; [weakSelf scheduleSave]; },
                      ^{ [DS3Config shared].goldTarget = 10000; [weakSelf rebuildTab]; [weakSelf scheduleSave]; },
                      ^{ [DS3Config shared].goldTarget = 12000; [weakSelf rebuildTab]; [weakSelf scheduleSave]; },
                      ^{ [DS3Config shared].goldTarget = 20000; [weakSelf rebuildTab]; [weakSelf scheduleSave]; }]];
    [p addButtonRow:@[@"Bơm Vàng Ngay", @"Đọc Bonus", @"Đọc Earned"]
             styles:@[@(CW3FluentButtonStylePrimary), @(CW3FluentButtonStyleSecondary), @(CW3FluentButtonStyleSecondary)]
            actions:@[^{
                int64_t amt = [DS3Config shared].goldOverrideOn ? [DS3Config shared].goldTarget : 8000LL;
                NSString *r = [[DS3Exploits shared] injectGoldNow:amt];
                [weakSelf toast:@"Bơm vàng trận" detail:r error:![r hasPrefix:@"Đã bơm vàng"]];
            }, ^{
                long long v = (long long)[[CW3Hooks shared] ds3ReadAdventureBonus];
                [weakSelf toast:@"Bonus Thám Hiểm" detail:[CW3FluentPage formatValue:(double)v step:1 unit:nil] error:(v < 0)];
            }, ^{
                long long v = (long long)[[CW3Hooks shared] ds3ReadAdventureEarned];
                [weakSelf toast:@"Vàng Kiếm Trong Trận" detail:[CW3FluentPage formatValue:(double)v step:1 unit:nil] error:(v < 0)];
            }]];

    [p addToggle:@"Tự Dò Trần Vàng Theo Từng Màn" desc:@"Thắng đủ → tự tăng bước; bị từ chối → khóa trần cao nhất." value:d.autoCalOn
        onChange:^(BOOL on) {
            DS3Config *dd = [DS3Config shared];
            dd.autoCalOn = on;
            if (on) dd.goldOverrideOn = YES;
            [weakSelf scheduleSave];
        }];
    [p addNumberInput:@"Bước Tăng Khi Dò Trần" desc:nil min:1 max:2147483647 allowDecimal:NO value:d.autoCalStep unit:@""
             onChange:^(double v) { [DS3Config shared].autoCalStep = (NSInteger)llround(v); [weakSelf scheduleSave]; }];
    [p addNumberInput:@"Trần Tối Đa Khi Dò" desc:nil min:1 max:2147483647 allowDecimal:NO value:d.autoCalMax unit:@""
             onChange:^(double v) { [DS3Config shared].autoCalMax = (int64_t)llround(v); [weakSelf scheduleSave]; }];
    self.capsStatusView = [p addTextConsole:[[DS3Exploits shared] stageCapsText] height:68.0];
    [p addButtonRow:@[@"Xóa Trần", @"Copy Lịch Sử Thưởng"]
             styles:@[@(CW3FluentButtonStyleDanger), @(CW3FluentButtonStyleSecondary)]
            actions:@[^{ [[DS3Config shared] clearCaps]; [weakSelf refreshLiveTelemetry]; [weakSelf toast:@"Trần vàng" detail:@"Đã xóa toàn bộ trần đã học" error:NO]; },
                      ^{
                          NSString *hist = [[[DS3Exploits shared] history] componentsJoinedByString:@"\n"];
                          [UIPasteboard generalPasteboard].string = hist;
                          [weakSelf toast:@"Lịch sử" detail:(hist.length ? @"Đã sao chép vào clipboard" : @"Chưa có lịch sử") error:(hist.length == 0)];
                      }]];

    [p addSection:@"Thời Gian Trận & Gửi Lại Gói Thắng (Thám Hiểm)" subtitle:nil];
    [p addToggle:@"Tăng Thời Gian Trận (Playtime Boost)" desc:@"Chỉ nâng bộ đếm thời gian đi lên, tránh bị server đánh rớt vì thắng quá nhanh." value:d.playtimeBoostOn
        onChange:^(BOOL on) { [DS3Config shared].playtimeBoostOn = on; [weakSelf scheduleSave]; }];
    [p addNumberInput:@"Hệ Số Thời Gian Trận" desc:nil min:1 max:INFINITY allowDecimal:YES value:d.playtimeMult unit:@"×"
             onChange:^(double v) { [DS3Config shared].playtimeMult = v; [weakSelf scheduleSave]; }];
    [p addToggle:@"Tự Thử Tăng Thời Gian ×4 Khi Bị Từ Chối" desc:@"Tự kích hoạt cho trận tiếp theo khi server trả delta = 0." value:d.playtimeProbeOn
        onChange:^(BOOL on) { [DS3Config shared].playtimeProbeOn = on; [weakSelf scheduleSave]; }];
    [p addButtonRow:@[@"Gửi Lại Thắng ×3", @"×5", @"×10"]
             styles:@[@(CW3FluentButtonStyleWarning), @(CW3FluentButtonStyleWarning), @(CW3FluentButtonStyleDanger)]
            actions:@[^{ if (![[DS3Exploits shared] hasWinPayload]) { [weakSelf toast:@"Chưa có gói thắng" detail:@"Hãy hoàn thành 1 trận Thám Hiểm trước" error:YES]; return; } [[DS3Exploits shared] spamWin:3]; [weakSelf toast:@"Gửi lại thắng" detail:@"Đã xếp hàng ×3" error:NO]; },
                      ^{ if (![[DS3Exploits shared] hasWinPayload]) { [weakSelf toast:@"Chưa có gói thắng" detail:@"Hãy hoàn thành 1 trận Thám Hiểm trước" error:YES]; return; } [[DS3Exploits shared] spamWin:5]; [weakSelf toast:@"Gửi lại thắng" detail:@"Đã xếp hàng ×5" error:NO]; },
                      ^{ if (![[DS3Exploits shared] hasWinPayload]) { [weakSelf toast:@"Chưa có gói thắng" detail:@"Hãy hoàn thành 1 trận Thám Hiểm trước" error:YES]; return; } [[DS3Exploits shared] spamWin:10]; [weakSelf toast:@"Gửi lại thắng" detail:@"Đã xếp hàng ×10" error:NO]; }]];
    [p addToggle:@"Tự Động Burst Gói Thắng Sau Khi Clear" desc:@"Thử nghiệm: tự gửi lại khung thắng sau mỗi lần nhận thưởng." value:d.burstOn
        onChange:^(BOOL on) { [DS3Config shared].burstOn = on; [weakSelf scheduleSave]; }];
    [p addNumberInput:@"Số Lần Burst" desc:nil min:1 max:INFINITY allowDecimal:NO value:d.burstCount unit:@" lần"
             onChange:^(double v) { [DS3Config shared].burstCount = (NSInteger)llround(v); [weakSelf scheduleSave]; }];
    [p addNumberInput:@"Khoảng Cách Burst" desc:nil min:0 max:INFINITY allowDecimal:NO value:d.burstIntervalMs unit:@" ms"
             onChange:^(double v) { [DS3Config shared].burstIntervalMs = (NSInteger)llround(v); [weakSelf scheduleSave]; }];

    [p addSection:@"Buff Điểm — Công Thành Đá Xanh (Siege)"
             subtitle:@"Hỗ trợ 64-bit tới 9,990,000,000 (ghi cả điểm trận + attkscore). Nhập số rồi bấm Buff."];
    [p addPicker:@"Mức Điểm Nhanh (CW3)" desc:nil
         options:@[@"Tắt", @"100 Triệu", @"1 Tỉ", @"2 Tỉ", @"9.99 Tỉ"]
   selectedIndex:(c.scoreBoostMode >= 0 && c.scoreBoostMode <= 4) ? c.scoreBoostMode : 0
        onChange:^(NSInteger idx) { [CW3Config shared].scoreBoostMode = idx; [weakSelf scheduleSave]; }];
    [p addToggle:@"Ghim Điểm Công Thành (Siege)" desc:@"Ưu tiên cao hơn mức nhanh và giữ qua màn kết quả." value:d.scoreOn
        onChange:^(BOOL on) { [DS3Config shared].scoreOn = on; [weakSelf scheduleSave]; }];
    [p addNumberInput:@"Điểm Công Thành (Siege)" desc:@"Nhập chính xác số điểm muốn buff rồi bấm Buff."
                  min:0 max:9000000000000000 allowDecimal:NO value:d.scoreTarget unit:@""
          actionTitle:@"Buff" actionStyle:CW3FluentButtonStylePrimary
             onChange:^(double v) { [DS3Config shared].scoreTarget = (int64_t)llround(v); [weakSelf scheduleSave]; }
             onAction:^(double v) {
                 int64_t val = (int64_t)llround(v);
                 [CW3Config shared].scoreBoostMode = 0;
                 [DS3Config shared].scoreTarget = val;
                 [DS3Config shared].scoreOn = YES;
                 [[CW3Config shared] save];
                 [[DS3Config shared] save];
                 BOOL ok = [[DS3Exploits shared] applyScoreNow];
                 NSString *f = [CW3FluentPage formatValue:(double)val step:1 unit:nil];
                 [weakSelf toast:@"Buff điểm Siege"
                          detail:(ok ? [NSString stringWithFormat:@"Đã buff %@", f]
                                     : [NSString stringWithFormat:@"Đã lưu & ghim %@ — vào Công Thành (Siege) để áp", f])
                           error:!ok];
             }];

    [p addSection:@"Buff Điểm — Raid (Đột Kích PvP · 3 Mục)"
             subtitle:@"Cơ chế điểm Raid gồm 3 mục riêng — nhập đủ cả 3 rồi bấm Buff."];
    [p addToggle:@"Ghim 3 Mục Điểm Raid (Giữ Qua Kết Quả)" desc:@"Ghi liên tục trên RAM và viết lại phản hồi JSON khi bật." value:d.raidScoreOn
        onChange:^(BOOL on) { [DS3Config shared].raidScoreOn = on; [weakSelf scheduleSave]; }];
    [p addNumberInput:@"Existing Score (Điểm Sẵn Có)" desc:nil min:0 max:2147483647 allowDecimal:NO value:d.raidExistingScore unit:@""
             onChange:^(double v) { [DS3Config shared].raidExistingScore = (int64_t)llround(v); [weakSelf scheduleSave]; }];
    [p addNumberInput:@"Acquired Score (Điểm Đạt Được)" desc:nil min:0 max:2147483647 allowDecimal:NO value:d.raidAcquiredScore unit:@""
             onChange:^(double v) { [DS3Config shared].raidAcquiredScore = (int64_t)llround(v); [weakSelf scheduleSave]; }];
    [p addNumberInput:@"Current Score (Điểm Hiện Tại)" desc:nil min:0 max:2147483647 allowDecimal:NO value:d.raidCurrentScore unit:@""
             onChange:^(double v) { [DS3Config shared].raidCurrentScore = (int64_t)llround(v); [weakSelf scheduleSave]; }];
    [p addButton:@"Buff Điểm Raid (3 Mục)" desc:@"Áp dụng ngay Existing / Acquired / Current Score cho Raid."
           style:CW3FluentButtonStylePrimary
           onTap:^{
               [weakSelf.fluentWindow endEditing:YES];
               DS3Config *dd = [DS3Config shared];
               dd.raidScoreOn = YES;
               [dd save];
               BOOL ok = [[DS3Exploits shared] applyRaidScoreNow];
               NSString *detail = [NSString stringWithFormat:@"Exist %@ · Acq %@ · Cur %@",
                                   [CW3FluentPage formatValue:(double)dd.raidExistingScore step:1 unit:nil],
                                   [CW3FluentPage formatValue:(double)dd.raidAcquiredScore step:1 unit:nil],
                                   [CW3FluentPage formatValue:(double)dd.raidCurrentScore step:1 unit:nil]];
               [weakSelf toast:(ok ? @"Đã buff điểm Raid" : @"Chưa sẵn sàng (GameState)") detail:detail error:!ok];
           }];

    [p addSection:@"Buff Điểm — Team Battle (Đấu Đội · 3 Mục)"
             subtitle:@"Cơ chế điểm Team Battle gồm 3 mục riêng — nhập đủ cả 3 rồi bấm Buff."];
    [p addToggle:@"Ghim 3 Mục Điểm Team Battle (Giữ Qua Kết Quả)" desc:@"Ghi liên tục trên RAM và viết lại phản hồi JSON khi bật." value:d.teamScoreOn
        onChange:^(BOOL on) { [DS3Config shared].teamScoreOn = on; [weakSelf scheduleSave]; }];
    [p addNumberInput:@"Existing Score (Điểm Sẵn Có)" desc:nil min:0 max:2147483647 allowDecimal:NO value:d.teamExistingScore unit:@""
             onChange:^(double v) { [DS3Config shared].teamExistingScore = (int64_t)llround(v); [weakSelf scheduleSave]; }];
    [p addNumberInput:@"Acquired Score (Điểm Đạt Được)" desc:nil min:0 max:2147483647 allowDecimal:NO value:d.teamAcquiredScore unit:@""
             onChange:^(double v) { [DS3Config shared].teamAcquiredScore = (int64_t)llround(v); [weakSelf scheduleSave]; }];
    [p addNumberInput:@"Current Score (Điểm Hiện Tại)" desc:nil min:0 max:2147483647 allowDecimal:NO value:d.teamCurrentScore unit:@""
             onChange:^(double v) { [DS3Config shared].teamCurrentScore = (int64_t)llround(v); [weakSelf scheduleSave]; }];
    [p addButton:@"Buff Điểm Team Battle (3 Mục)" desc:@"Áp dụng ngay Existing / Acquired / Current Score cho Team Battle."
           style:CW3FluentButtonStylePrimary
           onTap:^{
               [weakSelf.fluentWindow endEditing:YES];
               DS3Config *dd = [DS3Config shared];
               dd.teamScoreOn = YES;
               [dd save];
               BOOL ok = [[DS3Exploits shared] applyTeamBattleScoreNow];
               NSString *detail = [NSString stringWithFormat:@"Exist %@ · Acq %@ · Cur %@",
                                   [CW3FluentPage formatValue:(double)dd.teamExistingScore step:1 unit:nil],
                                   [CW3FluentPage formatValue:(double)dd.teamAcquiredScore step:1 unit:nil],
                                   [CW3FluentPage formatValue:(double)dd.teamCurrentScore step:1 unit:nil]];
               [weakSelf toast:(ok ? @"Đã buff điểm Team Battle" : @"Chưa sẵn sàng (GameState)") detail:detail error:!ok];
           }];

    [p addSection:@"Buff Điểm — Chế Độ Xạ Thủ (Gunner Mode)"
             subtitle:@"Áp dụng cho Chiến Dịch Xạ Thủ, Xạ Thủ Đột Kích & Đấu Trường Xạ Thủ (tối đa int32: 2,147,483,647)."];
    [p addToggle:@"Ghim Điểm Chế Độ Xạ Thủ (Gunner)" desc:@"Tự ghim điểm trong và sau trận Xạ Thủ." value:d.gunnerScoreOn
        onChange:^(BOOL on) { [DS3Config shared].gunnerScoreOn = on; [weakSelf scheduleSave]; }];
    [p addNumberInput:@"Điểm Chế Độ Xạ Thủ (Gunner)" desc:@"Nhập số điểm muốn buff rồi bấm Buff."
                  min:0 max:2147483647 allowDecimal:NO value:d.gunnerScoreTarget unit:@""
          actionTitle:@"Buff" actionStyle:CW3FluentButtonStylePrimary
             onChange:^(double v) { [DS3Config shared].gunnerScoreTarget = (int64_t)llround(v); [weakSelf scheduleSave]; }
             onAction:^(double v) {
                 int64_t val = (int64_t)llround(v);
                 [DS3Config shared].gunnerScoreTarget = val;
                 [DS3Config shared].gunnerScoreOn = YES;
                 [[DS3Config shared] save];
                 BOOL ok = [[DS3Exploits shared] applyGunnerScoreNow];
                 NSString *f = [CW3FluentPage formatValue:(double)val step:1 unit:nil];
                 [weakSelf toast:@"Buff điểm Xạ Thủ"
                          detail:(ok ? [NSString stringWithFormat:@"Đã buff %@", f]
                                     : [NSString stringWithFormat:@"Đã lưu & ghim %@ — vào chế độ Xạ Thủ để áp", f])
                           error:!ok];
             }];

    [p addSection:@"Chiến Dịch Xạ Thủ (Gunner) — Số Quái Hạ Gục" subtitle:nil];
    [p addToggle:@"Ghi Đè Số Kill Chiến Dịch Xạ Thủ" desc:nil value:d.gunnerKillsOn
        onChange:^(BOOL on) { [DS3Config shared].gunnerKillsOn = on; [weakSelf scheduleSave]; }];
    [p addNumberInput:@"Số Quái Hạ Gục (Kills)" desc:nil min:0 max:2147483647 allowDecimal:NO value:d.gunnerKills unit:@""
          actionTitle:@"Áp dụng" actionStyle:CW3FluentButtonStyleSecondary
             onChange:^(double v) { [DS3Config shared].gunnerKills = (NSInteger)llround(v); [weakSelf scheduleSave]; }
             onAction:^(double v) {
                 [DS3Config shared].gunnerKills = (NSInteger)llround(v);
                 [[DS3Config shared] save];
                 BOOL ok = [[DS3Exploits shared] applyGunnerKillsNow];
                 [weakSelf toast:@"Chiến Dịch Xạ Thủ" detail:(ok ? @"Đã ghi số kill" : @"Hãy vào Chiến Dịch Xạ Thủ trước") error:!ok];
             }];

    [p addSection:@"Tháp Vô Tận (Tầng Xạ Thủ & Tầng Quân Đoàn)" subtitle:nil];
    [p addToggle:@"Ghi Đè Số Tầng Tháp Vô Tận" desc:@"Tự ghim qua cả màn hình đếm ngược kết quả." value:d.towerFloorOn
        onChange:^(BOOL on) { [DS3Config shared].towerFloorOn = on; [weakSelf scheduleSave]; }];
    [p addNumberInput:@"Số Tầng Mục Tiêu" desc:nil min:0 max:2147483647 allowDecimal:NO value:d.towerFloor unit:@" tầng"
          actionTitle:@"Áp dụng" actionStyle:CW3FluentButtonStyleSecondary
             onChange:^(double v) { [DS3Config shared].towerFloor = (NSInteger)llround(v); [weakSelf scheduleSave]; }
             onAction:^(double v) {
                 [DS3Config shared].towerFloor = (NSInteger)llround(v);
                 [[DS3Config shared] save];
                 BOOL ok = [[DS3Exploits shared] applyTowerFloorNow];
                 [weakSelf toast:@"Tháp Vô Tận" detail:(ok ? @"Đã ghi số tầng" : @"Hãy vào Tháp Vô Tận trước") error:!ok];
             }];

    [p addSection:@"Săn Boss Đội (Team Raid)" subtitle:nil];
    [p addToggle:@"Ghi Đè Tiến Độ Bước Boss (curstep)" desc:nil value:d.raidStepOn
        onChange:^(BOOL on) { [DS3Config shared].raidStepOn = on; [weakSelf scheduleSave]; }];
    [p addNumberInput:@"Bước Boss Mục Tiêu" desc:nil min:0 max:2147483647 allowDecimal:NO value:d.raidStepTarget unit:@""
             onChange:^(double v) { [DS3Config shared].raidStepTarget = (int64_t)llround(v); [weakSelf scheduleSave]; }];
    [p addToggle:@"Ghi Đè Mã Đợt Boss (stg_seq — Thử Nghiệm)" desc:nil value:d.raidSeqOn
        onChange:^(BOOL on) { [DS3Config shared].raidSeqOn = on; [weakSelf scheduleSave]; }];
    [p addNumberInput:@"Mã Đợt Boss (stg_seq)" desc:nil min:0 max:2147483647 allowDecimal:NO value:d.raidSeqValue unit:@""
          actionTitle:@"Áp dụng" actionStyle:CW3FluentButtonStyleSecondary
             onChange:^(double v) { [DS3Config shared].raidSeqValue = (int64_t)llround(v); [weakSelf scheduleSave]; }
             onAction:^(double v) {
                 [DS3Config shared].raidSeqValue = (int64_t)llround(v);
                 [[DS3Config shared] save];
                 BOOL ok = [[DS3Exploits shared] applyRaidSeqNow];
                 [weakSelf toast:@"Mã đợt Boss" detail:(ok ? @"Đã ghi mã đợt" : @"Chưa ở trong trận Săn Boss Đội") error:!ok];
             }];
}

#pragma mark - Tab 6: Loot & Ví

- (void)buildLootWalletPage:(CW3FluentPage *)p {
    CW3Config *c = [CW3Config shared];
    DS3Config *d = [DS3Config shared];
    __weak typeof(self) weakSelf = self;

    [p addSection:@"5 Ô Vật Phẩm Rơi Trong Trận" subtitle:@"Tự lọc an toàn theo từng chế độ: Siege nhận ô 1–4; Chiến Dịch Xạ Thủ nhận ô 1, 3, 4, 5."];
    [p addButton:@"Bật Test Siege (5 Đá Xanh/Trận + Tự Dò)" desc:@"Tự bật ghi đè ô Đá Xanh = 5 và tự dò ngưỡng server (ăn ×2 / chặn ÷2)." style:CW3FluentButtonStylePrimary onTap:^{
        DS3Config *dd = [DS3Config shared];
        dd.dropOverrideOn = YES;
        dd.slotCrystal = YES;
        dd.dropAmount1 = 5;
        dd.dropAutoOn = YES;
        dd.autoLogOn = YES;
        dd.netRingOn = YES;
        [dd save];
        [weakSelf rebuildTab];
        [weakSelf toast:@"Test Đá Xanh" detail:@"Đã bật 5 đá xanh/trận + tự dò ngưỡng" error:NO];
    }];
    [p addPicker:@"Mức Cộng Nhanh (CW3)" desc:nil
         options:@[@"Tắt", @"+1", @"+3", @"+5", @"+20"]
   selectedIndex:(c.dropAmountIdx >= 0 && c.dropAmountIdx <= 4) ? c.dropAmountIdx : 0
        onChange:^(NSInteger idx) { [CW3Config shared].dropAmountIdx = idx; [weakSelf scheduleSave]; }];
    [p addToggle:@"Ghi Đè Số Lượng Từng Ô (Ưu Tiên Cao)" desc:@"Dùng số lượng riêng của từng ô bên dưới." value:d.dropOverrideOn
        onChange:^(BOOL on) { [DS3Config shared].dropOverrideOn = on; [weakSelf scheduleSave]; }];
    [p addToggle:@"Tự Dò Ngưỡng Đá Xanh (Ăn ×2 / Chặn ÷2)" desc:@"Theo dõi biến động ví đá xanh sau trận Siege." value:d.dropAutoOn
        onChange:^(BOOL on) { [DS3Config shared].dropAutoOn = on; [weakSelf scheduleSave]; }];
    [p addToggle:@"Mở Rộng Sang Raid / Team Battle / Cướp Bóc" desc:@"Thử nghiệm ghi ô 1–4 cho Raid, Team Battle & Cướp Bóc." value:d.dropExtraModesOn
        onChange:^(BOOL on) { [DS3Config shared].dropExtraModesOn = on; [weakSelf scheduleSave]; }];

    [p addToggle:@"Ô 1 — Rương Vàng (×100/đơn vị)" desc:@"Dùng cho Siege & Chiến Dịch Xạ Thủ." value:d.slotGoldBox
        onChange:^(BOOL on) { [DS3Config shared].slotGoldBox = on; [CW3Config shared].dropSlot0Gold = on; [weakSelf scheduleSave]; }];
    [p addNumberInput:@"Số Lượng Ô 1 (Rương Vàng)" desc:nil min:0 max:21474836 allowDecimal:NO value:d.dropAmount0 unit:@""
             onChange:^(double v) { [DS3Config shared].dropAmount0 = (NSInteger)llround(v); [weakSelf scheduleSave]; }];

    [p addToggle:@"Ô 2 — Đá Xanh (Crystal)" desc:@"Chỉ Siege (tự bỏ qua khi ở Chiến Dịch Xạ Thủ)." value:d.slotCrystal
        onChange:^(BOOL on) { [DS3Config shared].slotCrystal = on; [CW3Config shared].dropSlot1Crystal = on; [weakSelf scheduleSave]; }];
    [p addNumberInput:@"Số Lượng Ô 2 (Đá Xanh)" desc:nil min:0 max:2147483647 allowDecimal:NO value:d.dropAmount1 unit:@""
             onChange:^(double v) { [DS3Config shared].dropAmount1 = (NSInteger)llround(v); [weakSelf scheduleSave]; }];

    [p addToggle:@"Ô 3 — Vật Phẩm Phụ #1" desc:@"Dùng cho Siege & Chiến Dịch Xạ Thủ." value:d.slotDrop3
        onChange:^(BOOL on) { [DS3Config shared].slotDrop3 = on; [CW3Config shared].dropSlot2Item3 = on; [weakSelf scheduleSave]; }];
    [p addNumberInput:@"Số Lượng Ô 3" desc:nil min:0 max:2147483647 allowDecimal:NO value:d.dropAmount2 unit:@""
             onChange:^(double v) { [DS3Config shared].dropAmount2 = (NSInteger)llround(v); [weakSelf scheduleSave]; }];

    [p addToggle:@"Ô 4 — Vật Phẩm Phụ #2" desc:@"Dùng cho Siege & Chiến Dịch Xạ Thủ." value:d.slotDrop4
        onChange:^(BOOL on) { [DS3Config shared].slotDrop4 = on; [CW3Config shared].dropSlot3Item4 = on; [weakSelf scheduleSave]; }];
    [p addNumberInput:@"Số Lượng Ô 4" desc:nil min:0 max:2147483647 allowDecimal:NO value:d.dropAmount3 unit:@""
             onChange:^(double v) { [DS3Config shared].dropAmount3 = (NSInteger)llround(v); [weakSelf scheduleSave]; }];

    [p addToggle:@"Ô 5 — Mảnh Xạ Thủ (Gunner Piece)" desc:@"Chỉ Chiến Dịch Xạ Thủ (tự bỏ qua ở Siege)." value:d.slotGunnerPiece
        onChange:^(BOOL on) { [DS3Config shared].slotGunnerPiece = on; [CW3Config shared].dropSlot4Piece = on; [weakSelf scheduleSave]; }];
    [p addNumberInput:@"Số Lượng Ô 5 (Mảnh Xạ Thủ)" desc:nil min:0 max:2147483647 allowDecimal:NO value:d.dropAmount4 unit:@""
             onChange:^(double v) { [DS3Config shared].dropAmount4 = (NSInteger)llround(v); [weakSelf scheduleSave]; }];

    [p addButton:@"Bơm Ngay Vật Phẩm Đã Bật (Trận Này)" desc:nil style:CW3FluentButtonStylePrimary onTap:^{
        NSString *r = [DS3Config shared].dropOverrideOn ? [[DS3Exploits shared] injectDropsNow] : [[CW3Hooks shared] injectBattleDropsNow];
        BOOL err = ([r rangeOfString:@"đã bơm"].location == NSNotFound && [r rangeOfString:@"Đã bơm"].location == NSNotFound);
        [weakSelf toast:@"Vật phẩm rơi" detail:r error:err];
    }];

    [p addSection:@"Bypass Ví, Tim & Điểm Ngày (Chỉ Hiển Thị Client)" subtitle:@"Sửa phản hồi JSON và ghim bộ nhớ trên máy — số dư thật trên server không thay đổi."];
    [p addButtonRow:@[@"Bật Full Bypass", @"Tắt Toàn Bộ Bypass"]
             styles:@[@(CW3FluentButtonStyleWarning), @(CW3FluentButtonStyleSecondary)]
            actions:@[^{ [[DS3Exploits shared] enableBypassPreset]; [weakSelf rebuildTab]; [weakSelf toast:@"Full Bypass" detail:@"Đã ghim ví, tim, điểm ngày, điểm xếp hạng" error:NO]; },
                      ^{ [[DS3Exploits shared] disableBypass]; [weakSelf rebuildTab]; [weakSelf toast:@"Bypass" detail:@"Đã tắt toàn bộ & đặt lại mốc ví" error:NO]; }]];

    [p addToggle:@"Bypass Ví Tiền (Vàng / Đá Xanh / Đá Tím)" desc:nil value:d.walletBypassOn
        onChange:^(BOOL on) {
            DS3Config *dd = [DS3Config shared];
            dd.walletBypassOn = on;
            if (on) { dd.autoCalOn = NO; dd.dropAutoOn = NO; }
            [weakSelf scheduleSave];
        }];
    [p addNumberInput:@"Mục Tiêu Vàng Ví" desc:nil min:0 max:2147483647 allowDecimal:NO value:d.walletGoldTarget unit:@""
          actionTitle:@"Áp dụng" actionStyle:CW3FluentButtonStyleWarning
             onChange:^(double v) { [DS3Config shared].walletGoldTarget = (int64_t)llround(v); [weakSelf scheduleSave]; }
             onAction:^(double v) {
                 [DS3Config shared].walletGoldTarget = (int64_t)llround(v);
                 [DS3Config shared].walletBypassOn = YES;
                 [[DS3Config shared] save];
                 NSString *r = [[DS3Exploits shared] applyWalletBypassNow];
                 [weakSelf refreshLiveTelemetry];
                 [weakSelf toast:@"Ví vàng" detail:r error:([r rangeOfString:@"unavailable"].location != NSNotFound)];
             }];
    [p addNumberInput:@"Mục Tiêu Đá Xanh Ví" desc:nil min:0 max:2147483647 allowDecimal:NO value:d.walletGreenTarget unit:@""
          actionTitle:@"Áp dụng" actionStyle:CW3FluentButtonStyleSuccess
             onChange:^(double v) { [DS3Config shared].walletGreenTarget = (int64_t)llround(v); [weakSelf scheduleSave]; }
             onAction:^(double v) {
                 [DS3Config shared].walletGreenTarget = (int64_t)llround(v);
                 [DS3Config shared].walletBypassOn = YES;
                 [[DS3Config shared] save];
                 NSString *r = [[DS3Exploits shared] applyWalletBypassNow];
                 [weakSelf refreshLiveTelemetry];
                 [weakSelf toast:@"Ví đá xanh" detail:r error:([r rangeOfString:@"unavailable"].location != NSNotFound)];
             }];
    [p addNumberInput:@"Mục Tiêu Đá Tím Ví" desc:nil min:0 max:2147483647 allowDecimal:NO value:d.walletPurpleTarget unit:@""
          actionTitle:@"Áp dụng" actionStyle:CW3FluentButtonStylePrimary
             onChange:^(double v) { [DS3Config shared].walletPurpleTarget = (int64_t)llround(v); [weakSelf scheduleSave]; }
             onAction:^(double v) {
                 [DS3Config shared].walletPurpleTarget = (int64_t)llround(v);
                 [DS3Config shared].walletBypassOn = YES;
                 [[DS3Config shared] save];
                 NSString *r = [[DS3Exploits shared] applyWalletBypassNow];
                 [weakSelf refreshLiveTelemetry];
                 [weakSelf toast:@"Ví đá tím" detail:r error:([r rangeOfString:@"unavailable"].location != NSNotFound)];
             }];
    [p addButtonRow:@[@"Vàng 99.9M", @"Đá Xanh 99K", @"Đá Tím 999K"]
             styles:@[@(CW3FluentButtonStyleWarning), @(CW3FluentButtonStyleSuccess), @(CW3FluentButtonStylePrimary)]
            actions:@[^{ [DS3Config shared].walletGoldTarget = 99999999LL; [[DS3Config shared] save]; NSString *r = [[DS3Exploits shared] applyWalletBypassNow]; [weakSelf rebuildTab]; [weakSelf toast:@"Ví vàng" detail:r error:([r rangeOfString:@"unavailable"].location != NSNotFound)]; },
                      ^{ [DS3Config shared].walletGreenTarget = 99999LL; [[DS3Config shared] save]; NSString *r = [[DS3Exploits shared] applyWalletBypassNow]; [weakSelf rebuildTab]; [weakSelf toast:@"Ví đá xanh" detail:r error:([r rangeOfString:@"unavailable"].location != NSNotFound)]; },
                      ^{ [DS3Config shared].walletPurpleTarget = 999999LL; [[DS3Config shared] save]; NSString *r = [[DS3Exploits shared] applyWalletBypassNow]; [weakSelf rebuildTab]; [weakSelf toast:@"Ví đá tím" detail:r error:([r rangeOfString:@"unavailable"].location != NSNotFound)]; }]];
    self.walletStatusLabel = [p addParagraph:@"Ví Hiện Tại" body:[[DS3Exploits shared] walletReport] mono:YES];

    [p addToggle:@"Bypass Tim / Thể Lực (MỚI — IDA)" desc:@"Ghim biến thể lực heartcnt trên máy (chỉ hiển thị client)." value:d.heartBypassOn
        onChange:^(BOOL on) { [DS3Config shared].heartBypassOn = on; [weakSelf scheduleSave]; }];
    [p addNumberInput:@"Số Tim / Thể Lực" desc:nil min:0 max:2147483647 allowDecimal:NO value:d.heartTarget unit:@" tim"
          actionTitle:@"Áp dụng" actionStyle:CW3FluentButtonStyleSecondary
             onChange:^(double v) { [DS3Config shared].heartTarget = (int64_t)llround(v); [weakSelf scheduleSave]; }
             onAction:^(double v) {
                 [DS3Config shared].heartTarget = (int64_t)llround(v);
                 [DS3Config shared].heartBypassOn = YES;
                 [[DS3Config shared] save];
                 NSString *r = [[DS3Exploits shared] applyHeartBypassNow];
                 [weakSelf toast:@"Tim / Thể lực" detail:r error:([r rangeOfString:@"chưa sẵn sàng"].location != NSNotFound)];
             }];

    [p addToggle:@"Bypass Điểm Thử Thách Hàng Ngày & Nhiệm Vụ" desc:nil value:d.dailyBypassOn
        onChange:^(BOOL on) { [DS3Config shared].dailyBypassOn = on; [weakSelf scheduleSave]; }];
    [p addNumberInput:@"Điểm Thử Thách Hàng Ngày" desc:nil min:0 max:2147483647 allowDecimal:NO value:d.dailyPointTarget unit:@""
          actionTitle:@"Áp dụng" actionStyle:CW3FluentButtonStylePrimary
             onChange:^(double v) { [DS3Config shared].dailyPointTarget = (int64_t)llround(v); [weakSelf scheduleSave]; }
             onAction:^(double v) {
                 [DS3Config shared].dailyBypassOn = YES;
                 [DS3Config shared].dailyPointTarget = (int64_t)llround(v);
                 [[DS3Config shared] save];
                 NSString *r = [[DS3Exploits shared] applyDailyBypassNow];
                 [weakSelf refreshLiveTelemetry];
                 [weakSelf toast:@"Điểm ngày" detail:r error:([r rangeOfString:@"unavailable"].location != NSNotFound)];
             }];
    self.dailyStatusLabel = [p addParagraph:@"Điểm Thử Thách Ngày" body:[[DS3Exploits shared] dailyReport] mono:YES];

    [p addButton:@"Mở Khóa 3 Sao Toàn Bộ Bản Đồ (Local)" desc:@"Đặt tối đa 3 sao cho 20 chương × 10 màn × 3 độ khó trên máy." style:CW3FluentButtonStyleSuccess onTap:^{
        int n = [[DS3Exploits shared] unlockAllStars];
        [weakSelf toast:@"Mở sao bản đồ" detail:(n > 0 ? [NSString stringWithFormat:@"Đã mở %d ô sao (local)", n] : @"Tất cả đã đạt 3 sao") error:(n == 0)];
    }];
}

#pragma mark - Tab 7: Nâng Cao

- (void)buildAdvancedPage:(CW3FluentPage *)p {
    CW3Config *c = [CW3Config shared];
    DS3Config *d = [DS3Config shared];
    __weak typeof(self) weakSelf = self;

    [p addSection:@"Tốc Độ Game, FPS & Camera" subtitle:nil];
    [p addNumberInput:@"Tốc Độ Game" desc:@"Tua nhanh logic chiến đấu (không giới hạn; quá cao có thể gây lag/treo)." min:1 max:INFINITY allowDecimal:YES value:c.gameSpeed unit:@"×"
             onChange:^(double v) { [CW3Config shared].gameSpeed = (float)v; [weakSelf scheduleSave]; }];
    [p addNumberInput:@"Thu Phóng Camera" desc:nil min:0.1 max:INFINITY allowDecimal:YES value:c.cameraZoom unit:@"×"
             onChange:^(double v) { [CW3Config shared].cameraZoom = (float)v; [weakSelf scheduleSave]; }];
    [p addNumberInput:@"Phóng To Quân Đồng Minh" desc:nil min:0.1 max:INFINITY allowDecimal:YES value:c.allyVisualScale unit:@"×"
             onChange:^(double v) { [CW3Config shared].allyVisualScale = (float)v; [weakSelf scheduleSave]; }];
    [p addPicker:@"Giới Hạn FPS" desc:nil
         options:@[@"Mặc Định (30 FPS)", @"60 FPS", @"120 FPS"]
   selectedIndex:(c.targetFps == 120 ? 2 : (c.targetFps == 60 ? 1 : 0))
        onChange:^(NSInteger idx) { [CW3Config shared].targetFps = (idx == 2 ? 120 : (idx == 1 ? 60 : 0)); [weakSelf scheduleSave]; }];
    [p addButton:@"Đặt Lại Camera (1.0×)" desc:nil style:CW3FluentButtonStyleSecondary onTap:^{
        [[CW3Hooks shared] resetCameraZoom];
        [weakSelf rebuildTab];
        [weakSelf toast:@"Camera" detail:@"Đã trả về 1.0×" error:NO];
    }];
    [p addToggle:@"Bỏ Qua Hoạt Ảnh (Skip Animation)" desc:@"Tăng tốc hoạt ảnh không lặp." value:c.skipAnimation
        onChange:^(BOOL on) { [CW3Config shared].skipAnimation = on; [weakSelf scheduleSave]; }];
    [p addToggle:@"Quái Tí Hon (0.4×)" desc:@"Thu nhỏ kích thước hiển thị lính địch." value:c.miniEnemies
        onChange:^(BOOL on) { [CW3Config shared].miniEnemies = on; [weakSelf scheduleSave]; }];

    [p addSection:@"Thám Hiểm — Giả Mạo Màn & Tham Số Gói Thắng" subtitle:@"Chỉ áp dụng trong Thám Hiểm (Adventure). Thử nghiệm trên tài khoản phụ."];
    [p addToggle:@"Giả Mạo Màn Gửi Lên Server (Stage Spoof)" desc:nil value:d.stageSpoofOn
        onChange:^(BOOL on) { [DS3Config shared].stageSpoofOn = on; [weakSelf scheduleSave]; }];
    [p addNumberInput:@"Màn Gửi Lên" desc:nil min:1 max:2147483647 allowDecimal:NO value:d.stageSpoofValue unit:@""
             onChange:^(double v) { [DS3Config shared].stageSpoofValue = (NSInteger)llround(v); [weakSelf scheduleSave]; }];
    [p addToggle:@"Ép Màn Kế Tiếp Local (Expected Stage)" desc:@"Giữ đồng bộ kiểm tra local (expected+1 == input_stage)." value:d.expectedStageOn
        onChange:^(BOOL on) { [DS3Config shared].expectedStageOn = on; [weakSelf scheduleSave]; }];
    [p addNumberInput:@"Màn Dự Kiến" desc:nil min:1 max:2147483647 allowDecimal:NO value:d.expectedStageValue unit:@""
             onChange:^(double v) { [DS3Config shared].expectedStageValue = (NSInteger)llround(v); [weakSelf scheduleSave]; }];
    [p addToggle:@"Bật Chọn Nhánh Kiểm Tra Màn (Slot 6)" desc:nil value:d.slot6On
        onChange:^(BOOL on) { [DS3Config shared].slot6On = on; [weakSelf scheduleSave]; }];
    [p addPicker:@"Nhánh Kiểm Tra Màn" desc:nil
         options:@[CW3AdventureSlot6BranchName(0), CW3AdventureSlot6BranchName(1), CW3AdventureSlot6BranchName(2)]
   selectedIndex:(d.slot6Value >= 0 && d.slot6Value <= 2) ? d.slot6Value : 0
        onChange:^(NSInteger idx) { [DS3Config shared].slot6Value = idx; [weakSelf scheduleSave]; }];
    [p addToggle:@"Bật Cờ Đảo Ngược (Slot 4)" desc:nil value:d.slot4On
        onChange:^(BOOL on) { [DS3Config shared].slot4On = on; [weakSelf scheduleSave]; }];
    [p addNumberInput:@"Giá Trị Cờ Đảo Ngược (0/1)" desc:nil min:0 max:1 allowDecimal:NO value:d.slot4Value unit:@""
             onChange:^(double v) { [DS3Config shared].slot4Value = (NSInteger)llround(v); [weakSelf scheduleSave]; }];
    [p addToggle:@"Bật Cờ Trạng Thái (Slot 5)" desc:nil value:d.slot5On
        onChange:^(BOOL on) { [DS3Config shared].slot5On = on; [weakSelf scheduleSave]; }];
    [p addNumberInput:@"Giá Trị Cờ Trạng Thái (0/1)" desc:nil min:0 max:1 allowDecimal:NO value:d.slot5Value unit:@""
             onChange:^(double v) { [DS3Config shared].slot5Value = (NSInteger)llround(v); [weakSelf scheduleSave]; }];
    [p addToggle:@"Bật Cờ Kích Hoạt (Slot 7)" desc:nil value:d.slot7On
        onChange:^(BOOL on) { [DS3Config shared].slot7On = on; [weakSelf scheduleSave]; }];
    [p addNumberInput:@"Giá Trị Slot 7" desc:nil min:0 max:2147483647 allowDecimal:NO value:d.slot7Value unit:@""
             onChange:^(double v) { [DS3Config shared].slot7Value = (NSInteger)llround(v); [weakSelf scheduleSave]; }];
    [p addToggle:@"Bật Tham Số Cộng 1 (Slot 8)" desc:nil value:d.slot8On
        onChange:^(BOOL on) { [DS3Config shared].slot8On = on; [weakSelf scheduleSave]; }];
    [p addNumberInput:@"Giá Trị Slot 8" desc:nil min:0 max:2147483647 allowDecimal:NO value:d.slot8Value unit:@""
             onChange:^(double v) { [DS3Config shared].slot8Value = (NSInteger)llround(v); [weakSelf scheduleSave]; }];
    [p addToggle:@"Bật Tham Số Mở Rộng (Slot 9)" desc:nil value:d.slot9On
        onChange:^(BOOL on) { [DS3Config shared].slot9On = on; [weakSelf scheduleSave]; }];
    [p addNumberInput:@"Giá Trị Slot 9" desc:nil min:-2147483648 max:2147483647 allowDecimal:NO value:d.slot9Value unit:@""
             onChange:^(double v) { [DS3Config shared].slot9Value = (NSInteger)llround(v); [weakSelf scheduleSave]; }];

    [p addSection:@"Thăm Dò Tham Số Gốc Theo Chế Độ" subtitle:@"Các trường nằm ngoài checksum (tự kiểm tra trên acc phụ)."];
    [p addToggle:@"Siege (Đá Xanh) — Số Đợt Quái / Kill" desc:nil value:d.mode23WaveOn
        onChange:^(BOOL on) { [DS3Config shared].mode23WaveOn = on; [weakSelf scheduleSave]; }];
    [p addNumberInput:@"Số Đợt Quái / Kill" desc:nil min:0 max:2147483647 allowDecimal:NO value:d.mode23WaveValue unit:@""
             onChange:^(double v) { [DS3Config shared].mode23WaveValue = (NSInteger)llround(v); [weakSelf scheduleSave]; }];
    [p addToggle:@"Raid / Siege / Team Battle / Cướp Bóc — Token 160" desc:nil value:d.token160On
        onChange:^(BOOL on) { [DS3Config shared].token160On = on; [weakSelf scheduleSave]; }];
    [p addNumberInput:@"Giá Trị Token 160" desc:nil min:0 max:2147483647 allowDecimal:NO value:d.token160Value unit:@""
             onChange:^(double v) { [DS3Config shared].token160Value = (NSInteger)llround(v); [weakSelf scheduleSave]; }];
    [p addToggle:@"Raid / Siege / Team Battle / Cướp Bóc — Token 170" desc:nil value:d.token170On
        onChange:^(BOOL on) { [DS3Config shared].token170On = on; [weakSelf scheduleSave]; }];
    [p addNumberInput:@"Giá Trị Token 170" desc:nil min:0 max:2147483647 allowDecimal:NO value:d.token170Value unit:@""
             onChange:^(double v) { [DS3Config shared].token170Value = (NSInteger)llround(v); [weakSelf scheduleSave]; }];
    [p addToggle:@"Xạ Thủ Đột Kích — Tham Số Phụ (p2)" desc:nil value:d.mode39FieldOn
        onChange:^(BOOL on) { [DS3Config shared].mode39FieldOn = on; [weakSelf scheduleSave]; }];
    [p addNumberInput:@"Giá Trị Phụ Xạ Thủ Đột Kích" desc:nil min:0 max:2147483647 allowDecimal:NO value:d.mode39FieldValue unit:@""
             onChange:^(double v) { [DS3Config shared].mode39FieldValue = (NSInteger)llround(v); [weakSelf scheduleSave]; }];
    [p addToggle:@"Đấu Trường Xạ Thủ — Tham Số Phụ A (p0)" desc:nil value:d.mode41FieldAOn
        onChange:^(BOOL on) { [DS3Config shared].mode41FieldAOn = on; [weakSelf scheduleSave]; }];
    [p addNumberInput:@"Giá Trị Phụ A Đấu Trường Xạ Thủ" desc:nil min:0 max:2147483647 allowDecimal:NO value:d.mode41FieldAValue unit:@""
             onChange:^(double v) { [DS3Config shared].mode41FieldAValue = (NSInteger)llround(v); [weakSelf scheduleSave]; }];
    [p addToggle:@"Đấu Trường Xạ Thủ — Tham Số Phụ B (p2)" desc:nil value:d.mode41FieldBOn
        onChange:^(BOOL on) { [DS3Config shared].mode41FieldBOn = on; [weakSelf scheduleSave]; }];
    [p addNumberInput:@"Giá Trị Phụ B Đấu Trường Xạ Thủ" desc:nil min:0 max:2147483647 allowDecimal:NO value:d.mode41FieldBValue unit:@""
             onChange:^(double v) { [DS3Config shared].mode41FieldBValue = (NSInteger)llround(v); [weakSelf scheduleSave]; }];
    [p addToggle:@"Chiến Dịch Xạ Thủ — Tham Số Gốc A (p0)" desc:nil value:d.gunnerP0On
        onChange:^(BOOL on) { [DS3Config shared].gunnerP0On = on; [weakSelf scheduleSave]; }];
    [p addNumberInput:@"Giá Trị Gốc A Xạ Thủ" desc:nil min:0 max:2147483647 allowDecimal:NO value:d.gunnerP0Value unit:@""
             onChange:^(double v) { [DS3Config shared].gunnerP0Value = (NSInteger)llround(v); [weakSelf scheduleSave]; }];
    [p addToggle:@"Chiến Dịch Xạ Thủ — Tham Số Gốc B (p2)" desc:nil value:d.gunnerP2On
        onChange:^(BOOL on) { [DS3Config shared].gunnerP2On = on; [weakSelf scheduleSave]; }];
    [p addNumberInput:@"Giá Trị Gốc B Xạ Thủ" desc:nil min:0 max:2147483647 allowDecimal:NO value:d.gunnerP2Value unit:@""
             onChange:^(double v) { [DS3Config shared].gunnerP2Value = (NSInteger)llround(v); [weakSelf scheduleSave]; }];
    [p addToggle:@"Săn Boss Đội — Sửa Bản Ghi Local + Checksum" desc:@"Tự tính lại checksum bản ghi Raid nội bộ trước khi gửi. (Thử Thách Ngày dùng Bypass ở tab Loot & Ví)." value:d.raidTamperOn
        onChange:^(BOOL on) { [DS3Config shared].raidTamperOn = on; [weakSelf scheduleSave]; }];
    [p addNumberInput:@"Màn Raid (Local)" desc:nil min:0 max:2147483647 allowDecimal:NO value:d.raidStage unit:@""
             onChange:^(double v) { [DS3Config shared].raidStage = (NSInteger)llround(v); [weakSelf scheduleSave]; }];
    [p addNumberInput:@"Cấp Boss Raid (Local)" desc:nil min:0 max:2147483647 allowDecimal:NO value:d.raidLevel unit:@""
             onChange:^(double v) { [DS3Config shared].raidLevel = (NSInteger)llround(v); [weakSelf scheduleSave]; }];
    [p addNumberInput:@"Giới Hạn Thời Gian Raid" desc:nil min:0 max:2147483647 allowDecimal:NO value:d.raidLimit unit:@" giây"
             onChange:^(double v) { [DS3Config shared].raidLimit = (NSInteger)llround(v); [weakSelf scheduleSave]; }];

    [p addSection:@"Cửa Hàng, Hộp Thư & Quà Sảnh Chính" subtitle:@"Tất cả gói gửi đi đều dùng số thứ tự seq mới."];
    [p addToggle:@"Cửa Hàng — Nhân Số Lượng Khi Mua 1 Món" desc:@"Bắt gói mua (cmd 130) và gửi lại với số lượng bên dưới." value:d.shopQtyOn
        onChange:^(BOOL on) { [DS3Config shared].shopQtyOn = on; [weakSelf scheduleSave]; }];
    [p addNumberInput:@"Số Lượng Mua" desc:nil min:1 max:2147483647 allowDecimal:NO value:d.shopQty unit:@" món"
             onChange:^(double v) { [DS3Config shared].shopQty = (NSInteger)llround(v); [weakSelf scheduleSave]; }];
    [p addButtonRow:@[@"Mail ×3", @"Mail ×5", @"Mail ×10"]
             styles:@[@(CW3FluentButtonStyleWarning), @(CW3FluentButtonStyleWarning), @(CW3FluentButtonStyleDanger)]
            actions:@[^{ if (![[DS3Exploits shared] hasMailPayload]) { [weakSelf toast:@"Hộp thư" detail:@"Hãy bấm nhận 1 thư trước để bắt gói" error:YES]; return; } [[DS3Exploits shared] mailSpam:3]; [weakSelf toast:@"Hộp thư" detail:@"Đã gửi lại ×3" error:NO]; },
                      ^{ if (![[DS3Exploits shared] hasMailPayload]) { [weakSelf toast:@"Hộp thư" detail:@"Hãy bấm nhận 1 thư trước để bắt gói" error:YES]; return; } [[DS3Exploits shared] mailSpam:5]; [weakSelf toast:@"Hộp thư" detail:@"Đã gửi lại ×5" error:NO]; },
                      ^{ if (![[DS3Exploits shared] hasMailPayload]) { [weakSelf toast:@"Hộp thư" detail:@"Hãy bấm nhận 1 thư trước để bắt gói" error:YES]; return; } [[DS3Exploits shared] mailSpam:10]; [weakSelf toast:@"Hộp thư" detail:@"Đã gửi lại ×10" error:NO]; }]];
    [p addButton:@"Sảnh Chính — Thử Nhận Quà Lobby (cmd 306)" desc:@"Bỏ qua cổng chặn phía client, gửi trực tiếp token server đã cấp." style:CW3FluentButtonStyleWarning onTap:^{
        NSString *r = [[DS3Exploits shared] probeCmd306];
        [weakSelf toast:@"Nhận quà Sảnh" detail:r error:([r rangeOfString:@"đã gửi"].location == NSNotFound)];
    }];
    [p addButton:@"Sảnh Chính — Thử Nhận Thưởng Theo Mã Hàng (cmd 216)"
            desc:@"CẢNH BÁO: Có thể tiêu thụ thẻ/unit trên tài khoản. Chỉ bấm thử có chủ đích!"
           style:CW3FluentButtonStyleDanger
           onTap:^{
               [CW3FluentWindow promptNumberInWindow:weakSelf.hostWindow
                                              title:@"CẢNH BÁO — cmd 216"
                                            message:@"Có thể tiêu thụ thẻ/unit! Nhập mã hàng (rowId 1 .. 2,147,483,647):"
                                       defaultValue:@""
                                          onConfirm:^(NSString *raw) {
                                              int64_t rowId = [raw longLongValue];
                                              NSString *r = [[DS3Exploits shared] probeCmd216Row:rowId];
                                              [weakSelf toast:@"cmd 216" detail:r error:([r rangeOfString:@"đã gửi"].location == NSNotFound)];
                                          }];
           }];
}

#pragma mark - Tab 8: Hệ Thống

- (void)buildSystemPage:(CW3FluentPage *)p {
    CW3Config *c = [CW3Config shared];
    DS3Config *d = [DS3Config shared];
    __weak typeof(self) weakSelf = self;

    [p addSection:@"Giao Diện Fluent" subtitle:@"Bảng màu và kính mờ ported từ Mobimi/Fluent-quality-and-optimized."];
    [p addPicker:@"Chọn Chủ Đề" desc:nil
         options:[CW3FluentTheme allThemeNames]
   selectedIndex:c.fluentThemeIndex
        onChange:^(NSInteger idx) { [weakSelf switchTheme:idx acrylic:[CW3Config shared].acrylicEnabled]; }];
    [p addToggle:@"Hiệu Ứng Kính Mờ (Acrylic Blur)" desc:@"Tắt nếu muốn nền đặc hơn trên máy đời cũ." value:c.acrylicEnabled
        onChange:^(BOOL on) { [weakSelf switchTheme:[CW3Config shared].fluentThemeIndex acrylic:on]; }];
    [p addButtonRow:@[@"Xuất Cấu Hình (JSON)", @"Nhập Từ Clipboard"]
             styles:@[@(CW3FluentButtonStylePrimary), @(CW3FluentButtonStyleSecondary)]
            actions:@[^{
                NSString *json = [[DS3Config shared] exportJSON] ?: @"";
                if (json.length > 0) [UIPasteboard generalPasteboard].string = json;
                [weakSelf toast:@"Xuất cấu hình" detail:(json.length ? [NSString stringWithFormat:@"Đã sao chép %lu ký tự", (unsigned long)json.length] : @"Lỗi xuất") error:(json.length == 0)];
            }, ^{
                NSString *clip = [UIPasteboard generalPasteboard].string ?: @"";
                BOOL ok = [[DS3Config shared] importJSON:clip];
                if (ok) [weakSelf rebuildTab];
                [weakSelf toast:@"Nhập cấu hình" detail:(ok ? @"Đã nạp cấu hình từ clipboard" : @"Clipboard không phải JSON hợp lệ") error:!ok];
            }]];
    [p addButton:@"Đặt Lại Toàn Bộ Mod Về Mặc Định" desc:@"Tắt toàn bộ tính năng và khôi phục camera, đội hình gốc." style:CW3FluentButtonStyleDanger onTap:^{
        UIViewController *vc = weakSelf.hostWindow.rootViewController;
        while (vc.presentedViewController) vc = vc.presentedViewController;
        if (!vc) return;
        UIAlertController *a = [UIAlertController alertControllerWithTitle:@"Đặt lại toàn bộ?"
                                                                   message:@"Tất cả thiết lập sẽ trở về mặc định."
                                                            preferredStyle:UIAlertControllerStyleAlert];
        [a addAction:[UIAlertAction actionWithTitle:@"Hủy" style:UIAlertActionStyleCancel handler:nil]];
        [a addAction:[UIAlertAction actionWithTitle:@"Đặt lại" style:UIAlertActionStyleDestructive handler:^(UIAlertAction * _Nonnull action) {
            [[CW3Hooks shared] restoreOriginalDeckIfNeeded];
            [[CW3Hooks shared] resetCameraZoom];
            [[CW3Config shared] resetAll];
            [weakSelf switchTheme:0 acrylic:YES];
        }]];
        [vc presentViewController:a animated:YES completion:nil];
    }];

    [p addSection:@"Cầu Nối LAN MCP & Nhật Ký" subtitle:nil];
    self.linkStatusLabel = [p addParagraph:@"Trạng Thái Cầu Nối" body:[[DS3Link shared] statusLine] mono:YES];
    [p addToggle:@"Bắt Nhật Ký Server (Live)" desc:nil value:d.netRingOn
        onChange:^(BOOL on) { [DS3Config shared].netRingOn = on; [weakSelf scheduleSave]; }];
    [p addToggle:@"Ghi Biến Động Vàng Ví" desc:nil value:d.logMoneyDelta
        onChange:^(BOOL on) { [DS3Config shared].logMoneyDelta = on; [weakSelf scheduleSave]; }];
    [p addToggle:@"Tự Ghi Nhật Ký Farm (ds3_auto.log)" desc:nil value:d.autoLogOn
        onChange:^(BOOL on) { [DS3Config shared].autoLogOn = on; [weakSelf scheduleSave]; }];
    [p addToggle:@"Tự Copy Kết Quả Sau Trận" desc:nil value:d.autoCopySvr
        onChange:^(BOOL on) { [DS3Config shared].autoCopySvr = on; [weakSelf scheduleSave]; }];
    [p addToggle:@"Log Mạng Chi Tiết (Verbose)" desc:nil value:c.verboseNetLog
        onChange:^(BOOL on) { [CW3Config shared].verboseNetLog = on; [weakSelf scheduleSave]; }];

    [p addSection:@"Gói Wire & Tự Động Báo Cáo (cmd 122)" subtitle:nil];
    self.packetWireView = [p addTextConsole:[[DS3Exploits shared] capturedPacketHex] height:58.0];
    self.cmd122Label = [p addParagraph:@"cmd 122" body:[[DS3Exploits shared] cmd122Line] mono:YES];
    [p addButtonRow:@[@"Gửi Lại Frame Gần Nhất", @"Copy Packet"]
             styles:@[@(CW3FluentButtonStyleWarning), @(CW3FluentButtonStyleSecondary)]
            actions:@[^{ BOOL ok = [[DS3Exploits shared] replayCapturedPacket]; [weakSelf toast:@"Gửi lại frame" detail:(ok ? @"Đã gửi với seq mới" : @"Chưa bắt được frame") error:!ok]; },
                      ^{
                          NSString *pkt = [[DS3Exploits shared] capturedPacketHex] ?: @"";
                          BOOL ok = pkt.length > 0 && ![pkt hasPrefix:@"("];
                          if (ok) [UIPasteboard generalPasteboard].string = pkt;
                          [weakSelf toast:@"Packet" detail:(ok ? @"Đã sao chép" : @"Chưa có packet") error:!ok];
                      }]];

    [p addSection:@"Console Chẩn Đoán & Log Server" subtitle:nil];
    [p addButtonRow:@[@"Copy Báo Cáo", @"Copy Farm", @"Lưu logs/"]
             styles:@[@(CW3FluentButtonStylePrimary), @(CW3FluentButtonStyleSecondary), @(CW3FluentButtonStyleSecondary)]
            actions:@[^{
                NSString *rep = [[CW3Logger shared] buildDiagnosticReport];
                [UIPasteboard generalPasteboard].string = rep;
                [weakSelf toast:@"Báo cáo" detail:[NSString stringWithFormat:@"Đã sao chép %lu ký tự", (unsigned long)rep.length] error:NO];
            }, ^{
                NSString *rep = [[DS3Exploits shared] autoReport];
                [UIPasteboard generalPasteboard].string = rep;
                [weakSelf toast:@"Báo cáo Farm" detail:[NSString stringWithFormat:@"Đã sao chép %lu ký tự", (unsigned long)rep.length] error:NO];
            }, ^{
                NSString *report = [[CW3Logger shared] buildDiagnosticReport];
                NSDateFormatter *fmt = [[NSDateFormatter alloc] init];
                fmt.dateFormat = @"yyyyMMdd_HHmmss";
                NSString *fn = [NSString stringWithFormat:@"report_%@.txt", [fmt stringFromDate:[NSDate date]]];
                NSString *path = [[[CW3Logger shared] logsDirectoryPath] stringByAppendingPathComponent:fn];
                NSError *err = nil;
                [report writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:&err];
                [weakSelf toast:@"Lưu file" detail:(err ? err.localizedDescription : fn) error:(err != nil)];
            }]];
    [p addButtonRow:@[@"Chia Sẻ File Log", @"Làm Mới", @"Xóa Màn Hình Log"]
             styles:@[@(CW3FluentButtonStyleSuccess), @(CW3FluentButtonStyleSecondary), @(CW3FluentButtonStyleDanger)]
            actions:@[^{ [weakSelf shareActiveLogFile]; },
                      ^{ [weakSelf refreshLiveTelemetry]; [weakSelf toast:@"Log" detail:@"Đã làm mới" error:NO]; },
                      ^{ [[CW3Logger shared] clearMemoryBuffer]; [[DS3Exploits shared] clearNetLines]; [weakSelf refreshLiveTelemetry]; [weakSelf toast:@"Log" detail:@"Đã xóa bộ đệm hiển thị" error:NO]; }]];
    self.debugConsoleView = [p addTextConsole:@"" height:170.0];
    self.netLogView = [p addTextConsole:[[[DS3Exploits shared] netLines] componentsJoinedByString:@"\n"] height:140.0];
    [self refreshDebugConsole];
}

- (void)shareActiveLogFile {
    [[CW3Logger shared] flush];
    NSString *path = [[CW3Logger shared] currentLogFilePath];
    if (path.length == 0 || ![[NSFileManager defaultManager] fileExistsAtPath:path]) {
        [self toast:@"Chia sẻ log" detail:@"Chưa tìm thấy file log phiên này" error:YES];
        return;
    }
    UIViewController *vc = self.hostWindow.rootViewController;
    while (vc.presentedViewController) vc = vc.presentedViewController;
    if (!vc) return;
    NSURL *url = [NSURL fileURLWithPath:path];
    UIActivityViewController *share = [[UIActivityViewController alloc] initWithActivityItems:@[url] applicationActivities:nil];
    share.popoverPresentationController.sourceView = self.fluentWindow ?: vc.view;
    share.popoverPresentationController.sourceRect = CGRectMake(20, 20, 1, 1);
    [vc presentViewController:share animated:YES completion:nil];
}

@end
