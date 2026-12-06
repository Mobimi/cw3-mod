#import "CW3Config.h"
#import "CW3Logger.h"

@implementation CW3Config

+ (instancetype)shared {
    static CW3Config *inst = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        inst = [[CW3Config alloc] init];
    });
    return inst;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _gameSpeed = 1.0f;
        _skipAnimation = NO;
        _damageMultiplier = 1.0f;
        _hpMultiplier = 1.0f;
        _towerGodMode = NO;
        _noCooldown = NO;
        _noUnitCooldown = NO;
        _moveSpeedMult = 1.0f;
        _attackSpeedMult = 1.0f;
        _freeManaSpawn = NO;
        _gunnerOverdrive = NO;
        _targetDeckSlot = 0;
        _unitMaxLevel = NO;
        _unitMaxEnchant = NO;
        _unitMaxPet = NO;
        _unitMaxGiant = NO;
        _queueDelayMs = 350;
        _verboseNetLog = YES;
        _lockedUnitIds = [NSMutableSet set];
        _lockedSkillIds = [NSMutableSet set];
        _teamPresets = [NSMutableDictionary dictionary];
    }
    return self;
}

- (NSString *)configPath {
    return [[[CW3Logger shared] logsDirectoryPath] stringByAppendingPathComponent:@"cw3client_config.json"];
}

- (void)load {
    NSString *path = [self configPath];
    NSData *data = [NSData dataWithContentsOfFile:path];
    if (!data) return;

    NSError *err = nil;
    NSDictionary *d = [NSJSONSerialization JSONObjectWithData:data options:0 error:&err];
    if (err || ![d isKindOfClass:[NSDictionary class]]) {
        CW3LogWarn(@"CFG", @"Failed parsing config JSON: %@", err.localizedDescription);
        return;
    }

    if (d[@"gameSpeed"])        self.gameSpeed        = [d[@"gameSpeed"] floatValue];
    if (d[@"skipAnimation"])    self.skipAnimation    = [d[@"skipAnimation"] boolValue];
    if (d[@"damageMultiplier"]) self.damageMultiplier = [d[@"damageMultiplier"] floatValue];
    if (d[@"hpMultiplier"])     self.hpMultiplier     = [d[@"hpMultiplier"] floatValue];
    if (d[@"towerGodMode"])     self.towerGodMode     = [d[@"towerGodMode"] boolValue];
    if (d[@"noCooldown"])       self.noCooldown       = [d[@"noCooldown"] boolValue];
    if (d[@"noUnitCooldown"])   self.noUnitCooldown   = [d[@"noUnitCooldown"] boolValue];
    if (d[@"moveSpeedMult"])    self.moveSpeedMult    = [d[@"moveSpeedMult"] floatValue];
    if (d[@"attackSpeedMult"])  self.attackSpeedMult  = [d[@"attackSpeedMult"] floatValue];
    if (d[@"freeManaSpawn"])    self.freeManaSpawn    = [d[@"freeManaSpawn"] boolValue];
    if (d[@"gunnerOverdrive"])  self.gunnerOverdrive  = [d[@"gunnerOverdrive"] boolValue];
    if (d[@"targetDeckSlot"])   self.targetDeckSlot   = [d[@"targetDeckSlot"] integerValue];
    if (d[@"unitMaxLevel"])     self.unitMaxLevel     = [d[@"unitMaxLevel"] boolValue];
    if (d[@"unitMaxEnchant"])   self.unitMaxEnchant   = [d[@"unitMaxEnchant"] boolValue];
    if (d[@"unitMaxGiant"])     self.unitMaxGiant     = [d[@"unitMaxGiant"] boolValue];
    if (d[@"unitMaxPet"])       self.unitMaxPet       = [d[@"unitMaxPet"] boolValue];
    if (d[@"queueDelayMs"])     self.queueDelayMs     = [d[@"queueDelayMs"] integerValue];
    if (d[@"verboseNetLog"])    self.verboseNetLog    = [d[@"verboseNetLog"] boolValue];

    if ([d[@"lockedUnitIds"] isKindOfClass:[NSArray class]]) {
        self.lockedUnitIds = [NSMutableSet setWithArray:d[@"lockedUnitIds"]];
    }
    if ([d[@"lockedSkillIds"] isKindOfClass:[NSArray class]]) {
        self.lockedSkillIds = [NSMutableSet setWithArray:d[@"lockedSkillIds"]];
    }
    if ([d[@"teamPresets"] isKindOfClass:[NSDictionary class]]) {
        self.teamPresets = [d[@"teamPresets"] mutableCopy];
    }
    CW3LogInfo(@"CFG", @"Loaded config (%lu locked units, %lu presets)",
               (unsigned long)self.lockedUnitIds.count, (unsigned long)self.teamPresets.count);
}

