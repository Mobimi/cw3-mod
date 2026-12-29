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
        [self applyDefaults];
    }
    return self;
}

- (void)applyDefaults {
    _damageMultiplier   = 1.0f;
    _hpMultiplier       = 1.0f;
    _attackSpeedMult    = 1.0f;
    _moveSpeedMult      = 1.0f;
    _killAura           = NO;
    _oneHitKill         = NO;
    _towerGodMode       = NO;
    _enemyZeroAtk       = NO;
    _enemyFreeze        = NO;
    _nativeTeamFreeze   = NO;
    _deleteEnemyProj    = NO;
    _antiFreeze         = NO;
    _alwaysElementAdvantage = NO;
    _stripEnemySpecSkills   = NO;
    _globalBattleAdvantage  = NO;
    _alwaysUnitUlt      = NO;
    _megaKnockback      = NO;
    _superArmor         = NO;
    _noCooldown         = NO;
    _autoCastSkills     = NO;

    _turretAutoAim      = NO;
    _turretAutoFire     = NO;
    _turretRapidFire    = NO;
    _turretMultiShot    = NO;
    _infiniteArrows     = NO;
    _turretDmgMult      = 1.0f;
    _disableEnemyTurret = NO;
    _permSpecStorm      = NO;

    _freeManaSpawn      = NO;
    _zeroManaCost       = NO;
    _lockEnemyMana      = NO;
    _noUnitCooldown     = NO;
    _doubleSpawn        = NO;
    _spawnShield        = NO;
    _noUnitLimit        = NO;
    _autoSpamUnits      = NO;
    _allCombatAuras     = NO;
    _enemyCurseAura     = NO;
    _sealEnemySpawn     = NO;
    _permSkillBuffs     = NO;
    _targetDeckSlot     = 0;
    _unitMaxLevel       = NO;
    _unitMaxEnchant     = NO;
    _unitMaxGiant       = NO;
    _unitMaxPet         = NO;
    _swap7StarUnit      = NO;
    _sevenStarIndex     = 0;

    _gameSpeed          = 1.0f;
    _cameraZoom         = 1.0f;
    _allyVisualScale    = 1.0f;
    _targetFps          = 0;
    _skipAnimation      = NO;
    _miniEnemies        = NO;
    _autoWinFarm        = NO;
    _verboseNetLog      = NO;

    _battleGoldMode     = 0;
    _scoreBoostMode     = 0;
    _dropAmountIdx      = 0;
    _dropSlot0Gold      = NO;
    _dropSlot1Crystal   = NO;
    _dropSlot2Item3     = NO;
    _dropSlot3Item4     = NO;
    _dropSlot4Piece     = NO;

    _fluentThemeIndex   = 0;
    _acrylicEnabled     = YES;
}

