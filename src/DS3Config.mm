#import "DS3Config.h"
#import "CW3Logger.h"

@interface DS3Config ()
- (void)applyDictionary:(NSDictionary *)d;
- (void)clamp;
- (NSDictionary *)dictionaryValue;
@end

@implementation DS3Config {
    NSMutableDictionary<NSString *, NSNumber *> *_stageCaps;
}

+ (instancetype)shared {
    static DS3Config *inst;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ inst = [[DS3Config alloc] init]; [inst load]; });
    return inst;
}

- (instancetype)init {
    self = [super init];
    if (!self) return nil;
    _stageCaps = [NSMutableDictionary dictionary];
    _goldTarget = 8000;
    _playtimeMult = 1.0;
    _autoCalStep = 250;
    _autoCalMax = 20000;
    _burstCount = 2;
    _burstIntervalMs = 1500;
    _dropAmount = 1;
    _slotGoldBox = YES;
    _slotCrystal = YES;
    _slotDrop3 = NO;
    _slotDrop4 = NO;
    _slotGunnerPiece = YES;
    _dropAmount0 = 1;
    _dropAmount1 = 1;
    _dropAmount2 = 1;
    _dropAmount3 = 1;
    _dropAmount4 = 1;
    _scoreTarget = 1000000000LL;
    _gunnerKills = 9999;
    _towerFloor = 100000;
    _slot6Value = 0;
    _slot9Value = 0;
    _raidSeqValue = 0;
    _autoKillDelayTicks = 180;
    _netRingOn = YES;
    _logMoneyDelta = YES;
    return self;
}

- (NSString *)path {
    NSString *docs = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject;
    return [docs stringByAppendingPathComponent:@"ds3_config.json"];
}

- (NSDictionary *)stageCaps { return [_stageCaps copy]; }

#pragma mark - persistence

- (void)load {
    NSData *data = [NSData dataWithContentsOfFile:[self path]];
    if (!data) return;
    NSDictionary *d = nil;
    @try { d = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil]; } @catch (NSException *ignored) {}
    if (![d isKindOfClass:[NSDictionary class]]) return;
    [self applyDictionary:d];
    if ([d[@"stageCaps"] isKindOfClass:[NSDictionary class]]) {
        for (NSString *k in d[@"stageCaps"]) {
            NSNumber *v = d[@"stageCaps"][k];
            if ([v isKindOfClass:[NSNumber class]]) [_stageCaps setObject:v forKey:[k description]];
        }
    }
}

- (void)applyDictionary:(NSDictionary *)d {
    #define DS3B(key, prop) if (d[@(#key)]) self.prop = [d[@(#key)] boolValue]
    #define DS3I(key, prop) if (d[@(#key)]) self.prop = [d[@(#key)] integerValue]
    #define DS3D(key, prop) if (d[@(#key)]) self.prop = [d[@(#key)] doubleValue]
    #define DS3L(key, prop) if (d[@(#key)]) self.prop = [d[@(#key)] longLongValue]
    DS3B(@"goldOverrideOn", goldOverrideOn);
    DS3L(@"goldTarget", goldTarget);
    DS3B(@"playtimeBoostOn", playtimeBoostOn);
    DS3D(@"playtimeMult", playtimeMult);
    DS3B(@"autoCalOn", autoCalOn);
    DS3I(@"autoCalStep", autoCalStep);
    DS3L(@"autoCalMax", autoCalMax);
    DS3B(@"dropOverrideOn", dropOverrideOn);
    DS3I(@"dropAmount", dropAmount);
    DS3B(@"slotGoldBox", slotGoldBox);
    DS3B(@"slotCrystal", slotCrystal);
    DS3B(@"slotDrop3", slotDrop3);
    DS3B(@"slotDrop4", slotDrop4);
    DS3B(@"slotGunnerPiece", slotGunnerPiece);
    DS3I(@"dropAmount0", dropAmount0);
    DS3I(@"dropAmount1", dropAmount1);
    DS3I(@"dropAmount2", dropAmount2);
    DS3I(@"dropAmount3", dropAmount3);
    DS3I(@"dropAmount4", dropAmount4);
    DS3B(@"scoreOn", scoreOn);
    DS3L(@"scoreTarget", scoreTarget);
    DS3B(@"gunnerKillsOn", gunnerKillsOn);
    DS3I(@"gunnerKills", gunnerKills);
    DS3B(@"towerFloorOn", towerFloorOn);
    DS3I(@"towerFloor", towerFloor);
    DS3B(@"slot6On", slot6On);
    DS3I(@"slot6Value", slot6Value);
    DS3B(@"slot9On", slot9On);
    DS3I(@"slot9Value", slot9Value);
    DS3B(@"raidSeqOn", raidSeqOn);
    DS3L(@"raidSeqValue", raidSeqValue);
    DS3B(@"burstOn", burstOn);
    DS3I(@"burstCount", burstCount);
    DS3I(@"burstIntervalMs", burstIntervalMs);
    DS3B(@"autoHealAllies", autoHealAllies);
    DS3B(@"autoKillTower", autoKillTower);
    DS3I(@"autoKillDelayTicks", autoKillDelayTicks);
    DS3B(@"netRingOn", netRingOn);
    DS3B(@"logMoneyDelta", logMoneyDelta);
    DS3B(@"autoCopySvr", autoCopySvr);
    #undef DS3B
    #undef DS3I
    #undef DS3D
    #undef DS3L
    [self clamp];
}

