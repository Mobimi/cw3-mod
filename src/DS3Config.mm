#import "DS3Config.h"
#import "CW3Logger.h"

@implementation DS3Config

+ (instancetype)shared {
    static DS3Config *inst;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ inst = [[DS3Config alloc] init]; [inst load]; });
    return inst;
}

- (instancetype)init {
    self = [super init];
    if (!self) return nil;
    _goldTarget = 8000;
    _playtimeMult = 1.0;
    _burstCount = 0;
    _burstIntervalMs = 1500;
    _dropAmount = 1;
    _slotGoldBox = YES;
    _slotCrystal = YES;
    _slotDrop3 = NO;
    _slotDrop4 = NO;
    _slotGunnerPiece = YES;
    _autoKillDelayTicks = 180;
    _netRingOn = YES;
    _logMoneyDelta = YES;
    return self;
}

- (NSString *)path {
    NSString *docs = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject;
    return [docs stringByAppendingPathComponent:@"ds3_config.json"];
}

- (void)load {
    NSData *data = [NSData dataWithContentsOfFile:[self path]];
    if (!data) return;
    NSDictionary *d = nil;
    @try { d = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil]; } @catch (NSException *ignored) {}
    if (![d isKindOfClass:[NSDictionary class]]) return;
    if (d[@"goldOverrideOn"])  self.goldOverrideOn  = [d[@"goldOverrideOn"] boolValue];
    if (d[@"goldTarget"])      self.goldTarget      = [d[@"goldTarget"] longLongValue];
    if (d[@"playtimeBoostOn"]) self.playtimeBoostOn = [d[@"playtimeBoostOn"] boolValue];
    if (d[@"playtimeMult"])    self.playtimeMult    = [d[@"playtimeMult"] doubleValue];
    if (d[@"burstCount"])      self.burstCount      = [d[@"burstCount"] integerValue];
    if (d[@"burstIntervalMs"]) self.burstIntervalMs = [d[@"burstIntervalMs"] integerValue];
    if (d[@"dropOverrideOn"])  self.dropOverrideOn  = [d[@"dropOverrideOn"] boolValue];
    if (d[@"dropAmount"])      self.dropAmount      = [d[@"dropAmount"] integerValue];
    if (d[@"slotGoldBox"])     self.slotGoldBox     = [d[@"slotGoldBox"] boolValue];
    if (d[@"slotCrystal"])     self.slotCrystal     = [d[@"slotCrystal"] boolValue];
    if (d[@"slotDrop3"])       self.slotDrop3       = [d[@"slotDrop3"] boolValue];
    if (d[@"slotDrop4"])       self.slotDrop4       = [d[@"slotDrop4"] boolValue];
    if (d[@"slotGunnerPiece"]) self.slotGunnerPiece = [d[@"slotGunnerPiece"] boolValue];
    if (d[@"autoHealAllies"])  self.autoHealAllies  = [d[@"autoHealAllies"] boolValue];
    if (d[@"autoKillTower"])   self.autoKillTower   = [d[@"autoKillTower"] boolValue];
    if (d[@"autoKillDelayTicks"]) self.autoKillDelayTicks = [d[@"autoKillDelayTicks"] integerValue];
    if (d[@"netRingOn"])       self.netRingOn       = [d[@"netRingOn"] boolValue];
    if (d[@"logMoneyDelta"])   self.logMoneyDelta   = [d[@"logMoneyDelta"] boolValue];
    if (self.goldTarget < 0) self.goldTarget = 0;
    if (self.goldTarget > 2000000) self.goldTarget = 2000000;
    if (self.dropAmount < 0) self.dropAmount = 0;
    if (self.dropAmount > 500) self.dropAmount = 500;
}

- (void)save {
    NSDictionary *d = @{
        @"goldOverrideOn":  @(self.goldOverrideOn),
        @"goldTarget":      @(self.goldTarget),
        @"playtimeBoostOn": @(self.playtimeBoostOn),
        @"playtimeMult":    @(self.playtimeMult),
        @"burstCount":      @(self.burstCount),
        @"burstIntervalMs": @(self.burstIntervalMs),
        @"dropOverrideOn":  @(self.dropOverrideOn),
        @"dropAmount":      @(self.dropAmount),
        @"slotGoldBox":     @(self.slotGoldBox),
        @"slotCrystal":     @(self.slotCrystal),
        @"slotDrop3":       @(self.slotDrop3),
        @"slotDrop4":       @(self.slotDrop4),
        @"slotGunnerPiece": @(self.slotGunnerPiece),
        @"autoHealAllies":  @(self.autoHealAllies),
        @"autoKillTower":   @(self.autoKillTower),
        @"autoKillDelayTicks": @(self.autoKillDelayTicks),
        @"netRingOn":       @(self.netRingOn),
        @"logMoneyDelta":   @(self.logMoneyDelta),
    };
    NSData *data = [NSJSONSerialization dataWithJSONObject:d options:NSJSONWritingPrettyPrinted error:nil];
    if (data) [data writeToFile:[self path] atomically:YES];
    CW3LogInfo(@"DS3", @"config saved -> %@", [self path]);
}

@end
