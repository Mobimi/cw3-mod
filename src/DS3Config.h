#pragma once
#import <Foundation/Foundation.h>

/// DeepSeek Mod CW3 — settings owned by the DS3 panel only.
/// Kept in its own JSON file so the original CW3Client config stays untouched.
@interface DS3Config : NSObject

+ (instancetype)shared;
- (void)load;
- (void)save;

// === Gold override (Adventure Mode 3/24, cmd 108) ===
@property (nonatomic, assign) BOOL goldOverrideOn;
@property (nonatomic, assign) int64_t goldTarget;        // 0..2000000, applied while in battle
@property (nonatomic, assign) BOOL playtimeBoostOn;
@property (nonatomic, assign) double playtimeMult;       // 1.0 .. 10.0 -> frames multiplier at send time
@property (nonatomic, assign) NSInteger burstCount;      // 0..20  (reserved: replay cmd 108)
@property (nonatomic, assign) NSInteger burstIntervalMs; // 300..5000

// === Drop / crystal override (Mode 23 / 33) ===
@property (nonatomic, assign) BOOL dropOverrideOn;
@property (nonatomic, assign) NSInteger dropAmount;      // 0..500 per slot
@property (nonatomic, assign) BOOL slotGoldBox;
@property (nonatomic, assign) BOOL slotCrystal;
@property (nonatomic, assign) BOOL slotDrop3;
@property (nonatomic, assign) BOOL slotDrop4;
@property (nonatomic, assign) BOOL slotGunnerPiece;

// === Extra battle actions ===
@property (nonatomic, assign) BOOL autoHealAllies;
@property (nonatomic, assign) BOOL autoKillTower;        // destroys enemy tower after N ticks
@property (nonatomic, assign) NSInteger autoKillDelayTicks;

// === Diagnostics ===
@property (nonatomic, assign) BOOL netRingOn;
@property (nonatomic, assign) BOOL logMoneyDelta;

@end