- (void)resetAll {
    [self applyDefaults];
    [self save];
    CW3LogInfo(@"CFG", @"Reset all settings to defaults");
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

    if (d[@"damageMultiplier"])   self.damageMultiplier   = [d[@"damageMultiplier"] floatValue];
    if (d[@"hpMultiplier"])       self.hpMultiplier       = [d[@"hpMultiplier"] floatValue];
    if (d[@"attackSpeedMult"])    self.attackSpeedMult    = [d[@"attackSpeedMult"] floatValue];
    if (d[@"moveSpeedMult"])      self.moveSpeedMult      = [d[@"moveSpeedMult"] floatValue];
    if (d[@"killAura"])           self.killAura           = [d[@"killAura"] boolValue];
    if (d[@"oneHitKill"])         self.oneHitKill         = [d[@"oneHitKill"] boolValue];
    if (d[@"towerGodMode"])       self.towerGodMode       = [d[@"towerGodMode"] boolValue];
    if (d[@"enemyZeroAtk"])       self.enemyZeroAtk       = [d[@"enemyZeroAtk"] boolValue];
    if (d[@"enemyFreeze"])        self.enemyFreeze        = [d[@"enemyFreeze"] boolValue];
    if (d[@"nativeTeamFreeze"])   self.nativeTeamFreeze   = [d[@"nativeTeamFreeze"] boolValue];
    if (d[@"deleteEnemyProj"])    self.deleteEnemyProj    = [d[@"deleteEnemyProj"] boolValue];
    if (d[@"antiFreeze"])         self.antiFreeze         = [d[@"antiFreeze"] boolValue];
    if (d[@"alwaysElementAdvantage"]) self.alwaysElementAdvantage = [d[@"alwaysElementAdvantage"] boolValue];
    if (d[@"stripEnemySpecSkills"])   self.stripEnemySpecSkills   = [d[@"stripEnemySpecSkills"] boolValue];
    if (d[@"globalBattleAdvantage"])  self.globalBattleAdvantage  = [d[@"globalBattleAdvantage"] boolValue];
    if (d[@"alwaysUnitUlt"])      self.alwaysUnitUlt      = [d[@"alwaysUnitUlt"] boolValue];
    if (d[@"megaKnockback"])      self.megaKnockback      = [d[@"megaKnockback"] boolValue];
    if (d[@"superArmor"])         self.superArmor         = [d[@"superArmor"] boolValue];
    if (d[@"noCooldown"])         self.noCooldown         = [d[@"noCooldown"] boolValue];
    if (d[@"autoCastSkills"])     self.autoCastSkills     = [d[@"autoCastSkills"] boolValue];

    if (d[@"turretAutoAim"])      self.turretAutoAim      = [d[@"turretAutoAim"] boolValue];
    if (d[@"turretAutoFire"])     self.turretAutoFire     = [d[@"turretAutoFire"] boolValue];
    if (d[@"turretRapidFire"])    self.turretRapidFire    = [d[@"turretRapidFire"] boolValue];
    if (d[@"turretMultiShot"])    self.turretMultiShot    = [d[@"turretMultiShot"] boolValue];
    if (d[@"infiniteArrows"])     self.infiniteArrows     = [d[@"infiniteArrows"] boolValue];
    if (d[@"turretDmgMult"])      self.turretDmgMult      = [d[@"turretDmgMult"] floatValue];
    if (d[@"disableEnemyTurret"]) self.disableEnemyTurret = [d[@"disableEnemyTurret"] boolValue];
    if (d[@"permSpecStorm"])      self.permSpecStorm      = [d[@"permSpecStorm"] boolValue];

    if (d[@"freeManaSpawn"])      self.freeManaSpawn      = [d[@"freeManaSpawn"] boolValue];
    if (d[@"zeroManaCost"])       self.zeroManaCost       = [d[@"zeroManaCost"] boolValue];
    if (d[@"lockEnemyMana"])      self.lockEnemyMana      = [d[@"lockEnemyMana"] boolValue];
    if (d[@"noUnitCooldown"])     self.noUnitCooldown     = [d[@"noUnitCooldown"] boolValue];
    if (d[@"doubleSpawn"])        self.doubleSpawn        = [d[@"doubleSpawn"] boolValue];
    if (d[@"spawnShield"])        self.spawnShield        = [d[@"spawnShield"] boolValue];
    if (d[@"noUnitLimit"])        self.noUnitLimit        = [d[@"noUnitLimit"] boolValue];
    if (d[@"autoSpamUnits"])      self.autoSpamUnits      = [d[@"autoSpamUnits"] boolValue];
    if (d[@"allCombatAuras"])     self.allCombatAuras     = [d[@"allCombatAuras"] boolValue];
    if (d[@"enemyCurseAura"])     self.enemyCurseAura     = [d[@"enemyCurseAura"] boolValue];
    if (d[@"sealEnemySpawn"])     self.sealEnemySpawn     = [d[@"sealEnemySpawn"] boolValue];
    if (d[@"permSkillBuffs"])     self.permSkillBuffs     = [d[@"permSkillBuffs"] boolValue];
    if (d[@"targetDeckSlot"])     self.targetDeckSlot     = [d[@"targetDeckSlot"] integerValue];
    if (d[@"unitMaxLevel"])       self.unitMaxLevel       = [d[@"unitMaxLevel"] boolValue];
    if (d[@"unitMaxEnchant"])     self.unitMaxEnchant     = [d[@"unitMaxEnchant"] boolValue];
    if (d[@"unitMaxGiant"])       self.unitMaxGiant       = [d[@"unitMaxGiant"] boolValue];
    if (d[@"unitMaxPet"])         self.unitMaxPet         = [d[@"unitMaxPet"] boolValue];
    if (d[@"swap7StarUnit"])      self.swap7StarUnit      = [d[@"swap7StarUnit"] boolValue];
    if (d[@"sevenStarIndex"])     self.sevenStarIndex     = [d[@"sevenStarIndex"] integerValue];

    if (d[@"gameSpeed"])          self.gameSpeed          = fmaxf(1.0f, fminf([d[@"gameSpeed"] floatValue], 20.0f));
    if (d[@"cameraZoom"])         self.cameraZoom         = [d[@"cameraZoom"] floatValue];
    if (d[@"allyVisualScale"])    self.allyVisualScale    = [d[@"allyVisualScale"] floatValue];
    if (d[@"targetFps"]) {
        NSInteger fps = [d[@"targetFps"] integerValue];
        self.targetFps = (fps == 60 || fps == 120) ? fps : 0;
    } else if (d[@"unlock60Fps"] && [d[@"unlock60Fps"] boolValue]) {
        self.targetFps = 60;
    }
    if (d[@"skipAnimation"])      self.skipAnimation      = [d[@"skipAnimation"] boolValue];
    if (d[@"miniEnemies"])        self.miniEnemies        = [d[@"miniEnemies"] boolValue];
    if (d[@"autoWinFarm"])        self.autoWinFarm        = [d[@"autoWinFarm"] boolValue];
    if (d[@"verboseNetLog"])      self.verboseNetLog      = [d[@"verboseNetLog"] boolValue];

    if (d[@"battleGoldMode"]) {
        NSInteger gm = [d[@"battleGoldMode"] integerValue];
        self.battleGoldMode = (gm >= 0 && gm <= 4) ? gm : 0;
    }
    if (d[@"scoreBoostMode"]) {
        NSInteger sm = [d[@"scoreBoostMode"] integerValue];
        self.scoreBoostMode = (sm >= 0 && sm <= 4) ? sm : 0;
    }
    if (d[@"dropAmountIdx"]) {
        NSInteger di = [d[@"dropAmountIdx"] integerValue];
        self.dropAmountIdx = (di >= 0 && di <= 4) ? di : 0;
    }
    if (d[@"dropSlot0Gold"])      self.dropSlot0Gold      = [d[@"dropSlot0Gold"] boolValue];
    if (d[@"dropSlot1Crystal"])   self.dropSlot1Crystal   = [d[@"dropSlot1Crystal"] boolValue];
    if (d[@"dropSlot2Item3"])     self.dropSlot2Item3     = [d[@"dropSlot2Item3"] boolValue];
    if (d[@"dropSlot3Item4"])     self.dropSlot3Item4     = [d[@"dropSlot3Item4"] boolValue];
    if (d[@"dropSlot4Piece"])     self.dropSlot4Piece     = [d[@"dropSlot4Piece"] boolValue];

    if (d[@"fluentThemeIndex"]) {
        NSInteger ti = [d[@"fluentThemeIndex"] integerValue];
        self.fluentThemeIndex = (ti >= 0 && ti <= 5) ? ti : 0;
    }
    if (d[@"acrylicEnabled"])     self.acrylicEnabled     = [d[@"acrylicEnabled"] boolValue];

    CW3LogInfo(@"CFG", @"Loaded CW3Client v3.0 config");
}

