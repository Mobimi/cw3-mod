#pragma once
#import <Foundation/Foundation.h>

/// DeepSeek Mod CW3 — settings owned by the DS3 panel only.
/// Kept in its own JSON file so the original CW3Client config stays untouched.
@interface DS3Config : NSObject

+ (instancetype)shared;
- (void)load;
- (void)save;

- (NSString *)exportJSON;
- (BOOL)importJSON:(NSString *)json;

// === AUTO master mode (one switch, safe stack on) ===
@property (nonatomic, assign) BOOL autoMode;
@property (nonatomic, assign) BOOL autoLogOn;            // append every clear to Documents/ds3_auto.log
@property (nonatomic, assign) BOOL dropAutoOn;           // escalate crystal drop amount in Mode 23
@property (nonatomic, assign) BOOL playtimeProbeOn;      // when a clear is rejected, retry next battle with playtime x4
@property (nonatomic, assign) int64_t lastCrystal;       // last absolute crystal balance seen

// === Gold override (Adventure Mode 3/24, cmd 108) ===
@property (nonatomic, assign) BOOL goldOverrideOn;
@property (nonatomic, assign) int64_t goldTarget;        // 0..2000000, applied while in battle
@property (nonatomic, assign) BOOL playtimeBoostOn;
@property (nonatomic, assign) double playtimeMult;       // 1.0 .. 10.0
@property (nonatomic, assign) BOOL autoCalOn;            // walk the cap up by autoCalStep each clear
@property (nonatomic, assign) NSInteger autoCalStep;     // 50..5000
@property (nonatomic, assign) int64_t autoCalMax;        // hard ceiling for the sweep

// === Drop / crystal override (Mode 23 / 33) ===
@property (nonatomic, assign) BOOL dropOverrideOn;
@property (nonatomic, assign) NSInteger dropAmount;      // default for all slots (legacy)
@property (nonatomic, assign) BOOL slotGoldBox;
@property (nonatomic, assign) BOOL slotCrystal;
@property (nonatomic, assign) BOOL slotDrop3;
@property (nonatomic, assign) BOOL slotDrop4;
@property (nonatomic, assign) BOOL slotGunnerPiece;
@property (nonatomic, assign) NSInteger dropAmount0;     // per-slot amounts
@property (nonatomic, assign) NSInteger dropAmount1;
@property (nonatomic, assign) NSInteger dropAmount2;
@property (nonatomic, assign) NSInteger dropAmount3;
@property (nonatomic, assign) NSInteger dropAmount4;

// === Other reward modes ===
@property (nonatomic, assign) BOOL scoreOn;
@property (nonatomic, assign) int64_t scoreTarget;       // Mode 23/39/41
@property (nonatomic, assign) BOOL gunnerKillsOn;
@property (nonatomic, assign) NSInteger gunnerKills;     // Mode 33
@property (nonatomic, assign) BOOL towerFloorOn;
@property (nonatomic, assign) NSInteger towerFloor;      // Mode 132
@property (nonatomic, assign) BOOL slot6On;              // cmd 108 param 6 -> GS+0x233154
@property (nonatomic, assign) NSInteger slot6Value;
@property (nonatomic, assign) BOOL slot9On;              // cmd 108 param 9 -> GS+0x24479C
@property (nonatomic, assign) NSInteger slot9Value;
@property (nonatomic, assign) BOOL raidSeqOn;            // cmd 222 record+0 stg_seq (experimental)
@property (nonatomic, assign) int64_t raidSeqValue;

// === Burst / replay (experimental) ===
@property (nonatomic, assign) BOOL burstOn;
@property (nonatomic, assign) NSInteger burstCount;      // 1..10
@property (nonatomic, assign) NSInteger burstIntervalMs; // 300..5000

// === Extra battle actions ===
@property (nonatomic, assign) BOOL autoHealAllies;
@property (nonatomic, assign) BOOL autoKillTower;
@property (nonatomic, assign) BOOL autoKillNonMap;       // auto-kill ONLY outside Adventure 3/24 (test)
@property (nonatomic, assign) NSInteger autoKillDelayTicks;
@property (nonatomic, assign) BOOL autoWinMap;               // Adventure 3/24: soften enemy castle to hp 1 so the game's own victory path runs
@property (nonatomic, assign) NSInteger autoWinMapDelayTicks; // ticks after battle start before the castle is softened (10 Hz)

// === Deep exploit wave (2026-12-17) ===
@property (nonatomic, assign) BOOL stageSpoofOn;          // cmd 108 p3 stage spoof
@property (nonatomic, assign) NSInteger stageSpoofValue;  // 1..300
@property (nonatomic, assign) BOOL slot4On; @property (nonatomic, assign) NSInteger slot4Value; // byte ^ 1
@property (nonatomic, assign) BOOL slot5On; @property (nonatomic, assign) NSInteger slot5Value; // byte
@property (nonatomic, assign) BOOL slot7On; @property (nonatomic, assign) NSInteger slot7Value; // int != 0
@property (nonatomic, assign) BOOL slot8On; @property (nonatomic, assign) NSInteger slot8Value; // int + 1
@property (nonatomic, assign) BOOL raidTamperOn;         // mode 104 record stage/level/limit + chksum
@property (nonatomic, assign) NSInteger raidStage;
@property (nonatomic, assign) NSInteger raidLevel;
@property (nonatomic, assign) NSInteger raidLimit;
@property (nonatomic, assign) BOOL teamFieldOn;          // mode 106 cmd 236 p1/p2
@property (nonatomic, assign) NSInteger teamFieldA;
@property (nonatomic, assign) NSInteger teamFieldB;
@property (nonatomic, assign) BOOL shopQtyOn;            // cmd 130 p1 quantity tamper
@property (nonatomic, assign) NSInteger shopQty;

// === Diagnostics ===
@property (nonatomic, assign) BOOL netRingOn;
@property (nonatomic, assign) BOOL logMoneyDelta;
@property (nonatomic, assign) BOOL autoCopySvr;
@property (nonatomic, readonly) NSDictionary<NSString *, NSNumber *> *stageCaps;

- (void)rememberCap:(int64_t)cap forStage:(NSString *)stage;
- (int64_t)capForStage:(NSString *)stage;
- (void)clearCaps;

@end
