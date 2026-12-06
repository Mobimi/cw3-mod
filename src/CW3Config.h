#pragma once
#import <Foundation/Foundation.h>

@interface CW3Config : NSObject

+ (instancetype)shared;
- (void)load;
- (void)save;

// Engine & World
@property (nonatomic, assign) float gameSpeed;        // 1.0 .. 5.0
@property (nonatomic, assign) BOOL skipAnimation;
@property (nonatomic, assign) float cameraZoom;       // 0.6 .. 1.6 (1.0 = default untouched)

// Combat
@property (nonatomic, assign) float damageMultiplier; // 1.0 .. 100.0
@property (nonatomic, assign) float hpMultiplier;     // 1.0 .. 50.0
@property (nonatomic, assign) BOOL oneHitKill;
@property (nonatomic, assign) BOOL killAura;
@property (nonatomic, assign) BOOL enemyZeroAtk;
@property (nonatomic, assign) BOOL enemyFreeze;
@property (nonatomic, assign) BOOL deleteEnemyProj;
@property (nonatomic, assign) BOOL antiFreeze;
@property (nonatomic, assign) BOOL towerGodMode;
@property (nonatomic, assign) BOOL noCooldown;
@property (nonatomic, assign) BOOL noUnitCooldown;
@property (nonatomic, assign) BOOL noUnitLimit;
@property (nonatomic, assign) float moveSpeedMult;    // 1.0 .. 5.0
@property (nonatomic, assign) float attackSpeedMult;  // 1.0 .. 5.0
@property (nonatomic, assign) BOOL freeManaSpawn;
@property (nonatomic, assign) BOOL lockEnemyMana;
@property (nonatomic, assign) BOOL infiniteArrows;
@property (nonatomic, assign) BOOL gunnerOverdrive;

// Auto & Buffs
@property (nonatomic, assign) BOOL autoSpamUnits;
@property (nonatomic, assign) BOOL autoCastSkills;
@property (nonatomic, assign) BOOL permSkillBuffs;
@property (nonatomic, assign) BOOL permSpecStorm;

// Visual Scale
@property (nonatomic, assign) float allyVisualScale;  // 1.0 .. 3.0 (1.0 = default)
@property (nonatomic, assign) BOOL miniEnemies;

// Battle Deck Unit Buff (client-side in-battle override)
@property (nonatomic, assign) NSInteger targetDeckSlot; // 0 = All 7 slots, 1..7 = specific slot
@property (nonatomic, assign) BOOL unitMaxLevel;
@property (nonatomic, assign) BOOL unitMaxEnchant;
@property (nonatomic, assign) BOOL unitMaxGiant;
@property (nonatomic, assign) BOOL unitMaxPet;

// QoL & Protection
@property (nonatomic, assign) NSInteger queueDelayMs; // default 350ms
@property (nonatomic, assign) BOOL verboseNetLog;
@property (nonatomic, strong) NSMutableSet<NSNumber *> *lockedUnitIds;
@property (nonatomic, strong) NSMutableSet<NSNumber *> *lockedSkillIds;
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSArray<NSNumber *> *> *teamPresets;

- (BOOL)isUnitLocked:(NSInteger)unitId;
- (void)toggleUnitLock:(NSInteger)unitId;
- (BOOL)isSkillLocked:(NSInteger)skillId;
- (void)toggleSkillLock:(NSInteger)skillId;

@end
