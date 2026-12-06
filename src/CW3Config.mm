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
        _cameraZoom = 1.0f;
        _damageMultiplier = 1.0f;
        _hpMultiplier = 1.0f;
        _oneHitKill = NO;
        _killAura = NO;
        _enemyZeroAtk = NO;
        _enemyFreeze = NO;
        _deleteEnemyProj = NO;
        _antiFreeze = NO;
        _towerGodMode = NO;
        _noCooldown = NO;
        _noUnitCooldown = NO;
        _noUnitLimit = NO;
        _moveSpeedMult = 1.0f;
        _attackSpeedMult = 1.0f;
        _freeManaSpawn = NO;
        _lockEnemyMana = NO;
        _infiniteArrows = NO;
        _gunnerOverdrive = NO;
        _autoSpamUnits = NO;
        _autoCastSkills = NO;
        _permSkillBuffs = NO;
        _permSpecStorm = NO;
        _allyVisualScale = 1.0f;
        _miniEnemies = NO;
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
    if (d[@"cameraZoom"])       self.cameraZoom       = [d[@"cameraZoom"] floatValue];
    if (d[@"damageMultiplier"]) self.damageMultiplier = [d[@"damageMultiplier"] floatValue];
    if (d[@"hpMultiplier"])     self.hpMultiplier     = [d[@"hpMultiplier"] floatValue];
    if (d[@"oneHitKill"])       self.oneHitKill       = [d[@"oneHitKill"] boolValue];
    if (d[@"killAura"])         self.killAura         = [d[@"killAura"] boolValue];
    if (d[@"enemyZeroAtk"])     self.enemyZeroAtk     = [d[@"enemyZeroAtk"] boolValue];
    if (d[@"enemyFreeze"])      self.enemyFreeze      = [d[@"enemyFreeze"] boolValue];
    if (d[@"deleteEnemyProj"])  self.deleteEnemyProj  = [d[@"deleteEnemyProj"] boolValue];
    if (d[@"antiFreeze"])       self.antiFreeze       = [d[@"antiFreeze"] boolValue];
    if (d[@"towerGodMode"])     self.towerGodMode     = [d[@"towerGodMode"] boolValue];
    if (d[@"noCooldown"])       self.noCooldown       = [d[@"noCooldown"] boolValue];
    if (d[@"noUnitCooldown"])   self.noUnitCooldown   = [d[@"noUnitCooldown"] boolValue];
    if (d[@"noUnitLimit"])      self.noUnitLimit      = [d[@"noUnitLimit"] boolValue];
    if (d[@"moveSpeedMult"])    self.moveSpeedMult    = [d[@"moveSpeedMult"] floatValue];
    if (d[@"attackSpeedMult"])  self.attackSpeedMult  = [d[@"attackSpeedMult"] floatValue];
    if (d[@"freeManaSpawn"])    self.freeManaSpawn    = [d[@"freeManaSpawn"] boolValue];
    if (d[@"lockEnemyMana"])    self.lockEnemyMana    = [d[@"lockEnemyMana"] boolValue];
    if (d[@"infiniteArrows"])   self.infiniteArrows   = [d[@"infiniteArrows"] boolValue];
    if (d[@"gunnerOverdrive"])  self.gunnerOverdrive  = [d[@"gunnerOverdrive"] boolValue];
    if (d[@"autoSpamUnits"])    self.autoSpamUnits    = [d[@"autoSpamUnits"] boolValue];
    if (d[@"autoCastSkills"])   self.autoCastSkills   = [d[@"autoCastSkills"] boolValue];
    if (d[@"permSkillBuffs"])   self.permSkillBuffs   = [d[@"permSkillBuffs"] boolValue];
    if (d[@"permSpecStorm"])    self.permSpecStorm    = [d[@"permSpecStorm"] boolValue];
    if (d[@"allyVisualScale"])  self.allyVisualScale  = [d[@"allyVisualScale"] floatValue];
    if (d[@"miniEnemies"])      self.miniEnemies      = [d[@"miniEnemies"] boolValue];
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
        @"cameraZoom": @(self.cameraZoom),
        @"damageMultiplier": @(self.damageMultiplier),
        @"hpMultiplier": @(self.hpMultiplier),
        @"oneHitKill": @(self.oneHitKill),
        @"killAura": @(self.killAura),
        @"enemyZeroAtk": @(self.enemyZeroAtk),
        @"enemyFreeze": @(self.enemyFreeze),
        @"deleteEnemyProj": @(self.deleteEnemyProj),
        @"antiFreeze": @(self.antiFreeze),
        @"towerGodMode": @(self.towerGodMode),
        @"noCooldown": @(self.noCooldown),
        @"noUnitCooldown": @(self.noUnitCooldown),
        @"noUnitLimit": @(self.noUnitLimit),
        @"moveSpeedMult": @(self.moveSpeedMult),
        @"attackSpeedMult": @(self.attackSpeedMult),
        @"freeManaSpawn": @(self.freeManaSpawn),
        @"lockEnemyMana": @(self.lockEnemyMana),
        @"infiniteArrows": @(self.infiniteArrows),
        @"gunnerOverdrive": @(self.gunnerOverdrive),
        @"autoSpamUnits": @(self.autoSpamUnits),
        @"autoCastSkills": @(self.autoCastSkills),
        @"permSkillBuffs": @(self.permSkillBuffs),
        @"permSpecStorm": @(self.permSpecStorm),
        @"allyVisualScale": @(self.allyVisualScale),
        @"miniEnemies": @(self.miniEnemies),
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