- (void)save {
    NSDictionary *d = @{
        @"gameSpeed": @(self.gameSpeed),
        @"skipAnimation": @(self.skipAnimation),
        @"damageMultiplier": @(self.damageMultiplier),
        @"hpMultiplier": @(self.hpMultiplier),
        @"towerGodMode": @(self.towerGodMode),
        @"noCooldown": @(self.noCooldown),
        @"noUnitCooldown": @(self.noUnitCooldown),
        @"moveSpeedMult": @(self.moveSpeedMult),
        @"attackSpeedMult": @(self.attackSpeedMult),
        @"freeManaSpawn": @(self.freeManaSpawn),
        @"gunnerOverdrive": @(self.gunnerOverdrive),
        @"targetDeckSlot": @(self.targetDeckSlot),
        @"unitMaxLevel": @(self.unitMaxLevel),
        @"unitMaxEnchant": @(self.unitMaxEnchant),
        @"unitMaxGiant": @(self.unitMaxGiant),
        @"unitMaxPet": @(self.unitMaxPet),
        @"queueDelayMs": @(self.queueDelayMs),
        @"verboseNetLog": @(self.verboseNetLog),
        @"lockedUnitIds": [self.lockedUnitIds allObjects],
        @"lockedSkillIds": [self.lockedSkillIds allObjects],
        @"teamPresets": self.teamPresets ?: @{}
    };
    NSError *err = nil;
    NSData *data = [NSJSONSerialization dataWithJSONObject:d options:NSJSONWritingPrettyPrinted error:&err];
    if (err || !data) {
        CW3LogErr(@"CFG", @"Failed serializing config: %@", err.localizedDescription);
        return;
    }
    [data writeToFile:[self configPath] atomically:YES];
}

- (BOOL)isUnitLocked:(NSInteger)unitId {
    return [self.lockedUnitIds containsObject:@(unitId)];
}

- (void)toggleUnitLock:(NSInteger)unitId {
    NSNumber *key = @(unitId);
    if ([self.lockedUnitIds containsObject:key]) {
        [self.lockedUnitIds removeObject:key];
        CW3LogInfo(@"LOCK", @"Unlocked unit ID=%ld", (long)unitId);
    } else {
        [self.lockedUnitIds addObject:key];
        CW3LogInfo(@"LOCK", @"Locked unit ID=%ld", (long)unitId);
    }
    [self save];
}

- (BOOL)isSkillLocked:(NSInteger)skillId {
    return [self.lockedSkillIds containsObject:@(skillId)];
}

- (void)toggleSkillLock:(NSInteger)skillId {
    NSNumber *key = @(skillId);
    if ([self.lockedSkillIds containsObject:key]) {
        [self.lockedSkillIds removeObject:key];
        CW3LogInfo(@"LOCK", @"Unlocked skill ID=%ld", (long)skillId);
    } else {
        [self.lockedSkillIds addObject:key];
        CW3LogInfo(@"LOCK", @"Locked skill ID=%ld", (long)skillId);
    }
    [self save];
}

@end
