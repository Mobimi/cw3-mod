#import "CW3MenuUI.h"
#import "CW3Config.h"
#import "CW3Hooks.h"
#import "CW3Logger.h"

@interface CW3MenuUI ()
@property (nonatomic, weak) UIWindow *hostWindow;
@property (nonatomic, strong) UIButton *floatingPill;
@property (nonatomic, strong) UIView *panelView;
@property (nonatomic, strong) UISegmentedControl *tabControl;
@property (nonatomic, strong) UIScrollView *contentScroll;
@property (nonatomic, strong) UILabel *sevenStarLabel;
@property (nonatomic, strong) UILabel *buffBestStatusLabel;
@property (nonatomic, strong) NSString *buffBestFeedback;
@property (nonatomic, strong) UITextView *debugTextView;
@property (nonatomic, strong) NSTimer *debugTimer;
@property (nonatomic, strong) NSTimer *buffBestTimer;
@property (nonatomic, strong) UIView *errorBadge;        // small red dot on the pill when new errors happened
@property (nonatomic, strong) NSTimer *badgeWatchTimer;  // runs for the whole session, independent of menu open/closed
@property (nonatomic, assign) NSUInteger lastAckErrorCount;
@property (nonatomic, weak) UIView *currentCard;          // group card currently accepting rows (visual only)
@property (nonatomic, assign) double suppressToggleUntil; // uptime until which a drag must not count as a tap

// Layout / drag helpers (defined below; declared here so call order never matters).
- (CGPoint)clampedCenter:(CGPoint)center forView:(UIView *)view inBounds:(CGRect)bounds;
- (void)closeCurrentCardAtY:(CGFloat)bottomY;
- (void)saveMenuPosition;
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
    pill.frame = CGRectMake(16, 48, 64, 32);
    pill.backgroundColor = [UIColor colorWithRed:0.30 green:0.16 blue:0.55 alpha:0.96];
    pill.layer.cornerRadius = 16;
    pill.layer.borderWidth = 1.4;
    pill.layer.borderColor = [UIColor colorWithRed:0.62 green:0.48 blue:1.0 alpha:0.95].CGColor;
    pill.layer.shadowColor = [UIColor colorWithRed:0.45 green:0.25 blue:0.95 alpha:1.0].CGColor;
    pill.layer.shadowOpacity = 0.55;
    pill.layer.shadowRadius = 8;
    pill.layer.shadowOffset = CGSizeMake(0, 2);
    [pill setTitle:@"CW3" forState:UIControlStateNormal];
    [pill setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    pill.titleLabel.font = [UIFont boldSystemFontOfSize:13];
    [pill addTarget:self action:@selector(toggleMenu) forControlEvents:UIControlEventTouchUpInside];

    // cancelsTouchesInView stays NO so the recognizer can never swallow the
    // pill's own tap; a drag is kept apart from a tap via suppressToggleUntil.
    UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(handlePillPan:)];
    pan.cancelsTouchesInView = NO;
    [pill addGestureRecognizer:pan];
    [window addSubview:pill];
    self.floatingPill = pill;

    // Restore the saved pill position. Clamped, so a screen-size change can never
    // park the menu outside the window.
    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    if ([ud objectForKey:@"cw3menu_x"] != nil) {
        CGPoint saved = CGPointMake([ud doubleForKey:@"cw3menu_x"], [ud doubleForKey:@"cw3menu_y"]);
        pill.center = [self clampedCenter:saved forView:pill inBounds:window.bounds];
    }

    UIView *badge = [[UIView alloc] initWithFrame:CGRectMake(pill.bounds.size.width - 9, -2, 10, 10)];
    badge.backgroundColor = [UIColor colorWithRed:0.95 green:0.25 blue:0.25 alpha:1.0];
    badge.layer.cornerRadius = 5;
    badge.layer.borderWidth = 1;
    badge.layer.borderColor = [UIColor whiteColor].CGColor;
    badge.hidden = YES;
    badge.userInteractionEnabled = NO;
    [pill addSubview:badge];
    self.errorBadge = badge;

    self.lastAckErrorCount = [[CW3Logger shared] errorCount];
    self.badgeWatchTimer = [NSTimer scheduledTimerWithTimeInterval:2.5
                                                             target:self
                                                           selector:@selector(checkErrorBadge)
                                                           userInfo:nil
                                                            repeats:YES];

    // 2. Compact overlay panel: capped width, rounded shell, scrollable body.
    CGSize scr = window.bounds.size;
    CGFloat pw = MIN(340.0, scr.width - 24.0);
    CGFloat ph = MIN(468.0, scr.height - 40.0);
    UIView *panel = [[UIView alloc] initWithFrame:CGRectMake((scr.width - pw) * 0.5, (scr.height - ph) * 0.5, pw, ph)];
    panel.backgroundColor = [UIColor colorWithRed:0.055 green:0.06 blue:0.115 alpha:0.96];
    panel.layer.cornerRadius = 16;
    panel.layer.borderWidth = 1.0;
    panel.layer.borderColor = [UIColor colorWithRed:0.62 green:0.50 blue:1.0 alpha:0.70].CGColor;
    panel.layer.shadowColor = [UIColor blackColor].CGColor;
    panel.layer.shadowOpacity = 0.50;
    panel.layer.shadowRadius = 16;
    panel.layer.shadowOffset = CGSizeMake(0, 5);
    panel.hidden = YES;

    // Header: small title + close, and the free header area is the drag handle for
    // the whole cluster (it has no controls of its own, so it cannot eat taps).
    CGFloat headerH = 34.0;
    UIView *dragStrip = [[UIView alloc] initWithFrame:CGRectMake(0.0, 0.0, pw, headerH)];
    dragStrip.backgroundColor = [UIColor clearColor];
    UIPanGestureRecognizer *panelPan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(handlePillPan:)];
    panelPan.cancelsTouchesInView = NO;
    [dragStrip addGestureRecognizer:panelPan];
    [panel addSubview:dragStrip];

    UIView *grabber = [[UIView alloc] initWithFrame:CGRectMake((pw - 28.0) * 0.5, 3.0, 28.0, 3.0)];
    grabber.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.18];
    grabber.layer.cornerRadius = 1.5;
    grabber.userInteractionEnabled = NO;
    [dragStrip addSubview:grabber];

    UILabel *title = [[UILabel alloc] initWithFrame:CGRectMake(14.0, 9.0, pw - 58.0, 16.0)];
    title.text = @"CW3 MOD";
    title.textColor = [UIColor colorWithRed:0.72 green:0.62 blue:1.0 alpha:1.0];
    title.font = [UIFont boldSystemFontOfSize:12.0];
    [panel addSubview:title];

    UIButton *closeBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    closeBtn.frame = CGRectMake(pw - 36.0, 3.0, 30.0, 26.0);
    [closeBtn setTitle:@"✕" forState:UIControlStateNormal];
    [closeBtn setTitleColor:[UIColor colorWithWhite:0.72 alpha:1.0] forState:UIControlStateNormal];
    closeBtn.titleLabel.font = [UIFont boldSystemFontOfSize:13.0];
    [closeBtn addTarget:self action:@selector(toggleMenu) forControlEvents:UIControlEventTouchUpInside];
    [panel addSubview:closeBtn];

    // 6 Clean Tabs: Combat / Turret / Army / Buff Best / World / Debug.
    // Content-sized segments sit in a horizontal strip so no label is truncated
    // on the narrower panel; the control itself is unchanged.
    UIScrollView *tabScroll = [[UIScrollView alloc] initWithFrame:CGRectMake(10.0, headerH, pw - 20.0, 30.0)];
    tabScroll.showsHorizontalScrollIndicator = NO;
    tabScroll.alwaysBounceHorizontal = YES;
    tabScroll.delaysContentTouches = NO;
    [panel addSubview:tabScroll];

    UISegmentedControl *tabs = [[UISegmentedControl alloc] initWithItems:@[@"Combat", @"Turret", @"Army", @"Buff Best", @"World", @"Debug"]];
    tabs.selectedSegmentIndex = 0;
    tabs.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.06];
    tabs.layer.cornerRadius = 9;
    tabs.clipsToBounds = YES;
    if (@available(iOS 13.0, *)) tabs.selectedSegmentTintColor = [UIColor colorWithRed:0.42 green:0.30 blue:0.82 alpha:1.0];
    [tabs setTitleTextAttributes:@{NSFontAttributeName: [UIFont boldSystemFontOfSize:9.5],
                                   NSForegroundColorAttributeName: [UIColor colorWithWhite:0.84 alpha:1.0]}
                        forState:UIControlStateNormal];
    [tabs setTitleTextAttributes:@{NSFontAttributeName: [UIFont boldSystemFontOfSize:9.5],
                                   NSForegroundColorAttributeName: [UIColor whiteColor]}
                        forState:UIControlStateSelected];
    [tabs addTarget:self action:@selector(rebuildTabContent) forControlEvents:UIControlEventValueChanged];
    tabs.apportionsSegmentWidthsByContent = YES;
    [tabs sizeToFit];
    CGFloat tabIntrinsicW = tabs.bounds.size.width;
    BOOL tabScrolls = (tabIntrinsicW > tabScroll.bounds.size.width + 0.5);
    tabs.apportionsSegmentWidthsByContent = tabScrolls;
    CGFloat tabW = tabScrolls ? tabIntrinsicW : tabScroll.bounds.size.width;
    tabs.frame = CGRectMake(0.0, 0.0, tabW, tabScroll.bounds.size.height);
    [tabScroll addSubview:tabs];
    tabScroll.contentSize = CGSizeMake(tabW, tabScroll.bounds.size.height);
    self.tabControl = tabs;

    // Content scroll view (vertical; every tab builder keeps filling it).
    CGFloat contentY = headerH + tabScroll.bounds.size.height + 6.0;
    UIScrollView *scroll = [[UIScrollView alloc] initWithFrame:CGRectMake(10.0, contentY, pw - 20.0, MAX(ph - contentY - 8.0, 60.0))];
    scroll.showsVerticalScrollIndicator = YES;
    scroll.alwaysBounceVertical = YES;
    [panel addSubview:scroll];
    self.contentScroll = scroll;

    [window addSubview:panel];
    self.panelView = panel;

    [self rebuildTabContent];
    CW3LogInfo(@"UI", @"CW3Client v3.0 menu attached (%.0fx%.0f)", scr.width, scr.height);
}

