#import "DS3Config.h"
#import "CW3Logger.h"
#import <objc/runtime.h>
#import <math.h>
#import <string.h>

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
    _autoLogOn = YES;
    _dropAutoOn = NO;
    _playtimeProbeOn = YES;
    _lastCrystal = -1;
    _goldTarget = 8000;
    _playtimeMult = 1.0;
    _autoCalStep = 250;
    _autoCalMax = 20000;
    _burstCount = 2;
    _burstIntervalMs = 1500;
    _dropAmount = 1;
    _dropExtraModesOn = NO;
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
    _scoreTarget = 100000000LL;
    _raidExistingScore = 1000LL;
    _raidAcquiredScore = 999999LL;
    _raidCurrentScore = 1000999LL;
    _teamExistingScore = 1000LL;
    _teamAcquiredScore = 999999LL;
    _teamCurrentScore = 1000999LL;
    _gunnerScoreTarget = 100000000LL;
    _gunnerKills = 9999;
    _gunnerP0Value = 0;
    _gunnerP2Value = 0;
    _towerFloor = 100000;
    _slot6Value = 0;
    _slot9Value = 0;
    _raidSeqValue = 0;
    _autoKillDelayTicks = 180;
    _autoWinMapDelayTicks = 40;
    _stageSpoofValue = 200;
    _expectedStageValue = 1;
    _raidStage = 0;
    _raidLevel = 0;
    _raidLimit = 0;
    _raidStepTarget = 9999;
    _teamFieldA = 0;
    _teamFieldB = 0;
    _shopQty = 5;
    _mode23WaveValue = 0;
    _token160Value = 0;
    _token170Value = 0;
    _mode39FieldValue = 0;
    _mode41FieldAValue = 0;
    _mode41FieldBValue = 0;
    _walletGoldTarget = 99999999LL;
    _walletGreenTarget = 99999LL;
    _walletPurpleTarget = 999999LL;
    _dailyPointTarget = 999999LL;
    _heartTarget = 999LL;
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
    // JSON null/arrays/dictionaries must never reach KVC numeric selectors.
    #define DS3B(key, prop) if ([d[@(#key)] isKindOfClass:[NSNumber class]]) self.prop = [d[@(#key)] boolValue]
    #define DS3I(key, prop) if ([d[@(#key)] isKindOfClass:[NSNumber class]]) self.prop = [d[@(#key)] integerValue]
    #define DS3D(key, prop) if ([d[@(#key)] isKindOfClass:[NSNumber class]]) self.prop = [d[@(#key)] doubleValue]
    #define DS3L(key, prop) if ([d[@(#key)] isKindOfClass:[NSNumber class]]) self.prop = [d[@(#key)] longLongValue]
    DS3B(@"autoMode", autoMode);
    DS3B(@"autoLogOn", autoLogOn);
    DS3B(@"dropAutoOn", dropAutoOn);
    DS3B(@"playtimeProbeOn", playtimeProbeOn);
    DS3L(@"lastCrystal", lastCrystal);
    DS3B(@"goldOverrideOn", goldOverrideOn);
    DS3L(@"goldTarget", goldTarget);
    DS3B(@"playtimeBoostOn", playtimeBoostOn);
    DS3D(@"playtimeMult", playtimeMult);
    DS3B(@"autoCalOn", autoCalOn);
    DS3I(@"autoCalStep", autoCalStep);
    DS3L(@"autoCalMax", autoCalMax);
    DS3B(@"dropOverrideOn", dropOverrideOn);
    DS3B(@"dropExtraModesOn", dropExtraModesOn);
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
    DS3B(@"raidScoreOn", raidScoreOn);
    DS3L(@"raidExistingScore", raidExistingScore);
    DS3L(@"raidAcquiredScore", raidAcquiredScore);
    DS3L(@"raidCurrentScore", raidCurrentScore);
    DS3B(@"teamScoreOn", teamScoreOn);
    DS3L(@"teamExistingScore", teamExistingScore);
    DS3L(@"teamAcquiredScore", teamAcquiredScore);
    DS3L(@"teamCurrentScore", teamCurrentScore);
    DS3B(@"gunnerScoreOn", gunnerScoreOn);
    DS3L(@"gunnerScoreTarget", gunnerScoreTarget);
    DS3B(@"gunnerKillsOn", gunnerKillsOn);
    DS3I(@"gunnerKills", gunnerKills);
    DS3B(@"gunnerP0On", gunnerP0On);
    DS3I(@"gunnerP0Value", gunnerP0Value);
    DS3B(@"gunnerP2On", gunnerP2On);
    DS3I(@"gunnerP2Value", gunnerP2Value);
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
    DS3B(@"autoKillNonMap", autoKillNonMap);
    DS3I(@"autoKillDelayTicks", autoKillDelayTicks);
    DS3B(@"autoWinMap", autoWinMap);
    DS3I(@"autoWinMapDelayTicks", autoWinMapDelayTicks);
    DS3B(@"stageSpoofOn", stageSpoofOn);
    DS3I(@"stageSpoofValue", stageSpoofValue);
    DS3B(@"expectedStageOn", expectedStageOn);
    DS3I(@"expectedStageValue", expectedStageValue);
    DS3B(@"slot4On", slot4On);
    DS3I(@"slot4Value", slot4Value);
    DS3B(@"slot5On", slot5On);
    DS3I(@"slot5Value", slot5Value);
    DS3B(@"slot7On", slot7On);
    DS3I(@"slot7Value", slot7Value);
    DS3B(@"slot8On", slot8On);
    DS3I(@"slot8Value", slot8Value);
    DS3B(@"raidTamperOn", raidTamperOn);
    DS3I(@"raidStage", raidStage);
    DS3I(@"raidLevel", raidLevel);
    DS3I(@"raidLimit", raidLimit);
    DS3B(@"teamFieldOn", teamFieldOn);
    DS3I(@"teamFieldA", teamFieldA);
    DS3I(@"teamFieldB", teamFieldB);
    DS3B(@"raidStepOn", raidStepOn);
    DS3L(@"raidStepTarget", raidStepTarget);
    DS3B(@"shopQtyOn", shopQtyOn);
    DS3I(@"shopQty", shopQty);
    DS3B(@"mode23WaveOn", mode23WaveOn);
    DS3I(@"mode23WaveValue", mode23WaveValue);
    DS3B(@"token160On", token160On);
    DS3I(@"token160Value", token160Value);
    DS3B(@"token170On", token170On);
    DS3I(@"token170Value", token170Value);
    DS3B(@"mode39FieldOn", mode39FieldOn);
    DS3I(@"mode39FieldValue", mode39FieldValue);
    DS3B(@"mode41FieldAOn", mode41FieldAOn);
    DS3I(@"mode41FieldAValue", mode41FieldAValue);
    DS3B(@"mode41FieldBOn", mode41FieldBOn);
    DS3I(@"mode41FieldBValue", mode41FieldBValue);
    DS3B(@"walletBypassOn", walletBypassOn);
    DS3L(@"walletGoldTarget", walletGoldTarget);
    DS3L(@"walletGreenTarget", walletGreenTarget);
    DS3L(@"walletPurpleTarget", walletPurpleTarget);
    DS3B(@"dailyBypassOn", dailyBypassOn);
    DS3L(@"dailyPointTarget", dailyPointTarget);
    DS3B(@"heartBypassOn", heartBypassOn);
    DS3L(@"heartTarget", heartTarget);
    DS3B(@"netRingOn", netRingOn);
    DS3B(@"logMoneyDelta", logMoneyDelta);
    DS3B(@"autoCopySvr", autoCopySvr);
    #undef DS3B
    #undef DS3I
    #undef DS3D
    #undef DS3L
    [self clamp];
}

