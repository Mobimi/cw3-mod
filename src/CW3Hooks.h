#pragma once
#import <Foundation/Foundation.h>
#include <stdint.h>

typedef struct {
    uintptr_t gameStatePtr;
    int32_t sceneId;
    int32_t battleMode;
    BOOL inBattle;
    int32_t activeAllies;
    int32_t activeEnemies;
    int32_t sevenStarCount;
    int32_t current7StarDefId;
    int64_t battleGold;
    int64_t battleScore;
    int32_t towerFloor;
    int32_t battleDrops[5];
    uint64_t tickCount;
} CW3RuntimeSnapshot;

@interface CW3Hooks : NSObject

+ (instancetype)shared;

/// Called right before original -[bzGameMainView mainLoop].
- (void)onMainLoopBeforeTick:(id)gameMainView;

/// Called right after original -[bzGameMainView mainLoop] (pure ObjC, no Substrate).
- (void)onMainLoopAfterTick:(id)gameMainView;

/// Step all client-side combat, turret, army, and world modifiers on live GameState*.
- (void)onBattleTick:(uintptr_t)gameState;

/// One-tap battle actions (all verified against CW3.i64).
- (void)instantWinBattle;
/// Adventure 3/24: drop every enemy castle to 1 HP instead of 0, so the game's own
/// damage path runs the victory sequence (hard zeroing can skip the result screen).
- (int)softenEnemyCastle;
- (void)healAllAllies;
- (void)pushbackEnemies;
- (void)pullEnemiesFront;
- (void)triggerStormPreset:(NSInteger)preset; // 0=Meteor, 1=Lightning+Ice, 2=Apocalypse (All 12)
- (void)resetCameraZoom;
- (void)restoreOriginalDeckIfNeeded;
- (void)step7StarUnit:(NSInteger)delta;
- (NSString *)injectBattleGold:(int64_t)amount;
- (NSString *)injectBattleDropsNow;

/// Current live telemetry for Debug & Army UI.
- (CW3RuntimeSnapshot)snapshot;

#pragma mark - DeepSeek Mod (DS3) bridge

/// Adventure Mode 3/24: pin total battle gold (earned+bonus) to an arbitrary value.
- (BOOL)ds3SetAdventureGoldTotal:(int64_t)total;
/// Adventure Mode 3/24: grow the playtime frame counter up to `frames` (never shrinks).
- (BOOL)ds3PinPlaytimeFrames:(int32_t)frames;
/// Write one battle drop slot (0=GoldBox x100, 1..4 counters). Mode filtering is the caller's job.
- (BOOL)ds3SetDropSlot:(NSInteger)slot amount:(NSInteger)amt;
/// Current stage clear bonus (GS+0x1DF348), -1 when unavailable.
- (int64_t)ds3ReadAdventureBonus;
/// Current in-battle earned gold (GS+0x1DF358), -1 when unavailable.
- (int64_t)ds3ReadAdventureEarned;
/// Mode 23/39/41 score target (salted int64 + EncInt64 + HUD), returns NO when mode unsupported.
- (BOOL)ds3SetScoreTarget:(int64_t)value;
/// Gunner Mode 33 kill counter sent in cmd 278 param[3] (GS+0x24E3CC).
- (BOOL)ds3SetGunnerKills:(int32_t)kills;
/// Infinite Tower Mode 132 floor sent in cmd 304 (GS+0x24F01C).
- (BOOL)ds3SetTowerFloor:(int32_t)floor;
/// Plain int32 params of cmd 108 window: idx 6 -> GS+0x233154, idx 9 -> GS+0x24479C (experimental).
- (BOOL)ds3SetPlainWindowSlot:(NSInteger)idx value:(int32_t)value;
/// Raid record (GS+0x2454B8 + idx*0xF0, idx = *(int32*)(GS+0x245E18)): write stg_seq at +0x00 (experimental).
- (BOOL)ds3SetRaidStgSeq:(int64_t)seq;
/// Read current raid record values for diagnostics; returns NO when no record/index.
- (BOOL)ds3ReadRaidRecord:(int64_t *)seq idx:(int32_t *)idx;

@end