- (void)checkErrorBadge {
    NSUInteger cur = [[CW3Logger shared] errorCount];
    self.errorBadge.hidden = !(cur > self.lastAckErrorCount);
}

#pragma mark - Drag & saved position

// Clamps a requested center so the view stays fully inside `bounds`. Degenerate
// (not-yet-laid-out or zero) bounds leave the requested center untouched.
- (CGPoint)clampedCenter:(CGPoint)center forView:(UIView *)view inBounds:(CGRect)bounds {
    if (!view || bounds.size.width <= 0.0 || bounds.size.height <= 0.0) return center;
    CGFloat halfW = view.bounds.size.width * 0.5;
    CGFloat halfH = view.bounds.size.height * 0.5;
    CGFloat minX = CGRectGetMinX(bounds) + halfW;
    CGFloat maxX = CGRectGetMaxX(bounds) - halfW;
    CGFloat minY = CGRectGetMinY(bounds) + halfH;
    CGFloat maxY = CGRectGetMaxY(bounds) - halfH;
    center.x = (maxX < minX) ? CGRectGetMidX(bounds) : MAX(minX, MIN(center.x, maxX));
    center.y = (maxY < minY) ? CGRectGetMidY(bounds) : MAX(minY, MIN(center.y, maxY));
    return center;
}

- (void)saveMenuPosition {
    if (!self.floatingPill) return;
    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    CGPoint c = self.floatingPill.center;
    [ud setDouble:(double)c.x forKey:@"cw3menu_x"];
    [ud setDouble:(double)c.y forKey:@"cw3menu_y"];
    [ud synchronize];
}

// One-finger drag of the whole cluster. Installed on the pill and on the panel's
// header strip; both share this handler so the panel always travels with the pill.
// Each view is clamped on its own, so a view that hits the window edge simply
// stops there while the other keeps following the finger.
- (void)handlePillPan:(UIPanGestureRecognizer *)gr {
    UIWindow *win = self.hostWindow;
    UIButton *pill = self.floatingPill;
    if (!win || !pill) return;

    if (gr.state == UIGestureRecognizerStateEnded ||
        gr.state == UIGestureRecognizerStateCancelled ||
        gr.state == UIGestureRecognizerStateFailed) {
        // cancelsTouchesInView is NO, so the pill button can still deliver its
        // touch-up after a drag. Drop exactly that one synthesized tap, otherwise
        // every drag would toggle the menu. Panel-header drags need no guard:
        // the ✕ is a sibling of the strip, never a touch target of this recognizer.
        if (gr.view == pill) {
            self.suppressToggleUntil = [NSProcessInfo processInfo].systemUptime + 0.25;
        }
        [self saveMenuPosition];
        return;
    }
    if (gr.state != UIGestureRecognizerStateBegan && gr.state != UIGestureRecognizerStateChanged) return;

    CGPoint delta = [gr translationInView:win];
    [gr setTranslation:CGPointZero inView:win];
    if (delta.x == 0.0 && delta.y == 0.0) return;

    CGRect clip = win.bounds;
    pill.center = [self clampedCenter:CGPointMake(pill.center.x + delta.x, pill.center.y + delta.y)
                              forView:pill
                             inBounds:clip];
    UIView *panel = self.panelView;
    if (panel) {
        panel.center = [self clampedCenter:CGPointMake(panel.center.x + delta.x, panel.center.y + delta.y)
                                   forView:panel
                                  inBounds:clip];
    }
}

- (void)toggleMenu {
    UIView *panel = self.panelView;
    if (!panel) return;

    // A drag that ended just now must not be re-interpreted as a tap on the pill.
    if (self.suppressToggleUntil > 0.0) {
        double until = self.suppressToggleUntil;
        self.suppressToggleUntil = 0.0;
        if ([NSProcessInfo processInfo].systemUptime < until) return;
    }

    panel.hidden = !panel.hidden;
    [self.hostWindow bringSubviewToFront:panel];
    [self.hostWindow bringSubviewToFront:self.floatingPill];

    if (!panel.hidden) {
        // Re-clamp on open: the window may have been resized since the last drag.
        if (self.hostWindow) {
            panel.center = [self clampedCenter:panel.center forView:panel inBounds:self.hostWindow.bounds];
        }
        [self rebuildTabContent];
    } else {
        [self.debugTimer invalidate];
        self.debugTimer = nil;
        [self.buffBestTimer invalidate];
        self.buffBestTimer = nil;
    }
}

#pragma mark - UI Helpers

// Closes the group card that is currently accepting rows. The card is a purely
// decorative background: rows keep the callers' absolute-y layout and are added
// to the scroll view after the card, so they always draw on top of it.
- (void)closeCurrentCardAtY:(CGFloat)bottomY {
    UIView *card = self.currentCard;
    if (!card) return;
    self.currentCard = nil;
    CGRect f = card.frame;
    f.size.height = MAX(bottomY - CGRectGetMinY(f), 24.0);
    card.frame = f;
}

- (CGFloat)addSectionHeader:(NSString *)title y:(CGFloat)y {
    [self closeCurrentCardAtY:y - 2.0];
    CGFloat w = self.contentScroll.bounds.size.width;
    CGFloat cardTop = y + 6.0;

    UIView *card = [[UIView alloc] initWithFrame:CGRectMake(0.0, cardTop, w, 24.0)];
    card.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.07];
    card.layer.cornerRadius = 12.0;
    card.layer.borderWidth = 0.5;
    card.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.08].CGColor;
    card.userInteractionEnabled = NO;   // decorative only: never eat a touch
    [self.contentScroll addSubview:card];
    self.currentCard = card;

    UIView *bar = [[UIView alloc] initWithFrame:CGRectMake(9.0, cardTop + 7.0, 3.0, 11.0)];
    bar.backgroundColor = [UIColor colorWithRed:0.72 green:0.62 blue:1.0 alpha:1.0];
    bar.layer.cornerRadius = 1.5;
    bar.userInteractionEnabled = NO;
    [self.contentScroll addSubview:bar];

    UILabel *hdr = [[UILabel alloc] initWithFrame:CGRectMake(16.0, cardTop + 6.0, w - 26.0, 13.0)];
    hdr.text = title.uppercaseString;
    hdr.textColor = [UIColor colorWithRed:0.72 green:0.62 blue:1.0 alpha:1.0];
    hdr.font = [UIFont boldSystemFontOfSize:9.5];
    hdr.adjustsFontSizeToFitWidth = YES;
    hdr.minimumScaleFactor = 0.8;
    [self.contentScroll addSubview:hdr];
    return cardTop + 24.0;
}