- (BOOL)setFieldValue:(id)value forKey:(NSString *)key error:(NSString **)error {
    if (![key isKindOfClass:[NSString class]] || key.length == 0) {
        if (error) *error = @"need key";
        return NO;
    }
    if (![value isKindOfClass:[NSNumber class]]) {
        if (error) *error = @"value must be a JSON number or boolean";
        return NO;
    }
    objc_property_t prop = class_getProperty([DS3Config class], key.UTF8String);
    const char *attrs = prop ? property_getAttributes(prop) : NULL;
    if (!prop || !attrs || attrs[0] != 'T' || attrs[1] == '@' || strstr(attrs, ",R")) {
        if (error) *error = @"unknown or read-only DS3Config property";
        return NO;
    }
    char type = attrs[1];
    NSNumber *normalized = nil;
    if (type == 'c' || type == 'B') {
        normalized = @([value boolValue]);
    } else if (strchr("iIsSlLqQ", type)) {
        normalized = @([value longLongValue]);
    } else if (type == 'f' || type == 'd') {
        double dv = [value doubleValue];
        if (!isfinite(dv)) {
            if (error) *error = @"non-finite number";
            return NO;
        }
        normalized = @(dv);
    } else {
        if (error) *error = @"unsupported DS3Config property type";
        return NO;
    }
    @try {
        [self setValue:normalized forKey:key];
    } @catch (NSException *ex) {
        if (error) *error = ex.reason ?: @"set failed";
        return NO;
    }
    [self clamp];
    if (error) *error = nil;
    return YES;
}

