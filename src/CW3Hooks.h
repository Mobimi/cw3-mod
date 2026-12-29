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
/// Mode 22 (Raid) 3-field score buff: existing/acquired/current (works in lobby, battle & result).
- (BOOL)ds3SetRaidScoreExisting:(int32_t)existing acquired:(int32_t)acquired current:(int32_t)current;
/// Mode 24 (Team Battle) 3-field score buff: existing/acquired/current (works in lobby, battle & result).
- (BOOL)ds3SetTeamBattleScoreExisting:(int32_t)existing acquired:(int32_t)acquired current:(int32_t)current;
/// Gunner Mode score buff (39/41 cmd 274 salted+HUD, 33 cmd 278 p3 GS+0x24E3CC).
- (BOOL)ds3SetGunnerScore:(int64_t)value;
/// Gunner Mode 33 kill counter sent in cmd 278 param[3] (GS+0x24E3CC).
- (BOOL)ds3SetGunnerKills:(int32_t)kills;
/// Mode 33 cmd 278 raw p0 / p2 (outside checksum): GS+0x1519DC / GS+0x24AE5C. Experimental.
- (BOOL)ds3SetGunnerResultP0:(int32_t)value;
- (BOOL)ds3SetGunnerResultP2:(int32_t)value;
/// Infinite Tower Mode 132 floor sent in cmd 304 (GS+0x24F01C).
- (BOOL)ds3SetTowerFloor:(int32_t)floor;
/// Plain int32 params of cmd 108 window: idx 6 -> GS+0x233154, idx 9 -> GS+0x24479C (experimental).
- (BOOL)ds3SetPlainWindowSlot:(NSInteger)idx value:(int32_t)value;
/// Raid record (GS+0x2454B8 + idx*0xF0, idx = *(int32*)(GS+0x245E18)): write stg_seq at +0x00 (experimental).
- (BOOL)ds3SetRaidStgSeq:(int64_t)seq;
/// Read current raid record values for diagnostics; returns NO when no record/index.
- (BOOL)ds3ReadRaidRecord:(int64_t *)seq idx:(int32_t *)idx;

#pragma mark - Deep exploit wave (2026-12-17)

/// Adventure cmd 108 p3: stage = 10*chap + num (two EncryptedInts).
- (BOOL)ds3SetAdventureStage:(int32_t)stage;
/// Adventure cmd 108 RX109 p6 branch: write expected = inputStage-1 to all three expected-stage EncryptedInts.
- (BOOL)ds3SetAdventureExpectedStage:(int32_t)inputStage;
/// Adventure cmd 108 extra window slot: 4=p4, 5=p5, 7=p7, 8=p8.
- (BOOL)ds3SetAdventureWindowSlot:(NSInteger)slot value:(int32_t)value;
/// Mode 104 (Raid): write record stage/level/limit and refresh rec+0xE4 chksum.
- (BOOL)ds3TamperRaidRecordStage:(int32_t)stage level:(int32_t)level limit:(int32_t)limit;
/// Mode 106 (Team Battle): write cmd 236 p1/p2 fields (0x246024 / 0x2460DC).
- (BOOL)ds3SetTeamFields:(int32_t)a b:(int32_t)b;
/// Local star grid: set every stage star to 3 (client-side unlock). Returns count changed.
- (int)ds3UnlockAllStars;

#pragma mark - Server-bypass pins (client-visible / request-side)

/// Write wallet EncryptedInts (GS+0x150DA8/DB8/DC8). Returns fields changed, 0 when GS absent.
- (int)ds3PinWalletGold:(int32_t)gold green:(int32_t)green purple:(int32_t)purple;
/// Read wallet EncryptedInts through their native getters; NO when GS is absent.
- (BOOL)ds3ReadWalletGold:(int32_t *)gold green:(int32_t *)green purple:(int32_t *)purple;
/// Read paid-money / paid-crystal EncryptedInts (GS+0x150DD8 / GS+0x150DE8); NO when GS is absent.
- (BOOL)ds3ReadPaidWalletMoney:(int32_t *)paidMoney crystal:(int32_t *)paidCrystal;
/// Write heart/energy EncryptedInt (GS+0x1573E0). Returns NO when GS is absent.
- (BOOL)ds3PinHeartCount:(int32_t)hearts;
/// Read heart/energy EncryptedInt (GS+0x1573E0). Returns NO when GS is absent.
- (BOOL)ds3ReadHeartCount:(int32_t *)hearts;
/// Pin daily challenge points (epoint/npoint/hpoint + their point targets), qstpoint and hub point.
- (int)ds3PinDailyPoints:(int32_t)points;
/// Read daily/quest/challenge point fields; NO when GS is absent.
- (BOOL)ds3ReadDailyPointsEasy:(int32_t *)easy normal:(int32_t *)normal hard:(int32_t *)hard
                         quest:(int32_t *)quest challenge:(int32_t *)challenge;
/// Mode 104 only: write GS+0x245498 (cmd 222 p2 curstep).
- (BOOL)ds3SetRaidStep:(int32_t)step;
/// Mode 23 cmd 102 p5 raw wave/kill counter (GS+0x21D0F8). Experimental.
- (BOOL)ds3SetMode23Wave:(int32_t)value;
/// cmd 122 p5 source EncryptedInt (GS+0x21D160, modes 22/23/24/68). Experimental.
- (BOOL)ds3SetToken160Source:(int32_t)value;
/// Shared cmd 122 p6 / Mode 23 cmd 102 p9 source EncryptedInt (GS+0x21D170). Experimental.
- (BOOL)ds3SetToken170Source:(int32_t)value;
/// Mode 39 cmd 274 p2 source (GS+0x24D6D0). Experimental.
- (BOOL)ds3SetMode39Field:(int32_t)value;
/// Mode 41 cmd 274 p0/p2 sources (GS+0x24D6D4 / GS+0x24D6E0). Experimental.
- (BOOL)ds3SetMode41FieldA:(int32_t)value;
- (BOOL)ds3SetMode41FieldB:(int32_t)value;

@end