- (CGFloat)addToggle:(NSString *)title initial:(BOOL)val y:(CGFloat)y tag:(NSInteger)tag {
    CGFloat w = self.contentScroll.bounds.size.width;
    CGFloat rowH = 32.0;
    UIView *row = [[UIView alloc] initWithFrame:CGRectMake(4.0, y, w - 8.0, rowH)];
    row.layer.cornerRadius = 9.0;
    // Inside a group card the card itself is the background; standalone rows keep
    // their own subtle pill so they never float ungrouped on the panel.
    row.backgroundColor = self.currentCard ? [UIColor clearColor] : [UIColor colorWithWhite:1.0 alpha:0.05];
    [self.contentScroll addSubview:row];

    UILabel *lbl = [[UILabel alloc] initWithFrame:CGRectMake(10.0, 0.0, row.bounds.size.width - 60.0, rowH)];
    lbl.text = title;
    lbl.textColor = [UIColor colorWithWhite:0.94 alpha:1.0];
    lbl.font = [UIFont systemFontOfSize:11.5];
    lbl.adjustsFontSizeToFitWidth = YES;
    lbl.minimumScaleFactor = 0.85;
    [row addSubview:lbl];

    UISwitch *sw = [[UISwitch alloc] initWithFrame:CGRectMake(row.bounds.size.width - 48.0, 2.0, 50.0, 28.0)];
    sw.on = val;
    sw.tag = tag;
    sw.transform = CGAffineTransformMakeScale(0.70, 0.70);
    if (@available(iOS 13.0, *)) sw.onTintColor = [UIColor colorWithRed:0.45 green:0.34 blue:0.88 alpha:1.0];
    [sw addTarget:self action:@selector(onToggleChanged:) forControlEvents:UIControlEventValueChanged];
    [row addSubview:sw];
    return y + rowH + 2.0;
}

- (CGFloat)addSlider:(NSString *)title min:(float)mn max:(float)mx val:(float)val y:(CGFloat)y tag:(NSInteger)tag {
    CGFloat w = self.contentScroll.bounds.size.width;
    CGFloat rowH = 46.0;
    UIView *row = [[UIView alloc] initWithFrame:CGRectMake(4.0, y, w - 8.0, rowH)];
    row.layer.cornerRadius = 9.0;
    row.backgroundColor = self.currentCard ? [UIColor clearColor] : [UIColor colorWithWhite:1.0 alpha:0.05];
    [self.contentScroll addSubview:row];

    UILabel *lbl = [[UILabel alloc] initWithFrame:CGRectMake(10.0, 6.0, row.bounds.size.width - 78.0, 14.0)];
    lbl.text = title;
    lbl.textColor = [UIColor colorWithWhite:0.90 alpha:1.0];
    lbl.font = [UIFont systemFontOfSize:11.0];
    lbl.adjustsFontSizeToFitWidth = YES;
    lbl.minimumScaleFactor = 0.8;
    [row addSubview:lbl];

    // Tag stays tag+1000: onSliderChanged: finds this label via viewWithTag:,
    // which searches the whole subtree (row -> contentScroll).
    UILabel *valueLbl = [[UILabel alloc] initWithFrame:CGRectMake(row.bounds.size.width - 64.0, 6.0, 54.0, 14.0)];
    valueLbl.text = [NSString stringWithFormat:@"%.1f", val];
    valueLbl.tag = tag + 1000;
    valueLbl.textAlignment = NSTextAlignmentRight;
    valueLbl.textColor = [UIColor colorWithRed:0.62 green:0.86 blue:1.0 alpha:1.0];
    valueLbl.font = [UIFont boldSystemFontOfSize:10.5];
    [row addSubview:valueLbl];

    UISlider *sl = [[UISlider alloc] initWithFrame:CGRectMake(8.0, 21.0, row.bounds.size.width - 16.0, 22.0)];
    sl.minimumValue = mn;
    sl.maximumValue = mx;
    sl.value = val;
    sl.tag = tag;
    sl.minimumTrackTintColor = [UIColor colorWithRed:0.45 green:0.34 blue:0.88 alpha:1.0];
    [sl addTarget:self action:@selector(onSliderChanged:) forControlEvents:UIControlEventValueChanged];
    [row addSubview:sl];
    return y + rowH + 2.0;
}

- (UIButton *)makeButton:(NSString *)title frame:(CGRect)frame bg:(UIColor *)bg action:(SEL)sel {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
    b.frame = frame;
    b.backgroundColor = [bg colorWithAlphaComponent:0.88];
    b.layer.cornerRadius = 9.0;
    b.layer.borderWidth = 0.5;
    b.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.18].CGColor;
    [b setTitle:title forState:UIControlStateNormal];
    [b setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    b.titleLabel.font = [UIFont boldSystemFontOfSize:10.5];
    b.titleLabel.adjustsFontSizeToFitWidth = YES;
    b.titleLabel.minimumScaleFactor = 0.75;
    [b addTarget:self action:sel forControlEvents:UIControlEventTouchUpInside];
    return b;
}

#pragma mark - Tab Builders

- (void)rebuildTabContent {
    [self.debugTimer invalidate];
    self.debugTimer = nil;
    [self.buffBestTimer invalidate];
    self.buffBestTimer = nil;
    self.sevenStarLabel = nil;
    self.buffBestStatusLabel = nil;
    self.debugTextView = nil;
    self.currentCard = nil;
    for (UIView *sub in self.contentScroll.subviews) [sub removeFromSuperview];

    NSInteger idx = self.tabControl.selectedSegmentIndex;
    if (idx == 0) [self buildCombatTab];
    else if (idx == 1) [self buildTurretTab];
    else if (idx == 2) [self buildArmyTab];
    else if (idx == 3) [self buildBuffBestTab];
    else if (idx == 4) [self buildWorldTab];
    else [self buildDebugTab];

    // Every builder ends by setting contentSize to cursor+10, so the last group
    // card grows to just under that to cover its rows.
    [self closeCurrentCardAtY:self.contentScroll.contentSize.height - 10.0];
}

