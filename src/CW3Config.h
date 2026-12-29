#pragma once
#import <Foundation/Foundation.h>

@interface CW3Config : NSObject

+ (instancetype)shared;
- (void)load;
- (void)save;
- (void)resetAll;

// === Combat ===
@property (nonatomic, assign) float damageMultiplier; // 1.0 .. 100.0
@property (nonatomic, assign) float hpMultiplier;     // 1.0 .. 500.0
@property (nonatomic, assign) float attackSpeedMult;  // 1.0 .. 50.0 (Units animTick + Turret fire rate)
@property (nonatomic, assign) float moveSpeedMult;    // 1.0 .. 5.0
@property (nonatomic, assign) BOOL killAura;
@property (nonatomic, assign) BOOL oneHitKill;
@property (nonatomic, assign) BOOL towerGodMode;
@property (nonatomic, assign) BOOL enemyZeroAtk;
@property (nonatomic, assign) BOOL enemyFreeze;       // Native Freeze status (6) + posX lock
@property (nonatomic, assign) BOOL nativeTeamFreeze;  // GS+2384892 native enemy team freeze timer
@property (nonatomic, assign) BOOL deleteEnemyProj;
@property (nonatomic, assign) BOOL antiFreeze;        // Full CC Immunity (Stun/Freeze/Burn/Poison/Slow)
@property (nonatomic, assign) BOOL alwaysElementAdvantage; // ENT_OFF_ELEMENT low 2 digits = 7 (all-counter)
@property (nonatomic, assign) BOOL stripEnemySpecSkills;   // Zero enemy active special skills/auras (GS+1972380)
@property (nonatomic, assign) BOOL globalBattleAdvantage;  // GS+2216224 = 6 (+20% ally DMG / -20% DMG taken)
@property (nonatomic, assign) BOOL alwaysUnitUlt;     // Zero unit skill CD + passive CD
@property (nonatomic, assign) BOOL megaKnockback;     // Ally knockback power = 999999
@property (nonatomic, assign) BOOL superArmor;        // Ally knockback resist = 9999999
@property (nonatomic, assign) BOOL noCooldown;        // Hero/Gunner skill CD = 0
@property (nonatomic, assign) BOOL autoCastSkills;    // Hero/Gunner auto-cast (modes 33/39/41/131)

// === Turret & Storms ===
@property (nonatomic, assign) BOOL turretAutoAim;     // Native GS+1953024 Auto-Aim/Battle
@property (nonatomic, assign) BOOL turretAutoFire;    // Keep GS+1380944 = 1
@property (nonatomic, assign) BOOL turretRapidFire;   // Max turret fire rate (every 2 frames)
@property (nonatomic, assign) BOOL turretMultiShot;   // Spec[45] + 5-way arrow spread + 1.5x DMG
@property (nonatomic, assign) BOOL infiniteArrows;    // Native Spec[27] + arrow refill
@property (nonatomic, assign) float turretDmgMult;    // 1.0 .. 50.0 (GS+2179664)
@property (nonatomic, assign) BOOL disableEnemyTurret;// Silence enemy turret + 0 enemy arrows
@property (nonatomic, assign) BOOL permSpecStorm;     // Keep active storms running forever

