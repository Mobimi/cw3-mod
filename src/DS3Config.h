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
/// Runtime-validated single-field write used by the LAN /cfg route.
/// Accepts only writable numeric DS3Config properties, rejects NSNull/containers, then clamps.
- (BOOL)setFieldValue:(id)value forKey:(NSString *)key error:(NSString **)error;

// === AUTO reward mode: Adventure gold override + auto-heal when enabled ===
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
@property (nonatomic, assign) BOOL dropExtraModesOn;      // experimental: also pin drop slots for cmd 122 modes 22/24/68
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
@property (nonatomic, assign) int64_t scoreTarget;       // Siege (Mode 23) custom score
@property (nonatomic, assign) BOOL raidScoreOn;          // Raid (Mode 22) 3-field score buff
@property (nonatomic, assign) int64_t raidExistingScore;
@property (nonatomic, assign) int64_t raidAcquiredScore;
@property (nonatomic, assign) int64_t raidCurrentScore;
@property (nonatomic, assign) BOOL teamScoreOn;          // Team Battle (Mode 24) 3-field score buff
@property (nonatomic, assign) int64_t teamExistingScore;
@property (nonatomic, assign) int64_t teamAcquiredScore;
@property (nonatomic, assign) int64_t teamCurrentScore;
@property (nonatomic, assign) BOOL gunnerScoreOn;        // Gunner Mode (33/39/41) score buff
@property (nonatomic, assign) int64_t gunnerScoreTarget;
@property (nonatomic, assign) BOOL gunnerKillsOn;
@property (nonatomic, assign) NSInteger gunnerKills;     // Mode 33
@property (nonatomic, assign) BOOL gunnerP0On;           // Mode 33 cmd278 raw p0 <- GS+0x1519DC
@property (nonatomic, assign) NSInteger gunnerP0Value;
@property (nonatomic, assign) BOOL gunnerP2On;           // Mode 33 cmd278 raw p2 <- GS+0x24AE5C
@property (nonatomic, assign) NSInteger gunnerP2Value;
@property (nonatomic, assign) BOOL towerFloorOn;
@property (nonatomic, assign) NSInteger towerFloor;      // Modes 131/132 -> cmd 304 p1
@property (nonatomic, assign) BOOL slot6On;              // cmd 108 param 6 -> GS+0x233154
@property (nonatomic, assign) NSInteger slot6Value;
@property (nonatomic, assign) BOOL slot9On;              // cmd 108 param 9 -> GS+0x24479C
@property (nonatomic, assign) NSInteger slot9Value;
@property (nonatomic, assign) BOOL raidSeqOn;            // cmd 222 record+0 stg_seq (experimental)
@property (nonatomic, assign) int64_t raidSeqValue;       // cmd 222 p0 is only the low signed int32 of stg_seq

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
@property (nonatomic, assign) BOOL expectedStageOn;       // cmd 108 p6 expected-stage fields: write stage-1 to 0x1FF4B0/C0/D0
@property (nonatomic, assign) NSInteger expectedStageValue; // 1..300 input stage the local progression check should accept
@property (nonatomic, assign) BOOL slot4On; @property (nonatomic, assign) NSInteger slot4Value; // byte ^ 1
@property (nonatomic, assign) BOOL slot5On; @property (nonatomic, assign) NSInteger slot5Value; // byte
@property (nonatomic, assign) BOOL slot7On; @property (nonatomic, assign) NSInteger slot7Value; // int != 0
@property (nonatomic, assign) BOOL slot8On; @property (nonatomic, assign) NSInteger slot8Value; // int + 1
@property (nonatomic, assign) BOOL raidTamperOn;         // mode 104 record stage/level/limit + chksum
@property (nonatomic, assign) NSInteger raidStage;
@property (nonatomic, assign) NSInteger raidLevel;
@property (nonatomic, assign) NSInteger raidLimit;
// Legacy keys kept for config compatibility only. Mode 106 p1/p2 are daily difficulty/stage, not score;
// DS3Exploits no longer applies these (use the daily bypass fields below instead).
@property (nonatomic, assign) BOOL teamFieldOn;
@property (nonatomic, assign) NSInteger teamFieldA;
@property (nonatomic, assign) NSInteger teamFieldB;
@property (nonatomic, assign) BOOL raidStepOn;           // mode 104 cmd 222 p2 -> GS+0x245498 curstep
@property (nonatomic, assign) int64_t raidStepTarget;
@property (nonatomic, assign) BOOL shopQtyOn;            // cmd 130 p1 quantity tamper
@property (nonatomic, assign) NSInteger shopQty;

// === Mode 23/39/41 raw request probes (IDA-verified fields, server acceptance unknown) ===
@property (nonatomic, assign) BOOL mode23WaveOn;          // cmd 102 p5 <- GS+0x21D0F8
@property (nonatomic, assign) NSInteger mode23WaveValue;
@property (nonatomic, assign) BOOL token160On;            // cmd 122 p5 source EncryptedInt GS+0x21D160 (modes 22/23/24/68)
@property (nonatomic, assign) NSInteger token160Value;
@property (nonatomic, assign) BOOL token170On;            // shared EncryptedInt GS+0x21D170: cmd122 p6 + mode23 cmd102 p9
@property (nonatomic, assign) NSInteger token170Value;
@property (nonatomic, assign) BOOL mode39FieldOn;         // cmd 274 p2 <- GS+0x24D6D0
@property (nonatomic, assign) NSInteger mode39FieldValue;
@property (nonatomic, assign) BOOL mode41FieldAOn;        // cmd 274 p0 <- GS+0x24D6D4
@property (nonatomic, assign) NSInteger mode41FieldAValue;
@property (nonatomic, assign) BOOL mode41FieldBOn;        // cmd 274 p2 <- GS+0x24D6E0
@property (nonatomic, assign) NSInteger mode41FieldBValue;

// === Server-reply bypass (client-visible; rewrites NSJSONSerialization replies + pins GS fields) ===
@property (nonatomic, assign) BOOL walletBypassOn;
@property (nonatomic, assign) int64_t walletGoldTarget;      // money, default 99,999,999
@property (nonatomic, assign) int64_t walletGreenTarget;     // crystal / crytal, default 99,999
@property (nonatomic, assign) int64_t walletPurpleTarget;    // redcry, default 999,999
@property (nonatomic, assign) BOOL dailyBypassOn;            // daily challenge + daily quest points
@property (nonatomic, assign) int64_t dailyPointTarget;      // epoint/npoint/hpoint/qstpoint/point, default 999,999
@property (nonatomic, assign) BOOL heartBypassOn;            // heartcnt client-visible bypass
@property (nonatomic, assign) int64_t heartTarget;           // default 999, clamped 0..999999

// === Diagnostics ===
@property (nonatomic, assign) BOOL netRingOn;
@property (nonatomic, assign) BOOL logMoneyDelta;
@property (nonatomic, assign) BOOL autoCopySvr;
@property (nonatomic, readonly) NSDictionary<NSString *, NSNumber *> *stageCaps;

- (void)rememberCap:(int64_t)cap forStage:(NSString *)stage;
- (int64_t)capForStage:(NSString *)stage;
- (void)clearCaps;

@end