- (void)buildCombatTab {
    CW3Config *c = [CW3Config shared];
    CGFloat w = self.contentScroll.bounds.size.width;
    CGFloat halfW = (w - 12) * 0.5;
    CGFloat y = 4;

    UIColor *red    = [UIColor colorWithRed:0.78 green:0.18 blue:0.22 alpha:1.0];
    UIColor *green  = [UIColor colorWithRed:0.12 green:0.60 blue:0.32 alpha:1.0];
    UIColor *orange = [UIColor colorWithRed:0.80 green:0.42 blue:0.10 alpha:1.0];
    UIColor *blue   = [UIColor colorWithRed:0.16 green:0.45 blue:0.82 alpha:1.0];

    [self.contentScroll addSubview:[self makeButton:@"Phá Trụ (Win)" frame:CGRectMake(4, y, halfW, 29) bg:red action:@selector(onInstantWin)]];
    [self.contentScroll addSubview:[self makeButton:@"Hồi Full Máu" frame:CGRectMake(8 + halfW, y, halfW, 29) bg:green action:@selector(onHealAll)]];
    y += 33;
    [self.contentScroll addSubview:[self makeButton:@"Đẩy Lùi Quái" frame:CGRectMake(4, y, halfW, 29) bg:orange action:@selector(onPushbackEnemies)]];
    [self.contentScroll addSubview:[self makeButton:@"Kéo Quái Về" frame:CGRectMake(8 + halfW, y, halfW, 29) bg:blue action:@selector(onPullEnemies)]];
    y += 35;

    // Group the leading slider block into its own card (presentation only).
    y = [self addSectionHeader:@"— Sức Mạnh Cơ Bản —" y:y];
    y = [self addSlider:@"Damage Mult"            min:1.0f max:100.0f val:c.damageMultiplier y:y tag:2];
    y = [self addSlider:@"Ally HP Mult"           min:1.0f max:500.0f val:c.hpMultiplier     y:y tag:3];
    y = [self addSlider:@"Attack Speed (Unit+Gun)" min:1.0f max:50.0f val:c.attackSpeedMult  y:y tag:7];
    y = [self addSlider:@"Move Speed Mult"        min:1.0f max:5.0f   val:c.moveSpeedMult    y:y tag:4];

    y = [self addSectionHeader:@"— Sát Thương & Phòng Thủ —" y:y];
    y = [self addToggle:@"Kill Aura (Quái tự chết)"      initial:c.killAura        y:y tag:34];
    y = [self addToggle:@"1-Hit Kill (Enemy HP = 1)"     initial:c.oneHitKill      y:y tag:21];
    y = [self addToggle:@"God Mode (Bất Tử Trụ & Quân)"  initial:c.towerGodMode    y:y tag:11];
    y = [self addToggle:@"Enemy 1 DMG (Quái yếu xìu)"    initial:c.enemyZeroAtk    y:y tag:22];
    y = [self addToggle:@"True Freeze (Đứng Hình 100%)"  initial:c.enemyFreeze     y:y tag:23];
    y = [self addToggle:@"Xóa Đạn & AoE Quái"            initial:c.deleteEnemyProj y:y tag:24];
    y = [self addToggle:@"Miễn Nhiễm Hiệu Ứng (Anti-CC)" initial:c.antiFreeze      y:y tag:25];

    y = [self addSectionHeader:@"— Hiệu Ứng & Kỹ Năng —" y:y];
    y = [self addToggle:@"100% Chiêu Cuối Unit (Ult)"    initial:c.alwaysUnitUlt   y:y tag:35];
    y = [self addToggle:@"Mega Knockback (Hất Tung)"     initial:c.megaKnockback   y:y tag:36];
    y = [self addToggle:@"Super Armor (Chống Đẩy Lùi)"   initial:c.superArmor      y:y tag:37];
    y = [self addToggle:@"No Skill CD (Hero/Gunner)"     initial:c.noCooldown      y:y tag:12];
    y = [self addToggle:@"Auto-Cast Skills (Hero/Gun)"   initial:c.autoCastSkills  y:y tag:30];

    self.contentScroll.contentSize = CGSizeMake(w, y + 10);
}

- (void)buildTurretTab {
    CW3Config *c = [CW3Config shared];
    CGFloat w = self.contentScroll.bounds.size.width;
    CGFloat halfW = (w - 12) * 0.5;
    CGFloat y = 4;

    y = [self addSectionHeader:@"— Tháp Pháo / Cung Thủ (Tower Gunner) —" y:y];
    y = [self addSlider:@"Turret Arrow DMG Mult" min:1.0f max:50.0f val:c.turretDmgMult y:y tag:8];
    y = [self addToggle:@"Auto-Aim (Tự Ngắm Địch)"       initial:c.turretAutoAim      y:y tag:38];
    y = [self addToggle:@"Auto-Fire (Tự Bắn Liên Tục)"   initial:c.turretAutoFire     y:y tag:39];
    y = [self addToggle:@"Machine-Gun (Tốc Bắn Max)"     initial:c.turretRapidFire    y:y tag:40];
    y = [self addToggle:@"5-Way Multi-Shot (Bắn 5 Tia)"  initial:c.turretMultiShot    y:y tag:41];
    y = [self addToggle:@"Vô Hạn Tên (Infinite Ammo)"    initial:c.infiniteArrows     y:y tag:27];
    y = [self addToggle:@"Khóa Tháp Pháo Địch (Silence)" initial:c.disableEnemyTurret y:y tag:42];

    y = [self addSectionHeader:@"— Bão Special Skill (1 Chạm) —" y:y];
    UIColor *purple = [UIColor colorWithRed:0.52 green:0.22 blue:0.78 alpha:1.0];
    UIColor *cyan   = [UIColor colorWithRed:0.10 green:0.52 blue:0.72 alpha:1.0];
    UIColor *crims  = [UIColor colorWithRed:0.82 green:0.14 blue:0.32 alpha:1.0];

    [self.contentScroll addSubview:[self makeButton:@"Bão Thiên Thạch" frame:CGRectMake(4, y, halfW, 30) bg:purple action:@selector(onStormMeteor)]];
    [self.contentScroll addSubview:[self makeButton:@"Mưa Sét & Băng"  frame:CGRectMake(8 + halfW, y, halfW, 30) bg:cyan action:@selector(onStormIce)]];
    y += 35;
    [self.contentScroll addSubview:[self makeButton:@"TẬN THẾ (GỌI FULL 12 BÃO SKILL!)" frame:CGRectMake(4, y, w - 8, 32) bg:crims action:@selector(onStormApocalypse)]];
    y += 38;
    y = [self addToggle:@"Bão Skill Vĩnh Viễn (Ko Tắt)" initial:c.permSpecStorm y:y tag:32];

    self.contentScroll.contentSize = CGSizeMake(w, y + 10);
}

- (void)buildArmyTab {
    CW3Config *c = [CW3Config shared];
    CGFloat w = self.contentScroll.bounds.size.width;
    CGFloat y = 4;

    y = [self addSectionHeader:@"— Mana & Triệu Hồi Quân —" y:y];
    y = [self addToggle:@"Instant Full Mana (100%)"      initial:c.freeManaSpawn  y:y tag:14];
    y = [self addToggle:@"Free Spawn (Tốn 0 Mana)"       initial:c.zeroManaCost   y:y tag:43];
    y = [self addToggle:@"Lock Enemy Mana = 0"           initial:c.lockEnemyMana  y:y tag:26];
    y = [self addToggle:@"No Unit Cooldown (Spam)"       initial:c.noUnitCooldown y:y tag:15];
    y = [self addToggle:@"Double Spawn (x2 Quân/Lần!)"   initial:c.doubleSpawn    y:y tag:44];
    y = [self addToggle:@"Khiên Năng Lượng Khi Thả"      initial:c.spawnShield    y:y tag:45];
    y = [self addToggle:@"Không Giới Hạn Quân (200+)"    initial:c.noUnitLimit    y:y tag:28];
    y = [self addToggle:@"Auto-Spam Units (Tự Thả)"      initial:c.autoSpamUnits  y:y tag:29];

    y = [self addSectionHeader:@"— Hào Quang Tier-3 & Buff Ẩn Engine —" y:y];
    y = [self addToggle:@"Full Buff Ẩn + Tier-3 (93..101)" initial:c.allCombatAuras y:y tag:46];
    y = [self addToggle:@"Nguyền Phá Giáp Địch (Spec 14)"  initial:c.enemyCurseAura y:y tag:50];
    y = [self addToggle:@"Phong Ấn Trụ Địch (Khóa Đẻ)"    initial:c.sealEnemySpawn y:y tag:51];
    y = [self addToggle:@"Hero/Gunner Buffs (9 Buff)"      initial:c.permSkillBuffs y:y tag:31];

    y = [self addSectionHeader:@"— Đội Hình, Giant Max & Biến Hóa 7★ —" y:y];
    UISegmentedControl *slotSeg = [[UISegmentedControl alloc] initWithItems:@[@"All", @"1", @"2", @"3", @"4", @"5", @"6", @"7"]];
    slotSeg.frame = CGRectMake(4, y, w - 8, 26);
    slotSeg.selectedSegmentIndex = (c.targetDeckSlot >= 0 && c.targetDeckSlot <= 7) ? c.targetDeckSlot : 0;
    [slotSeg addTarget:self action:@selector(onDeckSlotChanged:) forControlEvents:UIControlEventValueChanged];
    [self.contentScroll addSubview:slotSeg];
    y += 32;

    y = [self addToggle:@"Unit Max Level (Lv30)"         initial:c.unitMaxLevel   y:y tag:16];
    y = [self addToggle:@"Unit Max Enchant (+20)"        initial:c.unitMaxEnchant y:y tag:17];
    y = [self addToggle:@"Unit Giant Max (Tier 5!)"      initial:c.unitMaxGiant   y:y tag:18];
    y = [self addToggle:@"Unit Pet Max (cho unit 7★)"    initial:c.unitMaxPet     y:y tag:19];
    y = [self addToggle:@"Biến Hóa 7★ (Swap Trong Trận)" initial:c.swap7StarUnit  y:y tag:47];

    // 7-Star Unit Stepper Row
    CW3RuntimeSnapshot s = [[CW3Hooks shared] snapshot];
    UIColor *goldBtn = [UIColor colorWithRed:0.72 green:0.50 blue:0.12 alpha:1.0];
    [self.contentScroll addSubview:[self makeButton:@"◀" frame:CGRectMake(4, y, 42, 28) bg:goldBtn action:@selector(onPrev7Star)]];
    UILabel *s7lbl = [[UILabel alloc] initWithFrame:CGRectMake(50, y, w - 100, 28)];
    s7lbl.textAlignment = NSTextAlignmentCenter;
    s7lbl.textColor = [UIColor colorWithRed:1.0 green:0.88 blue:0.45 alpha:1.0];
    s7lbl.font = [UIFont boldSystemFontOfSize:11.5];
    if (s.sevenStarCount > 0) {
        s7lbl.text = [NSString stringWithFormat:@"7★ #%ld/%d (ID:%d)", (long)(c.sevenStarIndex % s.sevenStarCount) + 1, s.sevenStarCount, s.current7StarDefId];
    } else {
        s7lbl.text = @"Vào trận để quét list 7★";
    }
    [self.contentScroll addSubview:s7lbl];
    self.sevenStarLabel = s7lbl;
    [self.contentScroll addSubview:[self makeButton:@"▶" frame:CGRectMake(w - 46, y, 42, 28) bg:goldBtn action:@selector(onNext7Star)]];
    y += 34;

    self.contentScroll.contentSize = CGSizeMake(w, y + 10);
}