// === Army, Auras & 7-Star Deck ===
@property (nonatomic, assign) BOOL freeManaSpawn;     // Instant 100% mana
@property (nonatomic, assign) BOOL zeroManaCost;      // Native Spec[71] free spawn
@property (nonatomic, assign) BOOL lockEnemyMana;     // Enemy mana = 0
@property (nonatomic, assign) BOOL noUnitCooldown;    // Unit spawn CD = 0
@property (nonatomic, assign) BOOL doubleSpawn;       // Native Spec[68]: x2 units per spawn!
@property (nonatomic, assign) BOOL spawnShield;       // Native Spec[86]: shield bubble on spawn!
@property (nonatomic, assign) BOOL noUnitLimit;       // Spawn counter = 0 (200+ cap removed)
@property (nonatomic, assign) BOOL autoSpamUnits;     // Auto-spawn selected slot(s)
@property (nonatomic, assign) BOOL allCombatAuras;    // Full Tier-3 + Secret Ultra Spec[5,8,11,35,51,57,63,67,93,94,99,100,101]
@property (nonatomic, assign) BOOL enemyCurseAura;    // Native Spec[14]: Enemy -20% ATK & +20% DMG taken
@property (nonatomic, assign) BOOL sealEnemySpawn;    // Native Spec[89..92]: Seal enemy tower unit spawning
@property (nonatomic, assign) BOOL permSkillBuffs;    // Hero/Gunner 9 buffs (modes 33/39/41/131)
@property (nonatomic, assign) NSInteger targetDeckSlot; // 0 = All 7 slots, 1..7 = specific slot
@property (nonatomic, assign) BOOL unitMaxLevel;      // Lv30 (29)
@property (nonatomic, assign) BOOL unitMaxEnchant;    // +20
@property (nonatomic, assign) BOOL unitMaxGiant;      // Giant Tier 5 (500!)
@property (nonatomic, assign) BOOL unitMaxPet;        // Pet Lv30 (on 7-star units)
@property (nonatomic, assign) BOOL swap7StarUnit;     // Swap BattleDeck defId to live 7-star unit
@property (nonatomic, assign) NSInteger sevenStarIndex; // Index into discovered 7-star unit list

// === World & Farm ===
@property (nonatomic, assign) float gameSpeed;        // 1.0 .. 20.0
@property (nonatomic, assign) float cameraZoom;       // 0.6 .. 1.6
@property (nonatomic, assign) float allyVisualScale;  // 1.0 .. 3.0
@property (nonatomic, assign) NSInteger targetFps;    // 0 = Default (30), 60 = 60 FPS, 120 = 120 FPS
@property (nonatomic, assign) BOOL skipAnimation;     // Skip non-loop UI/effect animations
@property (nonatomic, assign) BOOL miniEnemies;       // Shrink enemies to 0.4x
@property (nonatomic, assign) BOOL autoWinFarm;       // Auto-destroy enemy tower 3s after battle start
@property (nonatomic, assign) BOOL verboseNetLog;

// === Buff Best (Battle Gold, Mode 23 Crystal/Score & Gunner Drops) ===
@property (nonatomic, assign) NSInteger battleGoldMode; // 0=Off, 1=8,000(Verified), 2=12,000, 3=15,000, 4=20,000 (Adventure Map Mode 3/24)
@property (nonatomic, assign) NSInteger scoreBoostMode; // 0=Off, 1=100M, 2=1B, 3=2B, 4=9.99B (Mode 23 cmd 102 64-bit Score)
@property (nonatomic, assign) NSInteger dropAmountIdx;  // 0=Off, 1=+1, 2=+3, 3=+5, 4=+20
@property (nonatomic, assign) BOOL dropSlot0Gold;       // GS+0x21D090 (Gold Box, x100 per unit — Modes 23 & 33)
@property (nonatomic, assign) BOOL dropSlot1Crystal;    // GS+0x21D0A0 (Crystal / Gem drop — Mode 23 ONLY, auto-filtered in Mode 33!)
@property (nonatomic, assign) BOOL dropSlot2Item3;      // GS+0x21D0B0 (In-battle drop #3 — Modes 23 & 33)
@property (nonatomic, assign) BOOL dropSlot3Item4;      // GS+0x21D0C0 (In-battle drop #4 — Modes 23 & 33)
@property (nonatomic, assign) BOOL dropSlot4Piece;      // GS+0x21D0D0 (Gunner Piece — Mode 33 ONLY, auto-filtered in Mode 23!)

// === Fluent UI Appearance ===
@property (nonatomic, assign) NSInteger fluentThemeIndex; // 0=Dark, 1=Darker, 2=Amethyst, 3=Aqua, 4=Rose, 5=Light
@property (nonatomic, assign) BOOL acrylicEnabled;        // Blurred glass backdrop

@end