- (void)clamp {
    if (goldTarget < 0) goldTarget = 0;
    if (goldTarget > 2000000) goldTarget = 2000000;
    if (autoCalStep < 50) autoCalStep = 50;
    if (autoCalStep > 5000) autoCalStep = 5000;
    if (autoCalMax < autoCalStep) autoCalMax = autoCalStep;
    if (autoCalMax > 2000000) autoCalMax = 2000000;
    if (dropAmount < 0) dropAmount = 0;
    if (dropAmount > 500) dropAmount = 500;
    if (dropAmount0 > 500) dropAmount0 = 500;
    if (dropAmount1 > 500) dropAmount1 = 500;
    if (dropAmount2 > 500) dropAmount2 = 500;
    if (dropAmount3 > 500) dropAmount3 = 500;
    if (dropAmount4 > 500) dropAmount4 = 500;
    if (burstCount < 1) burstCount = 1;
    if (burstCount > 10) burstCount = 10;
    if (burstIntervalMs < 300) burstIntervalMs = 300;
    if (burstIntervalMs > 5000) burstIntervalMs = 5000;
    if (playtimeMult < 1.0) playtimeMult = 1.0;
    if (playtimeMult > 10.0) playtimeMult = 10.0;
    if (scoreTarget < 0) scoreTarget = 0;
    if (scoreTarget > 9990000000LL) scoreTarget = 9990000000LL;
    if (gunnerKills < 0) gunnerKills = 0;
    if (towerFloor < 0) towerFloor = 0;
    if (towerFloor > 100000) towerFloor = 100000;
}

- (NSDictionary *)dictionaryValue {
    return @{
        @"goldOverrideOn":  @(self.goldOverrideOn),
        @"goldTarget":      @(self.goldTarget),
        @"playtimeBoostOn": @(self.playtimeBoostOn),
        @"playtimeMult":    @(self.playtimeMult),
        @"autoCalOn":       @(self.autoCalOn),
        @"autoCalStep":     @(self.autoCalStep),
        @"autoCalMax":      @(self.autoCalMax),
        @"dropOverrideOn":  @(self.dropOverrideOn),
        @"dropAmount":      @(self.dropAmount),
        @"slotGoldBox":     @(self.slotGoldBox),
        @"slotCrystal":     @(self.slotCrystal),
        @"slotDrop3":       @(self.slotDrop3),
        @"slotDrop4":       @(self.slotDrop4),
        @"slotGunnerPiece": @(self.slotGunnerPiece),
        @"dropAmount0":     @(self.dropAmount0),
        @"dropAmount1":     @(self.dropAmount1),
        @"dropAmount2":     @(self.dropAmount2),
        @"dropAmount3":     @(self.dropAmount3),
        @"dropAmount4":     @(self.dropAmount4),
        @"scoreOn":         @(self.scoreOn),
        @"scoreTarget":     @(self.scoreTarget),
        @"gunnerKillsOn":   @(self.gunnerKillsOn),
        @"gunnerKills":     @(self.gunnerKills),
        @"towerFloorOn":    @(self.towerFloorOn),
        @"towerFloor":      @(self.towerFloor),
        @"slot6On":         @(self.slot6On),
        @"slot6Value":      @(self.slot6Value),
        @"slot9On":         @(self.slot9On),
        @"slot9Value":      @(self.slot9Value),
        @"raidSeqOn":       @(self.raidSeqOn),
        @"raidSeqValue":    @(self.raidSeqValue),
        @"burstOn":         @(self.burstOn),
        @"burstCount":      @(self.burstCount),
        @"burstIntervalMs": @(self.burstIntervalMs),
        @"autoHealAllies":  @(self.autoHealAllies),
        @"autoKillTower":   @(self.autoKillTower),
        @"autoKillDelayTicks": @(self.autoKillDelayTicks),
        @"netRingOn":       @(self.netRingOn),
        @"logMoneyDelta":   @(self.logMoneyDelta),
        @"autoCopySvr":     @(self.autoCopySvr),
        @"stageCaps":       [_stageCaps copy],
    };
}

- (void)save {
    NSData *data = [NSJSONSerialization dataWithJSONObject:[self dictionaryValue] options:NSJSONWritingPrettyPrinted error:nil];
    if (data) [data writeToFile:[self path] atomically:YES];
}

- (NSString *)exportJSON {
    NSData *data = [NSJSONSerialization dataWithJSONObject:[self dictionaryValue] options:NSJSONWritingPrettyPrinted error:nil];
    return data ? [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] : @"{}";
}

- (BOOL)importJSON:(NSString *)json {
    if (![json isKindOfClass:[NSString class]]) return NO;
    NSData *data = [json dataUsingEncoding:NSUTF8StringEncoding];
    NSDictionary *d = nil;
    @try { d = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil]; } @catch (NSException *ignored) {}
    if (![d isKindOfClass:[NSDictionary class]]) return NO;
    [self applyDictionary:d];
    if ([d[@"stageCaps"] isKindOfClass:[NSDictionary class]]) {
        [_stageCaps removeAllObjects];
        for (NSString *k in d[@"stageCaps"]) {
            NSNumber *v = d[@"stageCaps"][k];
            if ([v isKindOfClass:[NSNumber class]]) [_stageCaps setObject:v forKey:[k description]];
        }
    }
    [self save];
    return YES;
}

#pragma mark - calibration store

- (void)rememberCap:(int64_t)cap forStage:(NSString *)stage {
    if (!stage.length) return;
    int64_t prev = [(_stageCaps[stage] ?: @0) longLongValue];
    if (cap > prev) _stageCaps[stage] = @(cap);
}

- (int64_t)capForStage:(NSString *)stage {
    if (!stage.length) return 0;
    return [(_stageCaps[stage] ?: @0) longLongValue];
}

- (void)clearCaps {
    [_stageCaps removeAllObjects];
}

@end