- (void)save {
    NSDictionary *d = @{
        @"damageMultiplier":   @(self.damageMultiplier),
        @"hpMultiplier":       @(self.hpMultiplier),
        @"attackSpeedMult":    @(self.attackSpeedMult),
        @"moveSpeedMult":      @(self.moveSpeedMult),
        @"killAura":           @(self.killAura),
        @"oneHitKill":         @(self.oneHitKill),
        @"towerGodMode":       @(self.towerGodMode),
        @"enemyZeroAtk":       @(self.enemyZeroAtk),
        @"enemyFreeze":        @(self.enemyFreeze),
        @"nativeTeamFreeze":   @(self.nativeTeamFreeze),
        @"deleteEnemyProj":    @(self.deleteEnemyProj),
        @"antiFreeze":         @(self.antiFreeze),
        @"alwaysElementAdvantage": @(self.alwaysElementAdvantage),
        @"stripEnemySpecSkills":   @(self.stripEnemySpecSkills),
        @"globalBattleAdvantage":  @(self.globalBattleAdvantage),
        @"alwaysUnitUlt":      @(self.alwaysUnitUlt),
        @"megaKnockback":      @(self.megaKnockback),
        @"superArmor":         @(self.superArmor),
        @"noCooldown":         @(self.noCooldown),
        @"autoCastSkills":     @(self.autoCastSkills),

        @"turretAutoAim":      @(self.turretAutoAim),
        @"turretAutoFire":     @(self.turretAutoFire),
        @"turretRapidFire":    @(self.turretRapidFire),
        @"turretMultiShot":    @(self.turretMultiShot),
        @"infiniteArrows":     @(self.infiniteArrows),
        @"turretDmgMult":      @(self.turretDmgMult),
        @"disableEnemyTurret": @(self.disableEnemyTurret),
        @"permSpecStorm":      @(self.permSpecStorm),

        @"freeManaSpawn":      @(self.freeManaSpawn),
        @"zeroManaCost":       @(self.zeroManaCost),
        @"lockEnemyMana":      @(self.lockEnemyMana),
        @"noUnitCooldown":     @(self.noUnitCooldown),
        @"doubleSpawn":        @(self.doubleSpawn),
        @"spawnShield":        @(self.spawnShield),
        @"noUnitLimit":        @(self.noUnitLimit),
        @"autoSpamUnits":      @(self.autoSpamUnits),
        @"allCombatAuras":     @(self.allCombatAuras),
        @"enemyCurseAura":     @(self.enemyCurseAura),
        @"sealEnemySpawn":     @(self.sealEnemySpawn),
        @"permSkillBuffs":     @(self.permSkillBuffs),
        @"targetDeckSlot":     @(self.targetDeckSlot),
        @"unitMaxLevel":       @(self.unitMaxLevel),
        @"unitMaxEnchant":     @(self.unitMaxEnchant),
        @"unitMaxGiant":       @(self.unitMaxGiant),
        @"unitMaxPet":         @(self.unitMaxPet),
        @"swap7StarUnit":      @(self.swap7StarUnit),
        @"sevenStarIndex":     @(self.sevenStarIndex),

        @"gameSpeed":          @(self.gameSpeed),
        @"cameraZoom":         @(self.cameraZoom),
        @"allyVisualScale":    @(self.allyVisualScale),
        @"targetFps":          @(self.targetFps),
        @"skipAnimation":      @(self.skipAnimation),
        @"miniEnemies":        @(self.miniEnemies),
        @"autoWinFarm":        @(self.autoWinFarm),
        @"verboseNetLog":      @(self.verboseNetLog),

        @"battleGoldMode":     @(self.battleGoldMode),
        @"scoreBoostMode":     @(self.scoreBoostMode),
        @"dropAmountIdx":      @(self.dropAmountIdx),
        @"dropSlot0Gold":      @(self.dropSlot0Gold),
        @"dropSlot1Crystal":   @(self.dropSlot1Crystal),
        @"dropSlot2Item3":     @(self.dropSlot2Item3),
        @"dropSlot3Item4":     @(self.dropSlot3Item4),
        @"dropSlot4Piece":     @(self.dropSlot4Piece),

        @"fluentThemeIndex":   @(self.fluentThemeIndex),
        @"acrylicEnabled":     @(self.acrylicEnabled)
    };
    NSError *err = nil;
    NSData *data = [NSJSONSerialization dataWithJSONObject:d options:NSJSONWritingPrettyPrinted error:&err];
    if (err || !data) {
        CW3LogErr(@"CFG", @"Failed serializing config: %@", err.localizedDescription);
        return;
    }
    [data writeToFile:[self configPath] atomically:YES];
}

@end
