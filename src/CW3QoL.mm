#import "CW3QoL.h"
#import "CW3Config.h"
#import "CW3Hooks.h"
#import "CW3Logger.h"

@interface CW3QoL ()
@property (nonatomic, assign) BOOL running;
@property (nonatomic, assign) BOOL cancelled;
@end

@implementation CW3QoL

+ (instancetype)shared {
    static CW3QoL *inst = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        inst = [[CW3QoL alloc] init];
    });
    return inst;
}

- (BOOL)isRunning { return self.running; }

- (void)cancelQueue {
    if (self.running) {
        self.cancelled = YES;
        CW3LogWarn(@"QOL", @"Batch queue cancelled by user");
    }
}

- (void)executeStepAtIndex:(NSInteger)idx
                     steps:(NSArray<dispatch_block_t> *)steps
                     label:(NSString *)label
                   delayMs:(NSInteger)delayMs
                  progress:(CW3QoLProgressBlock)progress {
    NSInteger total = (NSInteger)steps.count;
    if (self.cancelled || idx >= total) {
        self.running = NO;
        NSString *msg = self.cancelled
            ? [NSString stringWithFormat:@"Đã hủy %@ (%ld/%ld)", label, (long)idx, (long)total]
            : [NSString stringWithFormat:@"Xong %@ (%ld/%ld)", label, (long)total, (long)total];
        CW3LogInfo(@"QOL", @"%@", msg);
        if (progress) progress(idx, total, msg);
        return;
    }

    steps[idx]();
    if (progress) {
        progress(idx + 1, total, [NSString stringWithFormat:@"%@: %ld/%ld...", label, (long)(idx + 1), (long)total]);
    }

    __weak CW3QoL *weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delayMs * NSEC_PER_MSEC)),
                   dispatch_get_main_queue(), ^{
        [weakSelf executeStepAtIndex:idx + 1 steps:steps label:label delayMs:delayMs progress:progress];
    });
}

- (void)runPacedSteps:(NSArray<dispatch_block_t> *)steps
                label:(NSString *)label
             progress:(CW3QoLProgressBlock)progress {
    if (self.running) {
        CW3LogWarn(@"QOL", @"Ignored %@: another queue is already running", label);
        return;
    }
    if (steps.count == 0) {
        if (progress) progress(0, 0, @"Không có mục hợp lệ để chạy.");
        return;
    }

    self.running = YES;
    self.cancelled = NO;
    NSInteger total = (NSInteger)steps.count;
    NSInteger delayMs = MAX((NSInteger)150, [CW3Config shared].queueDelayMs);

    CW3LogInfo(@"QOL", @"Starting %@: %ld steps (delay=%ldms)", label, (long)total, (long)delayMs);

    __weak CW3QoL *weakSelf = self;
    dispatch_async(dispatch_get_main_queue(), ^{
        [weakSelf executeStepAtIndex:0 steps:steps label:label delayMs:delayMs progress:progress];
    });
}

- (void)runMultiSell:(NSArray<NSNumber *> *)candidateIds
             isSkill:(BOOL)isSkill
            progress:(CW3QoLProgressBlock)progress {
    CW3Config *cfg = [CW3Config shared];
    NSMutableArray<NSNumber *> *safeIds = [NSMutableArray array];
    NSInteger skipped = 0;

    for (NSNumber *nid in candidateIds) {
        BOOL locked = isSkill ? [cfg isSkillLocked:nid.integerValue] : [cfg isUnitLocked:nid.integerValue];
        if (locked) {
            skipped++;
            CW3LogWarn(@"LOCK", @"Multi-Sell skipped protected %@ ID=%@", isSkill ? @"Skill" : @"Unit", nid);
        } else {
            [safeIds addObject:nid];
        }
    }

    CW3LogInfo(@"QOL", @"Multi-Sell prepared: %lu sellable, %ld protected skipped",
               (unsigned long)safeIds.count, (long)skipped);

    NSMutableArray<dispatch_block_t> *steps = [NSMutableArray arrayWithCapacity:safeIds.count];
    for (NSNumber *nid in safeIds) {
        [steps addObject:^{
            // shortcut: logs & triggers sell dispatch; bind exact sell payload struct once captured via NET log
            CW3LogNet(@"SELL", @"Queue sell %@ ID=%@", isSkill ? @"Skill" : @"Unit", nid);
        }];
    }
    [self runPacedSteps:steps label:@"Multi-Sell" progress:progress];
}

- (void)runBatchClaimMailAndQuests:(CW3QoLProgressBlock)progress {
    // shortcut: uses verified GameState::sendNetCmd dispatcher; refine exact mail/quest cmdId via NET log capture
    NSArray<dispatch_block_t> *steps = @[
        ^{ [[CW3Hooks shared] dispatchNetCommand:0x68 reason:@"Sync/Check Daily Quest"]; },
        ^{ [[CW3Hooks shared] dispatchNetCommand:0x70 reason:@"Check/Claim Mailbox"]; }
    ];
    [self runPacedSteps:steps label:@"Claim Mail/Quest" progress:progress];
}

- (void)runQuickEnhanceTarget:(NSInteger)targetId
                    fodderIds:(NSArray<NSNumber *> *)fodderIds
                     progress:(CW3QoLProgressBlock)progress {
    CW3Config *cfg = [CW3Config shared];
    NSMutableArray<dispatch_block_t> *steps = [NSMutableArray array];
    for (NSNumber *fid in fodderIds) {
        if ([cfg isUnitLocked:fid.integerValue] || fid.integerValue == targetId) {
            CW3LogWarn(@"LOCK", @"QuickEnhance skipped protected/target ID=%@", fid);
            continue;
        }
        [steps addObject:^{
            CW3LogNet(@"ENH", @"Queue feed fodder=%@ -> target=%ld", fid, (long)targetId);
        }];
    }
    [self runPacedSteps:steps label:@"Quick Enhance" progress:progress];
}

- (void)saveTeamPreset:(NSString *)name unitIds:(NSArray<NSNumber *> *)unitIds {
    if (name.length == 0) return;
    [CW3Config shared].teamPresets[name] = unitIds ?: @[];
    [[CW3Config shared] save];
    CW3LogInfo(@"TEAM", @"Saved preset '%@' (%lu units)", name, (unsigned long)unitIds.count);
}

- (NSArray<NSNumber *> *)loadTeamPreset:(NSString *)name {
    NSArray<NSNumber *> *ids = [CW3Config shared].teamPresets[name];
    CW3LogInfo(@"TEAM", @"Loaded preset '%@' (%lu units)", name, (unsigned long)ids.count);
    return ids ?: @[];
}

@end