- (void)buildBuffBestTab {
    CW3Config *c = [CW3Config shared];
    CGFloat w = self.contentScroll.bounds.size.width;
    CGFloat halfW = (w - 12) * 0.5;
    CGFloat y = 4;

    UIColor *greenBtn  = [UIColor colorWithRed:0.12 green:0.56 blue:0.32 alpha:1.0];
    UIColor *tealBtn   = [UIColor colorWithRed:0.12 green:0.44 blue:0.68 alpha:1.0];
    UIColor *goldBtn   = [UIColor colorWithRed:0.76 green:0.54 blue:0.08 alpha:1.0];
    UIColor *redBtn    = [UIColor colorWithRed:0.72 green:0.20 blue:0.24 alpha:1.0];
    UIColor *purpleBtn = [UIColor colorWithRed:0.54 green:0.20 blue:0.78 alpha:1.0];

    // Live telemetry box right inside Buff Best so user sees immediate effect
    UILabel *statusLbl = [[UILabel alloc] initWithFrame:CGRectMake(4, y, w - 8, 46)];
    statusLbl.backgroundColor = [UIColor colorWithWhite:0.06 alpha:0.92];
    statusLbl.textColor = [UIColor colorWithRed:0.55 green:0.95 blue:0.72 alpha:1.0];
    statusLbl.font = [UIFont fontWithName:@"Menlo" size:9.5] ?: [UIFont systemFontOfSize:10];
    statusLbl.numberOfLines = 3;
    statusLbl.layer.cornerRadius = 8;
    statusLbl.layer.masksToBounds = YES;
    [self.contentScroll addSubview:statusLbl];
    self.buffBestStatusLabel = statusLbl;
    [self refreshBuffBestStatus];
    self.buffBestTimer = [NSTimer scheduledTimerWithTimeInterval:0.8
                                                          target:self
                                                        selector:@selector(refreshBuffBestStatus)
                                                        userInfo:nil
                                                         repeats:YES];
    y += 50;

    // 1-Tap Presets: Safe Reward Buffs (Map + Mode23 + Gunner) & Fast Tower/Raid Farm Combo
    [self.contentScroll addSubview:[self makeButton:@"Full Buff Best (An Toàn)" frame:CGRectMake(4, y, halfW, 30) bg:greenBtn action:@selector(onPresetFullBuffBest)]];
    [self.contentScroll addSubview:[self makeButton:@"Combo Càn Tháp+Raid x5"   frame:CGRectMake(8 + halfW, y, halfW, 30) bg:tealBtn  action:@selector(onPresetTowerRaidFarm)]];
    y += 36;

    y = [self addSectionHeader:@"— Vàng Thắng Trận — Khóa Trần Server (Adventure Map 3/24) —" y:y];
    UISegmentedControl *goldSeg = [[UISegmentedControl alloc] initWithItems:@[@"Tắt", @"8K", @"12K", @"15K", @"20K"]];
    goldSeg.frame = CGRectMake(4, y, w - 8, 28);
    goldSeg.selectedSegmentIndex = (c.battleGoldMode >= 0 && c.battleGoldMode <= 4) ? c.battleGoldMode : 0;
    [goldSeg setTitleTextAttributes:@{NSFontAttributeName: [UIFont boldSystemFontOfSize:11]} forState:UIControlStateNormal];
    [goldSeg addTarget:self action:@selector(onBattleGoldModeChanged:) forControlEvents:UIControlEventValueChanged];
    [self.contentScroll addSubview:goldSeg];
    y += 33;

    [self.contentScroll addSubview:[self makeButton:@"Bơm 8,000 (Đã Pass)" frame:CGRectMake(4, y, halfW, 29) bg:goldBtn action:@selector(onInjectSafeGold)]];
    [self.contentScroll addSubview:[self makeButton:@"Bơm 15K (Dò Trần)"   frame:CGRectMake(8 + halfW, y, halfW, 29) bg:redBtn action:@selector(onInjectMaxGold)]];
    y += 35;

    y = [self addSectionHeader:@"— Điểm Siege / Raid / Rank (Score 2 Tỉ – 9.9 Tỉ!) —" y:y];
    UISegmentedControl *scoreSeg = [[UISegmentedControl alloc] initWithItems:@[@"Tắt", @"100M", @"1 Tỉ", @"2 Tỉ", @"9.9 Tỉ"]];
    scoreSeg.frame = CGRectMake(4, y, w - 8, 28);
    scoreSeg.selectedSegmentIndex = (c.scoreBoostMode >= 0 && c.scoreBoostMode <= 4) ? c.scoreBoostMode : 0;
    [scoreSeg setTitleTextAttributes:@{NSFontAttributeName: [UIFont boldSystemFontOfSize:11]} forState:UIControlStateNormal];
    [scoreSeg addTarget:self action:@selector(onScoreBoostModeChanged:) forControlEvents:UIControlEventValueChanged];
    [self.contentScroll addSubview:scoreSeg];
    y += 34;

    y = [self addSectionHeader:@"— 5 Ô Loot Rơi (Tự Lọc An Toàn: Mode 23 #1-4 | Gunner #1,3-5) —" y:y];
    UISegmentedControl *dropSeg = [[UISegmentedControl alloc] initWithItems:@[@"Tắt", @"+1", @"+3", @"+5", @"+20"]];
    dropSeg.frame = CGRectMake(4, y, w - 8, 28);
    dropSeg.selectedSegmentIndex = (c.dropAmountIdx >= 0 && c.dropAmountIdx <= 4) ? c.dropAmountIdx : 0;
    [dropSeg setTitleTextAttributes:@{NSFontAttributeName: [UIFont boldSystemFontOfSize:11]} forState:UIControlStateNormal];
    [dropSeg addTarget:self action:@selector(onDropAmountChanged:) forControlEvents:UIControlEventValueChanged];
    [self.contentScroll addSubview:dropSeg];
    y += 34;

    y = [self addToggle:@"Loot #1: Rương Vàng (x100, Mode 23/33)" initial:c.dropSlot0Gold    y:y tag:52];
    y = [self addToggle:@"Loot #2: Crystal (Mode 23 — tự bỏ ở 33)" initial:c.dropSlot1Crystal y:y tag:53];
    y = [self addToggle:@"Loot #3: Vật Phẩm Rơi #3 (Mode 23/33)"  initial:c.dropSlot2Item3   y:y tag:54];
    y = [self addToggle:@"Loot #4: Vật Phẩm Rơi #4 (Mode 23/33)"  initial:c.dropSlot3Item4   y:y tag:55];
    y = [self addToggle:@"Loot #5: Mảnh Gunner (Chỉ Mode 33)"     initial:c.dropSlot4Piece   y:y tag:56];
    y += 4;

    [self.contentScroll addSubview:[self makeButton:@"Bơm Ngay Loot Đã Bật (Trận Này)" frame:CGRectMake(4, y, w - 8, 30) bg:purpleBtn action:@selector(onInjectDropsNow)]];
    y += 36;

    self.contentScroll.contentSize = CGSizeMake(w, y + 10);
}

