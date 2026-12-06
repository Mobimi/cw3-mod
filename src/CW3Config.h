#pragma once
#import <Foundation/Foundation.h>

@interface CW3Config : NSObject

+ (instancetype)shared;
- (void)load;
- (void)save;

// Engine
@property (nonatomic, assign) float gameSpeed;        // 1.0 .. 5.0
@property (nonatomic, assign) BOOL skipAnimation;

// Combat
@property (nonatomic, assign) float damageMultiplier; // 1.0 .. 100.0
@property (nonatomic, assign) float hpMultiplier;     // 1.0 .. 50.0
@property (nonatomic, assign) BOOL towerGodMode;
@property (nonatomic, assign) BOOL noCooldown;
@property (nonatomic, assign) float moveSpeedMult;    // 1.0 .. 5.0
@property (nonatomic, assign) float attackSpeedMult;  // 1.0 .. 5.0
@property (nonatomic, assign) BOOL freeManaSpawn;
@property (nonatomic, assign) BOOL gunnerOverdrive;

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