- (void)clamp {
    if (_goldTarget < 0) _goldTarget = 0;
    if (_goldTarget < 0) _goldTarget = 0;
    if (_goldTarget > 2147483647LL) _goldTarget = 2147483647LL;
    if (_autoCalStep < 1) _autoCalStep = 1;
    if (_autoCalStep > 2147483647LL) _autoCalStep = 2147483647LL;
    if (_autoCalMax < _autoCalStep) _autoCalMax = _autoCalStep;
    if (_autoCalMax > 2147483647LL) _autoCalMax = 2147483647LL;
    if (_dropAmount < 0) _dropAmount = 0;
    if (_dropAmount > 2147483647LL) _dropAmount = 2147483647LL;
    if (_dropAmount0 < 0) _dropAmount0 = 0;
    if (_dropAmount1 < 0) _dropAmount1 = 0;
    if (_dropAmount2 < 0) _dropAmount2 = 0;
    if (_dropAmount3 < 0) _dropAmount3 = 0;
    if (_dropAmount4 < 0) _dropAmount4 = 0;
    if (_dropAmount0 > 21474836LL) _dropAmount0 = 21474836LL; // slot 0 is multiplied by 100 in int32
    if (_dropAmount1 > 2147483647LL) _dropAmount1 = 2147483647LL;
    if (_dropAmount2 > 2147483647LL) _dropAmount2 = 2147483647LL;
    if (_dropAmount3 > 2147483647LL) _dropAmount3 = 2147483647LL;
    if (_dropAmount4 > 2147483647LL) _dropAmount4 = 2147483647LL;
    if (_burstCount < 1) _burstCount = 1;
    if (_burstIntervalMs < 0) _burstIntervalMs = 0;
    if (_playtimeMult < 1.0) _playtimeMult = 1.0;
    if (_scoreTarget < 0) _scoreTarget = 0;
    if (_scoreTarget > 9000000000000000LL) _scoreTarget = 9000000000000000LL;
    if (_raidExistingScore < 0) _raidExistingScore = 0;
    if (_raidExistingScore > 2147483647LL) _raidExistingScore = 2147483647LL;
    if (_raidAcquiredScore < 0) _raidAcquiredScore = 0;
    if (_raidAcquiredScore > 2147483647LL) _raidAcquiredScore = 2147483647LL;
    if (_raidCurrentScore < 0) _raidCurrentScore = 0;
    if (_raidCurrentScore > 2147483647LL) _raidCurrentScore = 2147483647LL;
    if (_teamExistingScore < 0) _teamExistingScore = 0;
    if (_teamExistingScore > 2147483647LL) _teamExistingScore = 2147483647LL;
    if (_teamAcquiredScore < 0) _teamAcquiredScore = 0;
    if (_teamAcquiredScore > 2147483647LL) _teamAcquiredScore = 2147483647LL;
    if (_teamCurrentScore < 0) _teamCurrentScore = 0;
    if (_teamCurrentScore > 2147483647LL) _teamCurrentScore = 2147483647LL;
    if (_gunnerScoreTarget < 0) _gunnerScoreTarget = 0;
    if (_gunnerScoreTarget > 2147483647LL) _gunnerScoreTarget = 2147483647LL;
    if (_gunnerKills < 0) _gunnerKills = 0;
    if (_gunnerKills > 2147483647LL) _gunnerKills = 2147483647LL;
    if (_gunnerP0Value < 0) _gunnerP0Value = 0;
    if (_gunnerP0Value > 2147483647LL) _gunnerP0Value = 2147483647LL;
    if (_gunnerP2Value < 0) _gunnerP2Value = 0;
    if (_gunnerP2Value > 2147483647LL) _gunnerP2Value = 2147483647LL;
    if (_towerFloor < 0) _towerFloor = 0;
    if (_towerFloor > 2147483647LL) _towerFloor = 2147483647LL;
    if (_stageSpoofValue < 1) _stageSpoofValue = 1;
    if (_stageSpoofValue > 2147483647LL) _stageSpoofValue = 2147483647LL;
    if (_expectedStageValue < 1) _expectedStageValue = 1;
    if (_expectedStageValue > 2147483647LL) _expectedStageValue = 2147483647LL;
    if (_slot4Value < 0) _slot4Value = 0;
    if (_slot4Value > 1) _slot4Value = 1;
    if (_slot5Value < 0) _slot5Value = 0;
    if (_slot5Value > 1) _slot5Value = 1;
    if (_slot6Value < -2147483648LL) _slot6Value = -2147483648LL;
    if (_slot6Value > 2147483647LL) _slot6Value = 2147483647LL;
    if (_slot7Value < 0) _slot7Value = 0;
    if (_slot7Value > 2147483647LL) _slot7Value = 2147483647LL;
    if (_slot8Value < 0) _slot8Value = 0;
    if (_slot8Value > 2147483647LL) _slot8Value = 2147483647LL;
    if (_slot9Value < -2147483648LL) _slot9Value = -2147483648LL;
    if (_slot9Value > 2147483647LL) _slot9Value = 2147483647LL;
    if (_raidSeqValue < 0) _raidSeqValue = 0;
    if (_raidSeqValue > 2147483647LL) _raidSeqValue = 2147483647LL;
    if (_raidStage < 0) _raidStage = 0;
    if (_raidLevel < 0) _raidLevel = 0;
    if (_raidLimit < 0) _raidLimit = 0;
    if (_raidStage > 2147483647LL) _raidStage = 2147483647LL;
    if (_raidLevel > 2147483647LL) _raidLevel = 2147483647LL;
    if (_raidLimit > 2147483647LL) _raidLimit = 2147483647LL;
    if (_shopQty < 1) _shopQty = 1;
    if (_shopQty > 2147483647LL) _shopQty = 2147483647LL;
    if (_raidStepTarget < 0) _raidStepTarget = 0;
    if (_raidStepTarget > 2147483647LL) _raidStepTarget = 2147483647LL;
    if (_mode23WaveValue < 0) _mode23WaveValue = 0;
    if (_mode23WaveValue > 2147483647LL) _mode23WaveValue = 2147483647LL;
    if (_token160Value < 0) _token160Value = 0;
    if (_token160Value > 2147483647LL) _token160Value = 2147483647LL;
    if (_token170Value < 0) _token170Value = 0;
    if (_token170Value > 2147483647LL) _token170Value = 2147483647LL;
    if (_mode39FieldValue < 0) _mode39FieldValue = 0;
    if (_mode39FieldValue > 2147483647LL) _mode39FieldValue = 2147483647LL;
    if (_mode41FieldAValue < 0) _mode41FieldAValue = 0;
    if (_mode41FieldAValue > 2147483647LL) _mode41FieldAValue = 2147483647LL;
    if (_mode41FieldBValue < 0) _mode41FieldBValue = 0;
    if (_mode41FieldBValue > 2147483647LL) _mode41FieldBValue = 2147483647LL;
    if (_walletGoldTarget < 0) _walletGoldTarget = 0;
    if (_walletGoldTarget > 2147483647LL) _walletGoldTarget = 2147483647LL;
    if (_walletGreenTarget < 0) _walletGreenTarget = 0;
    if (_walletGreenTarget > 2147483647LL) _walletGreenTarget = 2147483647LL;
    if (_walletPurpleTarget < 0) _walletPurpleTarget = 0;
    if (_walletPurpleTarget > 2147483647LL) _walletPurpleTarget = 2147483647LL;
    if (_dailyPointTarget < 0) _dailyPointTarget = 0;
    if (_dailyPointTarget > 2147483647LL) _dailyPointTarget = 2147483647LL;
    if (_heartTarget < 0) _heartTarget = 0;
    if (_heartTarget > 2147483647LL) _heartTarget = 2147483647LL;
}