- (void)refreshBuffBestStatus {
    if (!self.buffBestStatusLabel) return;
    CW3RuntimeSnapshot s = [[CW3Hooks shared] snapshot];
    NSString *modeTag = @"";
    if (s.battleMode == 3 || s.battleMode == 24) modeTag = @"(Map)";
    else if (s.battleMode == 23) modeTag = @"(Cry!)";
    else if (s.battleMode == 33) modeTag = @"(Gun)";
    else if (s.battleMode == 132) modeTag = @"(Tháp)";
    else if (s.battleMode == 39 || s.battleMode == 41) modeTag = @"(Raid)";

    NSString *extra = (s.battleMode == 132)
        ? [NSString stringWithFormat:@"Fl:%d", s.towerFloor]
        : [NSString stringWithFormat:@"Sc:%lld", (long long)s.battleScore];
    NSString *fb = self.buffBestFeedback.length > 0 ? self.buffBestFeedback : @"Bấm 'Full Buff Best' để cài sẵn mức an toàn 3 mode!";
    self.buffBestStatusLabel.text = [NSString stringWithFormat:
        @" Mode:%d%@ | Battle:%@ | Gold:%lld | %@\n Drops:[%d, %d, %d, %d, %d]\n %@",
        s.battleMode, modeTag, s.inBattle ? @"YES" : @"NO", (long long)s.battleGold, extra,
        s.battleDrops[0], s.battleDrops[1], s.battleDrops[2], s.battleDrops[3], s.battleDrops[4],
        fb];
}

- (void)buildWorldTab {
    CW3Config *c = [CW3Config shared];
    CGFloat w = self.contentScroll.bounds.size.width;
    CGFloat y = 4;

    y = [self addSectionHeader:@"— Tốc Độ, FPS & Camera —" y:y];
    y = [self addSlider:@"Game Speed"       min:1.0f max:20.0f val:c.gameSpeed       y:y tag:1];
    y = [self addSlider:@"Camera Zoom"      min:0.6f max:1.6f  val:c.cameraZoom      y:y tag:5];
    y = [self addSlider:@"Ally Giant Scale" min:1.0f max:3.0f  val:c.allyVisualScale y:y tag:6];

    UILabel *fpsLbl = [[UILabel alloc] initWithFrame:CGRectMake(4, y, w - 8, 17)];
    fpsLbl.text = @"FPS Giới Hạn (30 / 60 / 120):";
    fpsLbl.textColor = [UIColor colorWithRed:0.62 green:0.86 blue:1.0 alpha:1.0];
    fpsLbl.font = [UIFont systemFontOfSize:12];
    [self.contentScroll addSubview:fpsLbl];
    y += 19;

    UISegmentedControl *fpsSeg = [[UISegmentedControl alloc] initWithItems:@[@"Mặc Định (30)", @"60 FPS", @"120 FPS"]];
    fpsSeg.frame = CGRectMake(4, y, w - 8, 28);
    fpsSeg.selectedSegmentIndex = (c.targetFps == 120) ? 2 : ((c.targetFps == 60) ? 1 : 0);
    [fpsSeg setTitleTextAttributes:@{NSFontAttributeName: [UIFont boldSystemFontOfSize:11]} forState:UIControlStateNormal];
    [fpsSeg addTarget:self action:@selector(onTargetFpsChanged:) forControlEvents:UIControlEventValueChanged];
    [self.contentScroll addSubview:fpsSeg];
    y += 34;

    UIColor *teal = [UIColor colorWithRed:0.10 green:0.55 blue:0.58 alpha:1.0];
    UIColor *red  = [UIColor colorWithRed:0.72 green:0.18 blue:0.22 alpha:1.0];
    [self.contentScroll addSubview:[self makeButton:@"Reset Camera Zoom (1.0x)" frame:CGRectMake(4, y + 2, w - 8, 29) bg:teal action:@selector(onResetCameraZoom)]];
    y += 36;

    y = [self addToggle:@"Auto-Win Farm (Tự Phá Trụ 3s)" initial:c.autoWinFarm   y:y tag:49];
    y = [self addToggle:@"Skip Animation (2x Anim)"      initial:c.skipAnimation y:y tag:10];
    y = [self addToggle:@"Mini Enemies (Quái tí hon)"    initial:c.miniEnemies   y:y tag:33];
    y = [self addToggle:@"Verbose Network Log"           initial:c.verboseNetLog y:y tag:20];
    y += 6;
    [self.contentScroll addSubview:[self makeButton:@"Reset All Mod (Tắt Hết Về Mặc Định)" frame:CGRectMake(4, y, w - 8, 30) bg:red action:@selector(onResetAll)]];
    y += 36;

    self.contentScroll.contentSize = CGSizeMake(w, y + 10);
}