- (NSDictionary *)dictionaryValue {
    return @{
        @"autoMode":        @(self.autoMode),
        @"autoLogOn":       @(self.autoLogOn),
        @"dropAutoOn":      @(self.dropAutoOn),
        @"playtimeProbeOn": @(self.playtimeProbeOn),
        @"lastCrystal":     @(self.lastCrystal),
        @"goldOverrideOn":  @(self.goldOverrideOn),
        @"goldTarget":      @(self.goldTarget),
        @"playtimeBoostOn": @(self.playtimeBoostOn),
        @"playtimeMult":    @(self.playtimeMult),
        @"autoCalOn":       @(self.autoCalOn),
        @"autoCalStep":     @(self.autoCalStep),
        @"autoCalMax":      @(self.autoCalMax),
        @"dropOverrideOn":  @(self.dropOverrideOn),
        @"dropExtraModesOn": @(self.dropExtraModesOn),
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
        @"raidScoreOn":     @(self.raidScoreOn),
        @"raidExistingScore": @(self.raidExistingScore),
        @"raidAcquiredScore": @(self.raidAcquiredScore),
        @"raidCurrentScore":  @(self.raidCurrentScore),
        @"teamScoreOn":     @(self.teamScoreOn),
        @"teamExistingScore": @(self.teamExistingScore),
        @"teamAcquiredScore": @(self.teamAcquiredScore),
        @"teamCurrentScore":  @(self.teamCurrentScore),
        @"gunnerScoreOn":   @(self.gunnerScoreOn),
        @"gunnerScoreTarget": @(self.gunnerScoreTarget),
        @"gunnerKillsOn":   @(self.gunnerKillsOn),
        @"gunnerKills":     @(self.gunnerKills),
        @"gunnerP0On":      @(self.gunnerP0On),
        @"gunnerP0Value":   @(self.gunnerP0Value),
        @"gunnerP2On":      @(self.gunnerP2On),
        @"gunnerP2Value":   @(self.gunnerP2Value),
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
        @"autoKillNonMap":  @(self.autoKillNonMap),
        @"autoKillDelayTicks": @(self.autoKillDelayTicks),
        @"autoWinMap":      @(self.autoWinMap),
        @"autoWinMapDelayTicks": @(self.autoWinMapDelayTicks),
        @"stageSpoofOn":    @(self.stageSpoofOn),
        @"stageSpoofValue": @(self.stageSpoofValue),
        @"expectedStageOn": @(self.expectedStageOn),
        @"expectedStageValue": @(self.expectedStageValue),
        @"slot4On":         @(self.slot4On),
        @"slot4Value":      @(self.slot4Value),
        @"slot5On":         @(self.slot5On),
        @"slot5Value":      @(self.slot5Value),
        @"slot7On":         @(self.slot7On),
        @"slot7Value":      @(self.slot7Value),
        @"slot8On":         @(self.slot8On),
        @"slot8Value":      @(self.slot8Value),
        @"raidTamperOn":    @(self.raidTamperOn),
        @"raidStage":       @(self.raidStage),
        @"raidLevel":       @(self.raidLevel),
        @"raidLimit":       @(self.raidLimit),
        @"teamFieldOn":     @(self.teamFieldOn),
        @"teamFieldA":      @(self.teamFieldA),
        @"teamFieldB":      @(self.teamFieldB),
        @"raidStepOn":      @(self.raidStepOn),
        @"raidStepTarget":  @(self.raidStepTarget),
        @"shopQtyOn":       @(self.shopQtyOn),
        @"shopQty":         @(self.shopQty),
        @"mode23WaveOn":    @(self.mode23WaveOn),
        @"mode23WaveValue": @(self.mode23WaveValue),
        @"token160On":      @(self.token160On),
        @"token160Value":   @(self.token160Value),
        @"token170On":      @(self.token170On),
        @"token170Value":   @(self.token170Value),
        @"mode39FieldOn":   @(self.mode39FieldOn),
        @"mode39FieldValue": @(self.mode39FieldValue),
        @"mode41FieldAOn":  @(self.mode41FieldAOn),
        @"mode41FieldAValue": @(self.mode41FieldAValue),
        @"mode41FieldBOn":  @(self.mode41FieldBOn),
        @"mode41FieldBValue": @(self.mode41FieldBValue),
        @"walletBypassOn":  @(self.walletBypassOn),
        @"walletGoldTarget": @(self.walletGoldTarget),
        @"walletGreenTarget": @(self.walletGreenTarget),
        @"walletPurpleTarget": @(self.walletPurpleTarget),
        @"dailyBypassOn":   @(self.dailyBypassOn),
        @"dailyPointTarget": @(self.dailyPointTarget),
        @"heartBypassOn":   @(self.heartBypassOn),
        @"heartTarget":     @(self.heartTarget),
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