- (void)buildDebugTab {
    CGFloat w = self.contentScroll.bounds.size.width;
    CGFloat h = self.contentScroll.bounds.size.height;
    CGFloat btnW = (w - 16) / 3.0;

    UIColor *teal = [UIColor colorWithRed:0.10 green:0.55 blue:0.58 alpha:1.0];
    UIColor *gray = [UIColor colorWithWhite:0.25 alpha:1.0];
    UIColor *purple = [UIColor colorWithRed:0.42 green:0.30 blue:0.68 alpha:1.0];

    [self.contentScroll addSubview:[self makeButton:@"Copy Report"    frame:CGRectMake(4, 4, btnW, 28) bg:teal   action:@selector(onCopyReport)]];
    [self.contentScroll addSubview:[self makeButton:@"Save logs/"     frame:CGRectMake(8 + btnW, 4, btnW, 28) bg:teal   action:@selector(onSaveReport)]];
    [self.contentScroll addSubview:[self makeButton:@"Clear View"     frame:CGRectMake(12 + btnW * 2, 4, btnW, 28) bg:gray   action:@selector(onClearLogs)]];
    [self.contentScroll addSubview:[self makeButton:@"Share Log File" frame:CGRectMake(4, 36, w - 8, 28) bg:purple action:@selector(onShareLogFile)]];

    // Opening this tab is treated as "the user has now seen the current errors" —
    // clears the pill's red badge so it only reappears for NEW errors from here on.
    self.lastAckErrorCount = [[CW3Logger shared] errorCount];
    self.errorBadge.hidden = YES;

    UITextView *tv = [[UITextView alloc] initWithFrame:CGRectMake(4, 70, w - 8, MAX((CGFloat)150.0, h - 74.0))];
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

- (UIColor *)colorForLogLine:(NSString *)line {
    if ([line containsString:@"[CRSH]"]) return [UIColor colorWithRed:1.00 green:0.30 blue:0.30 alpha:1.0];
    if ([line containsString:@"[ERR "])  return [UIColor colorWithRed:1.00 green:0.50 blue:0.40 alpha:1.0];
    if ([line containsString:@"[WARN]"]) return [UIColor colorWithRed:1.00 green:0.80 blue:0.30 alpha:1.0];
    if ([line containsString:@"[HOOK]"]) return [UIColor colorWithRed:0.55 green:0.80 blue:1.00 alpha:1.0];
    if ([line containsString:@"[NET "])  return [UIColor colorWithRed:0.65 green:0.68 blue:0.92 alpha:1.0];
    return [UIColor colorWithRed:0.78 green:0.95 blue:0.82 alpha:1.0]; // default INFO green
}

- (void)appendDebugLine:(NSMutableAttributedString *)out text:(NSString *)text color:(UIColor *)color {
    UIFont *font = [UIFont fontWithName:@"Menlo" size:10] ?: [UIFont systemFontOfSize:10];
    NSDictionary *attrs = @{NSForegroundColorAttributeName: color, NSFontAttributeName: font};
    [out appendAttributedString:[[NSAttributedString alloc] initWithString:[text stringByAppendingString:@"\n"] attributes:attrs]];
}

- (void)refreshDebugView {
    if (!self.debugTextView) return;
    CW3RuntimeSnapshot s = [[CW3Hooks shared] snapshot];
    NSDictionary *hooks = [[CW3Logger shared] hookStatuses];
    UIColor *plain  = [UIColor colorWithRed:0.78 green:0.95 blue:0.82 alpha:1.0];
    UIColor *notice = [UIColor colorWithRed:1.00 green:0.80 blue:0.30 alpha:1.0];
    NSMutableAttributedString *out = [[NSMutableAttributedString alloc] init];

    [self appendDebugLine:out text:[[CW3Logger shared] aslrSummaryLine] color:plain];
    [self appendDebugLine:out text:[NSString stringWithFormat:@"GameState*: 0x%lx | Scene: %d | Mode: %d | InBattle: %@",
        (unsigned long)s.gameStatePtr, s.sceneId, s.battleMode, s.inBattle ? @"YES" : @"NO"] color:plain];
    [self appendDebugLine:out text:[NSString stringWithFormat:@"Entities: Ally=%d Enemy=%d | 7*Found=%d | Gold=%lld | Score=%lld",
        s.activeAllies, s.activeEnemies, s.sevenStarCount, (long long)s.battleGold, (long long)s.battleScore] color:plain];
    [self appendDebugLine:out text:[NSString stringWithFormat:@"Drops[0..4]: [%d, %d, %d, %d, %d]",
        s.battleDrops[0], s.battleDrops[1], s.battleDrops[2], s.battleDrops[3], s.battleDrops[4]] color:plain];

    NSUInteger errCount = [[CW3Logger shared] errorCount];
    NSUInteger warnCount = [[CW3Logger shared] warnCount];
    [self appendDebugLine:out text:[NSString stringWithFormat:@"Log dir: %@ | Errors: %lu | Warnings: %lu",
        [[CW3Logger shared] logsDirectoryPath], (unsigned long)errCount, (unsigned long)warnCount]
        color:(errCount > 0 ? [self colorForLogLine:@"[ERR "] : (warnCount > 0 ? notice : plain))];

    NSMutableString *hookLine = [NSMutableString stringWithString:@"Hooks:"];
    NSUInteger failedHooks = 0;
    for (NSString *k in [[hooks allKeys] sortedArrayUsingSelector:@selector(compare:)]) {
        BOOL ok = [hooks[k][@"ok"] boolValue];
        if (!ok) failedHooks++;
        [hookLine appendFormat:@" [%@:%@]", k, ok ? @"OK" : @"FAIL"];
    }
    [self appendDebugLine:out text:hookLine color:(failedHooks > 0 ? [self colorForLogLine:@"[ERR "] : plain)];
    if (failedHooks > 0) {
        [self appendDebugLine:out
                          text:[NSString stringWithFormat:@"<<< %lu HOOK(S) FAILED — mod may not work this launch >>>", (unsigned long)failedHooks]
                         color:[self colorForLogLine:@"[ERR "]];
    }
    [self appendDebugLine:out text:@"----------------------------------------" color:plain];

    // Show the most recent lines, but flag when an ERR/CRSH line happened
    // earlier than that window — otherwise a burst of NET/INFO logging
    // between refreshes can bury the one error that actually mattered.
    NSArray<NSString *> *lines = [[CW3Logger shared] recentLines];
    NSUInteger start = lines.count > 40 ? (lines.count - 40) : 0;
    NSUInteger missedIssues = 0;
    for (NSUInteger i = 0; i < start; i++) {
        NSString *ln = lines[i];
        if ([ln containsString:@"[ERR "] || [ln containsString:@"[CRSH]"]) missedIssues++;
    }
    if (missedIssues > 0) {
        [self appendDebugLine:out
                          text:[NSString stringWithFormat:@"(%lu earlier error/crash line(s) scrolled out of this view — see Copy Report for full history)", (unsigned long)missedIssues]
                         color:notice];
    }
    for (NSUInteger i = start; i < lines.count; i++) {
        NSString *ln = lines[i];
        [self appendDebugLine:out text:ln color:[self colorForLogLine:ln]];
    }
    self.debugTextView.attributedText = out;
}

#pragma mark - Actions

- (void)onToggleChanged:(UISwitch *)sw {
    CW3Config *c = [CW3Config shared];
    switch (sw.tag) {
        case 10: c.skipAnimation      = sw.on; break;
        case 11: c.towerGodMode       = sw.on; break;
        case 12: c.noCooldown         = sw.on; break;
        case 14: c.freeManaSpawn      = sw.on; break;
        case 15: c.noUnitCooldown     = sw.on; break;
        case 16: c.unitMaxLevel       = sw.on; break;
        case 17: c.unitMaxEnchant     = sw.on; break;
        case 18: c.unitMaxGiant       = sw.on; break;
        case 19: c.unitMaxPet         = sw.on; break;
        case 20: c.verboseNetLog      = sw.on; break;
        case 21: c.oneHitKill         = sw.on; break;
        case 22: c.enemyZeroAtk       = sw.on; break;
        case 23: c.enemyFreeze        = sw.on; break;
        case 24: c.deleteEnemyProj    = sw.on; break;
        case 25: c.antiFreeze         = sw.on; break;
        case 26: c.lockEnemyMana      = sw.on; break;
        case 27: c.infiniteArrows     = sw.on; break;
        case 28: c.noUnitLimit        = sw.on; break;
        case 29: c.autoSpamUnits      = sw.on; break;
        case 30: c.autoCastSkills     = sw.on; break;
        case 31: c.permSkillBuffs     = sw.on; break;
        case 32: c.permSpecStorm      = sw.on; break;
        case 33: c.miniEnemies        = sw.on; break;
        case 34: c.killAura           = sw.on; break;
        case 35: c.alwaysUnitUlt      = sw.on; break;
        case 36: c.megaKnockback      = sw.on; break;
        case 37: c.superArmor         = sw.on; break;
        case 38: c.turretAutoAim      = sw.on; break;
        case 39: c.turretAutoFire     = sw.on; break;
        case 40: c.turretRapidFire    = sw.on; break;
        case 41: c.turretMultiShot    = sw.on; break;
        case 42: c.disableEnemyTurret = sw.on; break;
        case 43: c.zeroManaCost       = sw.on; break;
        case 44: c.doubleSpawn        = sw.on; break;
        case 45: c.spawnShield        = sw.on; break;
        case 46: c.allCombatAuras     = sw.on; break;
        case 47:
            c.swap7StarUnit = sw.on;
            if (!sw.on) [[CW3Hooks shared] restoreOriginalDeckIfNeeded];
            break;
        case 49: c.autoWinFarm        = sw.on; break;
        case 50: c.enemyCurseAura     = sw.on; break;
        case 51: c.sealEnemySpawn     = sw.on; break;
        case 52: c.dropSlot0Gold      = sw.on; break;
        case 53: c.dropSlot1Crystal   = sw.on; break;
        case 54: c.dropSlot2Item3     = sw.on; break;
        case 55: c.dropSlot3Item4     = sw.on; break;
        case 56: c.dropSlot4Piece     = sw.on; break;
    }
    [c save];
    CW3LogInfo(@"UI", @"Toggle tag=%ld -> %@", (long)sw.tag, sw.on ? @"ON" : @"OFF");
}

- (void)onTargetFpsChanged:(UISegmentedControl *)seg {
    CW3Config *c = [CW3Config shared];
    NSInteger idx = seg.selectedSegmentIndex;
    c.targetFps = (idx == 2) ? 120 : ((idx == 1) ? 60 : 0);
    [c save];
    CW3LogInfo(@"UI", @"Target FPS -> %ld (0=Default)", (long)c.targetFps);
}

- (void)onBattleGoldModeChanged:(UISegmentedControl *)seg {
    CW3Config *c = [CW3Config shared];
    c.battleGoldMode = seg.selectedSegmentIndex;
    [c save];
    CW3LogInfo(@"UI", @"Battle Gold cap -> %ld (0=Off,1=8000,2=12000,3=15000,4=20000)", (long)c.battleGoldMode);
    [self refreshBuffBestStatus];
}

- (void)onScoreBoostModeChanged:(UISegmentedControl *)seg {
    CW3Config *c = [CW3Config shared];
    c.scoreBoostMode = seg.selectedSegmentIndex;
    [c save];
    CW3LogInfo(@"UI", @"Score boost -> %ld (0=Off,1=100M,2=1B,3=2B,4=9.99B)", (long)c.scoreBoostMode);
    [self refreshBuffBestStatus];
}

- (void)onPresetFullBuffBest {
    CW3Config *c = [CW3Config shared];
    c.battleGoldMode   = 1;   // 8,000 (verified credited on user's iPhone!)
    c.scoreBoostMode   = 0;   // Off: user only wants gold/crystal; a poisoned Score can make server reject the whole reward (result != 0)
    c.dropAmountIdx    = 1;   // +1 (proven 3/3 accepted in Gunner; safe test level for Mode 23 Crystal)
    c.dropSlot0Gold    = YES;
    c.dropSlot1Crystal = YES; // Auto-filtered to Mode 23 ONLY (never poisons Gunner Mode 33!)
    c.dropSlot4Piece   = YES; // Auto-filtered to Gunner Mode 33 ONLY
    [c save];
    CW3LogInfo(@"UI", @"Preset Full Buff Best: Gold=8000, Score=Off, Drop=+1 [Gold+Cry(M23)+Piece(M33)]");
    self.buffBestFeedback = @"Đã bật Full Buff Best (Gold 8K + Loot, Score Tắt)!";
    [self rebuildTabContent];
}

- (void)onPresetTowerRaidFarm {
    CW3Config *c = [CW3Config shared];
    c.towerGodMode   = YES;
    c.oneHitKill     = YES;
    c.allCombatAuras = YES;
    c.enemyCurseAura = YES;
    if (c.gameSpeed < 5.0f) c.gameSpeed = 5.0f;
    if (c.targetFps == 0)   c.targetFps = 60;
    [c save];
    CW3LogInfo(@"UI", @"Preset Tower+Raid Farm Combo ON (God+1Hit+Auras+Curse+5x+60FPS)");
    self.buffBestFeedback = @"Đã bật Combo Càn Tháp+Raid (God+1Hit+Auras+x5)!";
    [self refreshBuffBestStatus];
}

- (void)onInjectSafeGold {
    self.buffBestFeedback = [[CW3Hooks shared] injectBattleGold:8000LL];
    [self refreshBuffBestStatus];
}

- (void)onInjectMaxGold {
    self.buffBestFeedback = [[CW3Hooks shared] injectBattleGold:15000LL];
    [self refreshBuffBestStatus];
}

- (void)onDropAmountChanged:(UISegmentedControl *)seg {
    CW3Config *c = [CW3Config shared];
    c.dropAmountIdx = seg.selectedSegmentIndex;
    [c save];
    CW3LogInfo(@"UI", @"Drop boost amount idx -> %ld (0=Off,1=+1,2=+3,3=+5,4=+20)", (long)c.dropAmountIdx);
    [self refreshBuffBestStatus];
}

- (void)onInjectDropsNow {
    self.buffBestFeedback = [[CW3Hooks shared] injectBattleDropsNow];
    [self refreshBuffBestStatus];
}

- (void)onDeckSlotChanged:(UISegmentedControl *)seg {
    CW3Config *c = [CW3Config shared];
    c.targetDeckSlot = seg.selectedSegmentIndex;
    [c save];
    CW3LogInfo(@"UI", @"Target deck slot -> %ld (0=All)", (long)c.targetDeckSlot);
}

- (void)onSliderChanged:(UISlider *)sl {
    CW3Config *c = [CW3Config shared];
    switch (sl.tag) {
        case 1: c.gameSpeed        = sl.value; break;
        case 2: c.damageMultiplier = sl.value; break;
        case 3: c.hpMultiplier     = sl.value; break;
        case 4: c.moveSpeedMult    = sl.value; break;
        case 5: c.cameraZoom       = sl.value; break;
        case 6: c.allyVisualScale  = sl.value; break;
        case 7: c.attackSpeedMult  = sl.value; break;
        case 8: c.turretDmgMult    = sl.value; break;
    }
    UIView *v = [self.contentScroll viewWithTag:sl.tag + 1000];
    if ([v isKindOfClass:[UILabel class]]) {
        ((UILabel *)v).text = [NSString stringWithFormat:@"%.1f", sl.value];
    }
    [c save];
}

- (void)onInstantWin      { [[CW3Hooks shared] instantWinBattle]; }
- (void)onHealAll         { [[CW3Hooks shared] healAllAllies]; }
- (void)onPushbackEnemies { [[CW3Hooks shared] pushbackEnemies]; }
- (void)onPullEnemies     { [[CW3Hooks shared] pullEnemiesFront]; }
- (void)onStormMeteor     { [[CW3Hooks shared] triggerStormPreset:0]; }
- (void)onStormIce        { [[CW3Hooks shared] triggerStormPreset:1]; }
- (void)onStormApocalypse { [[CW3Hooks shared] triggerStormPreset:2]; }

- (void)onPrev7Star {
    [[CW3Hooks shared] step7StarUnit:-1];
    [self update7StarLabel];
}

- (void)onNext7Star {
    [[CW3Hooks shared] step7StarUnit:1];
    [self update7StarLabel];
}

- (void)update7StarLabel {
    if (!self.sevenStarLabel) return;
    CW3Config *c = [CW3Config shared];
    CW3RuntimeSnapshot s = [[CW3Hooks shared] snapshot];
    if (s.sevenStarCount > 0) {
        self.sevenStarLabel.text = [NSString stringWithFormat:@"7★ #%ld/%d (ID:%d)",
            (long)(c.sevenStarIndex % s.sevenStarCount) + 1, s.sevenStarCount, s.current7StarDefId];
    } else {
        self.sevenStarLabel.text = @"Vào trận để quét list 7★";
    }
}

- (void)onResetCameraZoom {
    [[CW3Hooks shared] resetCameraZoom];
    [self rebuildTabContent];
}

- (void)onResetAll {
    [[CW3Hooks shared] restoreOriginalDeckIfNeeded];
    [[CW3Hooks shared] resetCameraZoom];
    [[CW3Config shared] resetAll];
    [self rebuildTabContent];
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

- (UIViewController *)topViewControllerForPresenting {
    UIViewController *vc = self.hostWindow.rootViewController;
    while (vc.presentedViewController) vc = vc.presentedViewController;
    return vc;
}

- (void)onShareLogFile {
    [[CW3Logger shared] flush];
    NSString *path = [[CW3Logger shared] currentLogFilePath];
    if (path.length == 0 || ![[NSFileManager defaultManager] fileExistsAtPath:path]) {
        CW3LogWarn(@"DEBUG", @"Share Log File: no active session log file to share");
        [self refreshDebugView];
        return;
    }
    UIViewController *presenter = [self topViewControllerForPresenting];
    if (!presenter) {
        CW3LogWarn(@"DEBUG", @"Share Log File: no presentable view controller found");
        [self refreshDebugView];
        return;
    }
    NSURL *url = [NSURL fileURLWithPath:path];
    UIActivityViewController *share = [[UIActivityViewController alloc] initWithActivityItems:@[url]
                                                                           applicationActivities:nil];
    // iPad requires an anchor for the popover form of the share sheet.
    share.popoverPresentationController.sourceView = self.panelView ?: presenter.view;
    share.popoverPresentationController.sourceRect = CGRectMake(self.panelView.bounds.size.width / 2.0, 20, 1, 1);
    [presenter presentViewController:share animated:YES completion:nil];
    CW3LogInfo(@"DEBUG", @"Opened share sheet for %@", path.lastPathComponent);
}

@end
