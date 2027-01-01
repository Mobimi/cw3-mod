#import "CW3Hooks.h"
#import "CW3Offsets.h"
#import "CW3ModeNames.h"
#import "CW3Config.h"
#import "DS3Config.h"
#import "CW3Logger.h"
#import <objc/runtime.h>
#include <math.h>
#include <string.h>

typedef void *(*fn_state_mgr_update_t)(void *stateMgr, float dt);
typedef float *(*fn_enc_float_ptr_t)(void *encFloatObj);
typedef int32_t *(*fn_enc_int_ptr_t)(void *encIntObj);
typedef void (*fn_enc_int_set_t)(void *encIntObj, int32_t *valPtr);
typedef int64_t *(*fn_enc_int64_ptr_t)(void *encInt64Obj);
typedef void (*fn_enc_int64_set_t)(void *encInt64Obj, int64_t *valPtr);
typedef int64_t (*fn_spawn_player_unit_t)(void *gameState, int32_t slotPlus4, int32_t mode);
typedef void (*fn_use_skill_t)(void *gameState, int32_t entityIdx, int32_t skillIdx);
typedef int64_t (*fn_get_battle_gold_t)(void *gameState);
typedef void *(*fn_set_battle_gold_t)(void *gameState, int64_t gold);

// ============================================================================
// Safe EncryptedInt / EncryptedFloat helpers (verified vtable layouts)
// ============================================================================

static bool readEncryptedIntAt(uintptr_t objAddr, size_t vtableOff, int32_t &outVal) {
    if (!objAddr) return false;
    uintptr_t vtable = 0, fnAddr = 0;
    if (!CW3Offsets::safeRead<uintptr_t>(objAddr, vtable) || vtable < 0x100000000ULL) return false;
    if (!CW3Offsets::safeRead<uintptr_t>(vtable + vtableOff, fnAddr) || fnAddr < 0x100000000ULL) return false;
    fn_enc_int_ptr_t getPtr = (fn_enc_int_ptr_t)fnAddr;
    int32_t *pVal = getPtr((void *)objAddr);
    if (!pVal) return false;
    return CW3Offsets::safeRead<int32_t>((uintptr_t)pVal, outVal);
}

static bool writeEncryptedIntPtr16(uintptr_t objAddr, int32_t value, bool onlyIfLess, bool onlyIfGreater) {
    if (!objAddr) return false;
    uintptr_t vtable = 0, fnAddr = 0;
    if (!CW3Offsets::safeRead<uintptr_t>(objAddr, vtable) || vtable < 0x100000000ULL) return false;
    if (!CW3Offsets::safeRead<uintptr_t>(vtable + 16, fnAddr) || fnAddr < 0x100000000ULL) return false;
    fn_enc_int_ptr_t getPtr = (fn_enc_int_ptr_t)fnAddr;
    int32_t *pVal = getPtr((void *)objAddr);
    if (!pVal) return false;
    int32_t cur = 0;
    if (!CW3Offsets::safeRead<int32_t>((uintptr_t)pVal, cur)) return false;
    if (onlyIfLess && cur >= value) return false;
    if (onlyIfGreater && cur <= value) return false;
    return CW3Offsets::safeWrite<int32_t>((uintptr_t)pVal, value);
}

static bool writeEncryptedIntSet24(uintptr_t objAddr, int32_t value) {
    if (!objAddr) return false;
    uintptr_t vtable = 0, setAddr = 0;
    if (!CW3Offsets::safeRead<uintptr_t>(objAddr, vtable) || vtable < 0x100000000ULL) return false;
    if (!CW3Offsets::safeRead<uintptr_t>(vtable + 24, setAddr) || setAddr < 0x100000000ULL) return false;
    fn_enc_int_set_t setFn = (fn_enc_int_set_t)setAddr;
    int32_t v = value;
    setFn((void *)objAddr, &v);
    // Match native sub_100036F2C @ 0x100037a1c: touch getPtr (vtable+16) after set
    uintptr_t getAddr = 0;
    if (CW3Offsets::safeRead<uintptr_t>(vtable + 16, getAddr) && getAddr >= 0x100000000ULL) {
        ((fn_enc_int_ptr_t)getAddr)((void *)objAddr);
    }
    return true;
}

static bool writeEncryptedIntSet48(uintptr_t objAddr, int32_t value) {
    if (!objAddr) return false;
    uintptr_t vtable = 0, setAddr = 0;
    if (!CW3Offsets::safeRead<uintptr_t>(objAddr, vtable) || vtable < 0x100000000ULL) return false;
    if (!CW3Offsets::safeRead<uintptr_t>(vtable + 48, setAddr) || setAddr < 0x100000000ULL) return false;
    fn_enc_int_set_t setFn = (fn_enc_int_set_t)setAddr;
    int32_t v = value;
    setFn((void *)objAddr, &v);
    return true;
}

static bool readEncryptedInt64At(uintptr_t objAddr, size_t vtableOff, int64_t &outVal) {
    if (!objAddr) return false;
    uintptr_t vtable = 0, fnAddr = 0;
    if (!CW3Offsets::safeRead<uintptr_t>(objAddr, vtable) || vtable < 0x100000000ULL) return false;
    if (!CW3Offsets::safeRead<uintptr_t>(vtable + vtableOff, fnAddr) || fnAddr < 0x100000000ULL) return false;
    int64_t *pVal = ((fn_enc_int64_ptr_t)fnAddr)((void *)objAddr);
    if (!pVal) return false;
    return CW3Offsets::safeRead<int64_t>((uintptr_t)pVal, outVal);
}

static bool writeEncryptedInt64Set24(uintptr_t objAddr, int64_t value) {
    if (!objAddr) return false;
    uintptr_t vtable = 0, setAddr = 0;
    if (!CW3Offsets::safeRead<uintptr_t>(objAddr, vtable) || vtable < 0x100000000ULL) return false;
    if (!CW3Offsets::safeRead<uintptr_t>(vtable + 24, setAddr) || setAddr < 0x100000000ULL) return false;
    int64_t v = value;
    ((fn_enc_int64_set_t)setAddr)((void *)objAddr, &v);
    // Match native sub_10016665C @ 0x100166760: touch getPtr (vtable+16) after set
    uintptr_t getAddr = 0;
    if (CW3Offsets::safeRead<uintptr_t>(vtable + 16, getAddr) && getAddr >= 0x100000000ULL) {
        ((fn_enc_int64_ptr_t)getAddr)((void *)objAddr);
    }
    return true;
}

static void writeEncryptedFloat(uintptr_t objAddr, float value, bool onlyIfLess, bool onlyIfGreater) {
    if (!objAddr) return;
    uintptr_t vtable = 0, fnAddr = 0;
    if (!CW3Offsets::safeRead<uintptr_t>(objAddr, vtable) || vtable < 0x100000000ULL) return;
    if (!CW3Offsets::safeRead<uintptr_t>(vtable + 16, fnAddr) || fnAddr < 0x100000000ULL) return;
    fn_enc_float_ptr_t getPtr = (fn_enc_float_ptr_t)fnAddr;
    float *pVal = getPtr((void *)objAddr);
    if (!pVal) return;
    float cur = 0.0f;
    if (!CW3Offsets::safeRead<float>((uintptr_t)pVal, cur)) return;
    if (onlyIfLess && cur >= value) return;
    if (onlyIfGreater && cur <= value) return;
    CW3Offsets::safeWrite<float>((uintptr_t)pVal, value);
}

static void setSpecSkillActive(uintptr_t gs, size_t idx, int32_t active, int32_t timer) {
    uintptr_t base = gs + CW3Offsets::GS_OFF_SPEC_SKILL_BASE + idx * 8;
    CW3Offsets::safeWrite<int32_t>(base, active);
    CW3Offsets::safeWrite<int32_t>(base + 4, timer);
}

static void ensureSpecStarCap(uintptr_t gs, size_t idx, int32_t minStars) {
    uintptr_t capObj = gs + CW3Offsets::GS_OFF_SPEC_DEF_BASE + idx * CW3Offsets::SPEC_DEF_STRIDE;
    int32_t cur = 0;
    if (readEncryptedIntAt(capObj, 40, cur) && cur < minStars) {
        writeEncryptedIntSet48(capObj, minStars);
    }
}

static BOOL isHeroGunnerMode(int32_t bMode) {
    return (bMode == 33 || bMode == 39 || bMode == 41 || bMode == 131);
}

// ============================================================================
// Runtime state & per-battle backups (clean restore on OFF or scene change)
// ============================================================================

static CW3RuntimeSnapshot g_snap = {0};
static int64_t g_prevEnemyHp[CW3Offsets::ENTITY_COUNT] = {0};
static int64_t g_allyBaseMaxHp[CW3Offsets::ENTITY_COUNT] = {0};
static int64_t g_allyAppliedMaxHp[CW3Offsets::ENTITY_COUNT] = {0};
static float   g_allyAppliedHpMult[CW3Offsets::ENTITY_COUNT] = {0};
static int32_t g_allySpriteId[CW3Offsets::ENTITY_COUNT] = {0};
static float   g_prevAllyPosX[CW3Offsets::ENTITY_COUNT] = {0};
static float   g_frozenEnemyPosX[CW3Offsets::ENTITY_COUNT] = {0};

static float   g_savedWorldScale = 0.0f;
static float   g_savedTurretDmg = -1.0f;
static float   g_savedTurretRate = -999.0f;
static int32_t g_savedTurretSplit = -1;
static int32_t g_savedFps = 0;

static bool    g_deckBackupValid = false;
static int32_t g_savedDeckDefIds[CW3Offsets::BATTLE_DECK_SLOTS] = {-1, -1, -1, -1, -1, -1, -1};
static bool    g_sevenStarScanned = false;
static int32_t g_sevenStarDefIds[256] = {0};
static int32_t g_sevenStarCount = 0;

static uint32_t g_battleTicks = 0;
static int64_t  g_lastBattleGold = 0;
static bool     g_goldBaselineInit = false;
static bool     g_scoreLogged = false;
static size_t   g_autoSpawnCursor = 0;
static bool     g_inSpeedLoop = false;
static ptrdiff_t g_stateMgrIvarOff = -1;

static void resetPerBattleBackups(void) {
    memset(g_prevEnemyHp, 0, sizeof(g_prevEnemyHp));
    memset(g_allyBaseMaxHp, 0, sizeof(g_allyBaseMaxHp));
    memset(g_allyAppliedMaxHp, 0, sizeof(g_allyAppliedMaxHp));
    memset(g_allyAppliedHpMult, 0, sizeof(g_allyAppliedHpMult));
    memset(g_allySpriteId, 0, sizeof(g_allySpriteId));
    memset(g_prevAllyPosX, 0, sizeof(g_prevAllyPosX));
    memset(g_frozenEnemyPosX, 0, sizeof(g_frozenEnemyPosX));
    g_savedWorldScale = 0.0f;
    g_savedTurretDmg = -1.0f;
    g_savedTurretRate = -999.0f;
    g_savedTurretSplit = -1;
    g_deckBackupValid = false;
    g_battleTicks = 0;
    g_lastBattleGold = 0;
    g_goldBaselineInit = false;
    g_scoreLogged = false;
    g_snap.battleGold = 0;
    g_snap.battleScore = 0;
    g_snap.towerFloor = 0;
    memset(g_snap.battleDrops, 0, sizeof(g_snap.battleDrops));
}

static int64_t mode23ScoreTarget(NSInteger mode) {
    switch (mode) {
        case 1: return 100000000LL;   // 100M
        case 2: return 1000000000LL;  // 1 Ti (1B)
        case 3: return 2000000000LL;  // 2 Ti (2B, max safe int32)
        case 4: return 9999999999LL;  // 9.99 Ti (64-bit param[1] via sub_1001A8BA4!)
        default: return 0LL;
    }
}

static int32_t dropPresetValue(NSInteger idx) {
    switch (idx) {
        case 1: return 1;
        case 2: return 3;
        case 3: return 5;
        case 4: return 20;
        default: return 0;
    }
}

static void applyBattleDropBoosts(uintptr_t gs, CW3Config *cfg, int32_t bMode, bool forceTap) {
    if (!gs) return;
    int32_t baseAmt = dropPresetValue(cfg.dropAmountIdx);
    if (forceTap && baseAmt <= 0) baseAmt = 1; // Server-safe default (+1) when tapping button with preset Off

    // Only Modes 23 (cmd 102/122) & 33 (Gunner cmd 278) send GS+0x21D090..0x21D0D0 to server
    bool modeSupportsDrops = (bMode == 23 || bMode == 33);
    BOOL anySelected = cfg.dropSlot0Gold || cfg.dropSlot1Crystal || cfg.dropSlot2Item3 || cfg.dropSlot3Item4 || cfg.dropSlot4Piece;
    BOOL useAll = forceTap && !anySelected;
    const BOOL enabled[5] = {
        useAll ? YES : cfg.dropSlot0Gold,
        useAll ? YES : cfg.dropSlot1Crystal,
        useAll ? YES : cfg.dropSlot2Item3,
        useAll ? YES : cfg.dropSlot3Item4,
        useAll ? YES : cfg.dropSlot4Piece
    };

    for (size_t s = 0; s < CW3Offsets::BATTLE_DROP_SLOTS; s++) {
        uintptr_t slotAddr = gs + CW3Offsets::GS_OFF_BATTLE_DROPS_BASE + s * CW3Offsets::BATTLE_DROP_STRIDE;
        int32_t cur = 0;
        if (!readEncryptedIntAt(slotAddr, 40, cur)) continue;
        g_snap.battleDrops[s] = cur;

        if (baseAmt <= 0 || !enabled[s]) continue;
        if (!forceTap && !modeSupportsDrops) continue;

        // Mode-aware safety filter so leaving Crystal ON for Mode 23 NEVER poisons Gunner (Mode 33),
        // and leaving Gunner Piece (#5) ON NEVER writes unused slot 4 in Mode 23:
        if (!forceTap) {
            if (bMode == 33 && s == 1) continue; // Gunner cmd 278 does NOT return crystal
            if (bMode == 23 && s == 4) continue; // Mode 23 cmd 102 only sends slots 0..3
        }

        // Slot 0 (Gold Box) natively increments by +100 per pickup; slots 1..4 increment by +1
        int32_t target = (s == 0) ? (baseAmt * 100) : baseAmt;
        if (cur < target) {
            if (writeEncryptedIntSet48(slotAddr, target)) {
                g_snap.battleDrops[s] = target;
            }
        }
    }
}

static int64_t battleGoldTargetCap(NSInteger mode) {
    switch (mode) {
        case 1: return 8000LL;   // Verified credited to real lobby wallet on user's iPhone!
        case 2: return 12000LL;
        case 3: return 15000LL;
        case 4: return 20000LL;
        default: return 0LL;
    }
}

static bool isScoreCandidateMode(int32_t bMode) {
    // Only modes with verified cmd 102/274 score builders. Lobby (21), Adventure, Daily and Tower
    // must never receive salt/score writes just because their result state shares the same counter.
    return (bMode == 23 || bMode == 39 || bMode == 41);
}

static bool isAdventureMapMode(int32_t bMode) {
    // Mode 3 (Adventure > Map -> cmd 108) and Mode 24 (uses GS+0x1DF358 earned gold, NOT 8-slot salt!)
    return (bMode == 3 || bMode == 24);
}

static bool isBattleGoldSupportedMode(int32_t bMode) {
    // Adventure Map Modes 3 & 24 use GS+0x1DF358/+0x1DF348 (cmd 108); Mode 23 uses 64-bit Score (sub_1001663D8)!
    return (bMode == 3 || bMode == 24);
}

static bool isBattleGoldInitialized(uintptr_t gs) {
    int64_t salt0 = 0;
    if (!CW3Offsets::safeRead<int64_t>(gs + CW3Offsets::GS_OFF_GOLD_SALT, salt0)) return false;
    return (salt0 >= 217 && salt0 <= 343);
}

static bool readBattleGoldSafe(uintptr_t gs, int32_t bMode, int64_t &outGold) {
    if (!gs) return false;
    if (isAdventureMapMode(bMode)) {
        int32_t earned = 0, bonus = 0;
        if (!readEncryptedIntAt(gs + CW3Offsets::GS_OFF_ADV_EARNED_GOLD, 16, earned)) return false;
        if (bMode == 3) {
            int32_t resultState = 0;
            // cmd 108 p1 omits the bonus when state == 2; expose the exact value sent.
            bool earnedOnly = CW3Offsets::safeRead<int32_t>(gs + CW3Offsets::GS_OFF_RESULT_STATE, resultState)
                              && resultState == 2;
            if (!earnedOnly) readEncryptedIntAt(gs + CW3Offsets::GS_OFF_ADV_BONUS_GOLD, 16, bonus);
        }
        if (earned < 0) earned = 0;
        if (bonus < 0) bonus = 0;
        outGold = (int64_t)earned + (int64_t)bonus;
        return true;
    }
    if (!isBattleGoldInitialized(gs)) return false;
    uintptr_t addrGet = CW3Offsets::resolveAddress(CW3Offsets::RVA_GET_BATTLE_GOLD);
    uintptr_t probe = 0;
    if (!CW3Offsets::safeRead<uintptr_t>(addrGet, probe)) return false;
    int64_t val = ((fn_get_battle_gold_t)addrGet)((void *)gs);
    if (val < 0 || val == -181818) return false;
    outGold = val;
    return true;
}

static bool writeBattleGoldSafe(uintptr_t gs, int32_t bMode, int64_t newGold) {
    if (!gs || newGold < 0) return false;
    if (isAdventureMapMode(bMode)) {
        int32_t bonus = 0;
        if (bMode == 3) {
            int32_t resultState = 0;
            bool earnedOnly = CW3Offsets::safeRead<int32_t>(gs + CW3Offsets::GS_OFF_RESULT_STATE, resultState)
                              && resultState == 2;
            if (!earnedOnly) readEncryptedIntAt(gs + CW3Offsets::GS_OFF_ADV_BONUS_GOLD, 16, bonus);
            if (bonus < 0) bonus = 0;
        }
        int64_t earnedTarget = newGold - (int64_t)bonus;
        if (earnedTarget < 0) earnedTarget = 0;
        if (earnedTarget > 2147483647LL) earnedTarget = 2147483647LL;
        if (!writeEncryptedIntSet24(gs + CW3Offsets::GS_OFF_ADV_EARNED_GOLD, (int32_t)earnedTarget)) return false;
        g_snap.battleGold = earnedTarget + (int64_t)bonus;
        return true;
    }
    if (!isBattleGoldInitialized(gs)) return false;
    uintptr_t addrSet = CW3Offsets::resolveAddress(CW3Offsets::RVA_SET_BATTLE_GOLD);
    uintptr_t probe = 0;
    if (!CW3Offsets::safeRead<uintptr_t>(addrSet, probe)) return false;
    ((fn_set_battle_gold_t)addrSet)((void *)gs, newGold);
    g_snap.battleGold = newGold;
    return true;
}

static void scanSevenStarUnitsIfNeeded(uintptr_t gs) {
    if (!gs || g_sevenStarScanned) return;
    int32_t found = 0;
    for (int32_t defId = 1; defId < (int32_t)CW3Offsets::UNITDEF_SCAN_MAX && found < 256; defId++) {
        uintptr_t ubase = gs + CW3Offsets::GS_OFF_UNITDEF_TABLE + (size_t)defId * CW3Offsets::UNITDEF_STRIDE;
        int32_t starGrade = 0;
        if (!readEncryptedIntAt(ubase + CW3Offsets::UNITDEF_OFF_STAR_GRADE, 40, starGrade)) continue;
        if (starGrade != 7) continue;

        int32_t spriteId = 0;
        if (!readEncryptedIntAt(ubase + CW3Offsets::UNITDEF_OFF_SPRITE_ID, 40, spriteId)) continue;
        if (spriteId <= 0 || spriteId >= 2000) continue;

        int32_t animCheck = 0;
        if (!CW3Offsets::safeRead<int32_t>(gs + CW3Offsets::GS_OFF_ANIM_TABLE + (size_t)spriteId * CW3Offsets::ANIM_TABLE_STRIDE, animCheck)) continue;
        if (animCheck <= 0) continue;

        g_sevenStarDefIds[found++] = defId;
    }
    if (found > 0) {
        g_sevenStarCount = found;
        g_sevenStarScanned = true;
        g_snap.sevenStarCount = found;
        CW3LogInfo(@"DECK", @"Scanned UnitDef table: found %d valid 7-star units (first=%d)", found, g_sevenStarDefIds[0]);
    }
}

static void applyInstantFullMana(uintptr_t gs) {
    writeEncryptedFloat(gs + CW3Offsets::GS_OFF_PLAYER_MANA, 99999.0f, true, false);
}

static void applyLockEnemyMana(uintptr_t gs) {
    writeEncryptedFloat(gs + CW3Offsets::GS_OFF_ENEMY_MANA, 0.0f, false, true);
}

static void applyNoUnitCooldown(uintptr_t gs) {
    if (!gs) return;
    for (size_t slot = 0; slot < CW3Offsets::UNIT_COOLDOWN_SLOTS; slot++) {
        uintptr_t cdObj = gs + CW3Offsets::GS_OFF_UNIT_COOLDOWNS + slot * CW3Offsets::UNIT_COOLDOWN_STRIDE;
        writeEncryptedIntSet48(cdObj, 0);
    }
}

static void applyHeroSkillBuffs(uintptr_t gs, int32_t heroIdx) {
    static const int kBuffIds[] = {2, 3, 4, 5, 6, 8, 9, 12, 16};
    size_t idx = (heroIdx >= 0 && heroIdx < (int32_t)CW3Offsets::ENTITY_COUNT) ? (size_t)heroIdx : 0;
    for (size_t i = 0; i < sizeof(kBuffIds) / sizeof(kBuffIds[0]); i++) {
        int id = kBuffIds[i];
        uint8_t on = 1;
        int32_t tmr = 300;
        CW3Offsets::safeWrite<uint8_t>(gs + CW3Offsets::GS_OFF_SKILL_BUFF_FLAGS + idx * CW3Offsets::HERO_BUFF_FLAG_STRIDE + (size_t)id, on);
        CW3Offsets::safeWrite<int32_t>(gs + CW3Offsets::GS_OFF_SKILL_BUFF_TIMERS + idx * CW3Offsets::HERO_BUFF_TIMER_STRIDE + (size_t)id * 4, tmr);
    }
}

static void stripEnemyActiveSpecSkills(uintptr_t gs) {
    for (size_t idx = 0; idx < CW3Offsets::SPEC_SKILL_SLOTS; idx++) {
        uintptr_t base = gs + CW3Offsets::GS_OFF_ENEMY_SPEC_BASE + idx * 8;
        int32_t active = 0;
        if (CW3Offsets::safeRead<int32_t>(base, active) && active != 0) {
            CW3Offsets::safeWrite<int32_t>(base, 0);
            CW3Offsets::safeWrite<int32_t>(base + 4, 0);
        }
    }
}

static void applyPermanentSpecStorm(uintptr_t gs) {
    for (size_t idx = 15; idx <= 26; idx++) {
        uintptr_t base = gs + CW3Offsets::GS_OFF_SPEC_SKILL_BASE + idx * 8;
        int32_t active = 0, timer = 0;
        if (CW3Offsets::safeRead<int32_t>(base, active) && active == 1) {
            if (CW3Offsets::safeRead<int32_t>(base + 4, timer) && timer < 120) {
                CW3Offsets::safeWrite<int32_t>(base + 4, 240);
            }
        }
    }
}

static void applyAllCombatAuras(uintptr_t gs) {
    // Full Tier-3 MAX + Secret Ultra Buffs verified in CW3.i64:
    // 5/99=ATK+30%, 8/100=SPD+50%, 11=DEF, 35=Crit/Bonus, 51=ManaRegen,
    // 57/93=Kill Bounty Bonus, 63/94=Mana Leech, 67=Half Cost/CD, 101=Secret Turret 1.5x Multi-Shot
    ensureSpecStarCap(gs, 67, 7);
    static const size_t kAuraIds[] = {5, 8, 11, 35, 51, 57, 63, 67, 93, 94, 99, 100, 101};
    for (size_t i = 0; i < sizeof(kAuraIds) / sizeof(kAuraIds[0]); i++) {
        setSpecSkillActive(gs, kAuraIds[i], 1, 300);
    }
}

static void applyEnemyCurseAura(uintptr_t gs) {
    // Native Spec[14]: Enemy -20% ATK (0.8x) & +20% Damage Taken (1.2x) + native curse visual
    setSpecSkillActive(gs, 14, 1, 300);
}

static void applySealEnemySpawn(uintptr_t gs) {
    // Native Spec[89..92]: Seals enemy tower spawning across all star tiers in sub_10003E124
    for (size_t idx = 89; idx <= 92; idx++) {
        setSpecSkillActive(gs, idx, 1, 300);
    }
}

static void applyTurretModifiers(uintptr_t gs, CW3Config *cfg) {
    if (cfg.turretAutoAim) {
        CW3Offsets::safeWrite<uint8_t>(gs + CW3Offsets::GS_OFF_AUTO_BATTLE, 1);
    }
    if (cfg.turretAutoFire) {
        CW3Offsets::safeWrite<uint8_t>(gs + CW3Offsets::GS_OFF_PLAYER_TURRET_FIRE, 1);
    }
    if (cfg.infiniteArrows) {
        setSpecSkillActive(gs, 27, 1, 300); // Native infinite turret ammo buff
        writeEncryptedIntPtr16(gs + CW3Offsets::GS_OFF_GUNNER_ARROWS, 999, true, false);
    }

    // Turret fire-rate (GS + 2179672): used by BOTH Turret Rapid-Fire AND Attack Speed input!
    float curRate = 0.0f;
    if (CW3Offsets::safeRead<float>(gs + CW3Offsets::GS_OFF_TURRET_FIRE_RATE, curRate) && isfinite(curRate) && curRate > -10.0f) {
        if (g_savedTurretRate < -500.0f && curRate < 50.0f) {
            g_savedTurretRate = curRate;
        }
        if (g_savedTurretRate > -500.0f) {
            float desiredRate = g_savedTurretRate;
            if (cfg.turretRapidFire) {
                desiredRate = g_savedTurretRate + 15.0f; // clamps v40 to 2 frames = max machine-gun
            } else if (cfg.attackSpeedMult > 1.01f) {
                desiredRate = g_savedTurretRate + (cfg.attackSpeedMult - 1.0f) * 3.5f;
            }
            if (isfinite(desiredRate) && fabsf(curRate - desiredRate) > 0.05f) {
                CW3Offsets::safeWrite<float>(gs + CW3Offsets::GS_OFF_TURRET_FIRE_RATE, desiredRate);
            }
        }
    }

    // Turret 5-way Multi-Shot + 1.5x DMG (Spec[45] + split level >= 3)
    if (cfg.turretMultiShot) {
        setSpecSkillActive(gs, 45, 1, 300);
        int32_t curSplit = 0;
        if (readEncryptedIntAt(gs + CW3Offsets::GS_OFF_TURRET_SPLIT_LV, 40, curSplit)) {
            if (g_savedTurretSplit < 0) g_savedTurretSplit = curSplit;
            if (curSplit < 3) writeEncryptedIntSet48(gs + CW3Offsets::GS_OFF_TURRET_SPLIT_LV, 3);
        }
    } else if (g_savedTurretSplit >= 0) {
        writeEncryptedIntSet48(gs + CW3Offsets::GS_OFF_TURRET_SPLIT_LV, g_savedTurretSplit);
        g_savedTurretSplit = -1;
    }

    // Turret Arrow DMG multiplier (GS + 2179664)
    float curDmg = 0.0f;
    if (CW3Offsets::safeRead<float>(gs + CW3Offsets::GS_OFF_TURRET_DMG, curDmg) && curDmg > 0.1f && curDmg < 1e9f) {
        if (g_savedTurretDmg < 0.0f) {
            g_savedTurretDmg = curDmg;
        }
        float desiredDmg = g_savedTurretDmg * fmaxf(1.0f, cfg.turretDmgMult);
        if (fabsf(curDmg - desiredDmg) > 0.5f) {
            CW3Offsets::safeWrite<float>(gs + CW3Offsets::GS_OFF_TURRET_DMG, desiredDmg);
        }
    }

    // Disable Enemy Turret
    if (cfg.disableEnemyTurret) {
        CW3Offsets::safeWrite<uint8_t>(gs + CW3Offsets::GS_OFF_ENEMY_TURRET_FIRE, 0);
        writeEncryptedIntPtr16(gs + CW3Offsets::GS_OFF_ENEMY_ARROWS, 0, false, true);
    }
}

static void applyBattleDeckBuffs(uintptr_t gs, CW3Config *cfg) {
    if (!gs) return;

    // Backup original BattleDeck defIds once per battle before any 7-star swap
    if (!g_deckBackupValid) {
        bool anyValid = false;
        for (size_t slot = 0; slot < CW3Offsets::BATTLE_DECK_SLOTS; slot++) {
            uintptr_t unitBase = gs + CW3Offsets::GS_OFF_BATTLE_DECK + slot * CW3Offsets::BATTLE_DECK_STRIDE;
            int32_t defId = -1;
            if (CW3Offsets::safeRead<int32_t>(unitBase + CW3Offsets::DECK_OFF_UNIT_DEF_ID, defId) && defId >= 0 && defId <= 9999) {
                g_savedDeckDefIds[slot] = defId;
                anyValid = true;
            } else {
                g_savedDeckDefIds[slot] = -1;
            }
        }
        if (anyValid) g_deckBackupValid = true;
    }

    if (cfg.swap7StarUnit) {
        scanSevenStarUnitsIfNeeded(gs);
    }

    int32_t active7StarId = -1;
    if (cfg.swap7StarUnit && g_sevenStarCount > 0) {
        NSInteger idx = cfg.sevenStarIndex % g_sevenStarCount;
        if (idx < 0) idx += g_sevenStarCount;
        active7StarId = g_sevenStarDefIds[idx];
        g_snap.current7StarDefId = active7StarId;
    } else {
        g_snap.current7StarDefId = -1;
    }

    NSInteger target = cfg.targetDeckSlot; // 0 = all, 1..7 = specific slot
    for (size_t slot = 0; slot < CW3Offsets::BATTLE_DECK_SLOTS; slot++) {
        uintptr_t unitBase = gs + CW3Offsets::GS_OFF_BATTLE_DECK + slot * CW3Offsets::BATTLE_DECK_STRIDE;
        int32_t origDef = g_deckBackupValid ? g_savedDeckDefIds[slot] : -1;
        bool isTargetSlot = (target == 0 || target == (NSInteger)(slot + 1));

        // 7-star in-battle swap (or clean restore when toggled OFF / slot changed)
        if (g_deckBackupValid && origDef >= 0 && origDef <= 9999) {
            if (cfg.swap7StarUnit && active7StarId > 0 && isTargetSlot) {
                CW3Offsets::safeWrite<int32_t>(unitBase + CW3Offsets::DECK_OFF_UNIT_DEF_ID, active7StarId);
            } else {
                int32_t curDef = -1;
                if (CW3Offsets::safeRead<int32_t>(unitBase + CW3Offsets::DECK_OFF_UNIT_DEF_ID, curDef) && curDef != origDef) {
                    CW3Offsets::safeWrite<int32_t>(unitBase + CW3Offsets::DECK_OFF_UNIT_DEF_ID, origDef);
                }
            }
        }

        if (!isTargetSlot) continue;
        if (!cfg.unitMaxLevel && !cfg.unitMaxEnchant && !cfg.unitMaxGiant && !cfg.unitMaxPet) continue;

        int32_t defId = -1;
        if (!CW3Offsets::safeRead<int32_t>(unitBase + CW3Offsets::DECK_OFF_UNIT_DEF_ID, defId)) continue;
        if (defId < 0 || defId > 9999) continue;

        if (cfg.unitMaxLevel) {
            CW3Offsets::safeWrite<int32_t>(unitBase + CW3Offsets::DECK_OFF_LEVEL, 29);
        }
        if (cfg.unitMaxEnchant) {
            CW3Offsets::safeWrite<int32_t>(unitBase + CW3Offsets::DECK_OFF_ENCHANT, 20);
        }
        if (cfg.unitMaxGiant) {
            // FIXED: sub_10002B53C checks >= 100 and divides by 100 (500 = Giant Tier 5!)
            int32_t curGiant = 0;
            CW3Offsets::safeRead<int32_t>(unitBase + CW3Offsets::DECK_OFF_GIANT_GRADE, curGiant);
            int32_t lowAttr = (curGiant > 0) ? (curGiant % 100) : 0;
            int32_t giantTier5 = 500 + lowAttr;
            if (curGiant != giantTier5) {
                CW3Offsets::safeWrite<int32_t>(unitBase + CW3Offsets::DECK_OFF_GIANT_GRADE, giantTier5);
            }
        }
        if (cfg.unitMaxPet) {
            int32_t petId = -1;
            CW3Offsets::safeRead<int32_t>(unitBase + CW3Offsets::DECK_OFF_PET_ID, petId);
            if (petId < 0 || ((uint32_t)petId >> 4) > 0x270) {
                CW3Offsets::safeWrite<int32_t>(unitBase + CW3Offsets::DECK_OFF_PET_ID, 0);
            }
            CW3Offsets::safeWrite<int32_t>(unitBase + CW3Offsets::DECK_OFF_PET_LEVEL, 30);
        }
    }
}

static void *readStateManagerFromView(id gameMainView) {
    if (!gameMainView) return nullptr;
    if (g_stateMgrIvarOff < 0) {
        Ivar iv = class_getInstanceVariable(object_getClass(gameMainView), "stateManager");
        g_stateMgrIvarOff = iv ? ivar_getOffset(iv) : 0x38;
        CW3LogInfo(@"ENGINE", @"bzGameMainView->stateManager ivar offset = 0x%lx", (long)g_stateMgrIvarOff);
    }
    uintptr_t smPtr = 0;
    uintptr_t objAddr = (uintptr_t)(__bridge void *)gameMainView;
    if (CW3Offsets::safeRead<uintptr_t>(objAddr + (uintptr_t)g_stateMgrIvarOff, smPtr)) {
        return (void *)smPtr;
    }
    return nullptr;
}

@implementation CW3Hooks

+ (instancetype)shared {
    static CW3Hooks *inst = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        inst = [[CW3Hooks alloc] init];
    });
    return inst;
}

- (void)onMainLoopBeforeTick:(id)gameMainView {
    if (g_inSpeedLoop) return;
    uintptr_t gs = g_snap.gameStatePtr;
    if (!gs) return;
    CW3Config *cfg = [CW3Config shared];
    DS3Config *d3 = [DS3Config shared];
    int32_t bMode = g_snap.battleMode;
    if (bMode == 23) {
        if (d3.scoreOn) [self ds3SetScoreTarget:d3.scoreTarget];
        else if (cfg.scoreBoostMode > 0) [self ds3SetScoreTarget:mode23ScoreTarget(cfg.scoreBoostMode)];
    } else if (bMode == 39 || bMode == 41) {
        if (d3.gunnerScoreOn) [self ds3SetGunnerScore:d3.gunnerScoreTarget];
        else if (d3.scoreOn) [self ds3SetGunnerScore:d3.scoreTarget];
        else if (cfg.scoreBoostMode > 0) [self ds3SetGunnerScore:mode23ScoreTarget(cfg.scoreBoostMode)];
    } else if (bMode == 33 && d3.gunnerScoreOn && !d3.gunnerKillsOn) {
        [self ds3SetGunnerScore:d3.gunnerScoreTarget];
    }
    if (d3.raidScoreOn) {
        [self ds3SetRaidScoreExisting:(int32_t)d3.raidExistingScore
                             acquired:(int32_t)d3.raidAcquiredScore
                              current:(int32_t)d3.raidCurrentScore];
    }
    if (d3.teamScoreOn) {
        [self ds3SetTeamBattleScoreExisting:(int32_t)d3.teamExistingScore
                                   acquired:(int32_t)d3.teamAcquiredScore
                                    current:(int32_t)d3.teamCurrentScore];
    }
    if (d3.raidStepOn && d3.raidStepTarget > 0)
        [self ds3SetRaidStep:(int32_t)MIN(d3.raidStepTarget, 2147483647LL)];
    if (d3.towerFloorOn && (g_snap.battleMode == 131 || g_snap.battleMode == 132))
        [self ds3SetTowerFloor:(int32_t)d3.towerFloor];
    if (cfg.freeManaSpawn) {
        applyInstantFullMana(gs);
    }
    if (cfg.lockEnemyMana) {
        applyLockEnemyMana(gs);
    }
    if (cfg.infiniteArrows) {
        writeEncryptedIntPtr16(gs + CW3Offsets::GS_OFF_GUNNER_ARROWS, 999, true, false);
    }
}

- (void)onMainLoopAfterTick:(id)gameMainView {
    if (g_inSpeedLoop) return;

    void *stateMgr = readStateManagerFromView(gameMainView);
    if (!stateMgr) return;

    uintptr_t gs = 0;
    if (CW3Offsets::safeRead<uintptr_t>((uintptr_t)stateMgr + CW3Offsets::SM_OFF_CURRENT_STATE, gs)) {
        if (gs != g_snap.gameStatePtr && gs > 0x100000000ULL) {
            g_snap.gameStatePtr = gs;
            g_sevenStarScanned = false;
            g_sevenStarCount = 0;
            resetPerBattleBackups();
            CW3LogInfo(@"ENGINE", @"Captured GameState* = 0x%lx (pure ObjC)", (unsigned long)gs);
        }
    }

    if (g_snap.gameStatePtr) {
        [self onBattleTick:g_snap.gameStatePtr];
    }

    // Extra ticks for Game Speed (uncapped, min 1x) without touching __TEXT / MSHookFunction
    CW3Config *cfg = [CW3Config shared];
    int steps = (int)lroundf(fmaxf(1.0f, isfinite(cfg.gameSpeed) ? cfg.gameSpeed : 1.0f));
    if (steps > 1) {
        uintptr_t addrUpdate = CW3Offsets::resolveAddress(CW3Offsets::RVA_STATE_MGR_UPDATE);
        uintptr_t probe = 0;
        if (CW3Offsets::safeRead<uintptr_t>(addrUpdate, probe)) {
            fn_state_mgr_update_t fnUpdate = (fn_state_mgr_update_t)addrUpdate;
            float stepDt = (cfg.targetFps == 120) ? (1.0f / 120.0f) : (1.0f / 60.0f);
            g_inSpeedLoop = true;
            for (int s = 1; s < steps; s++) {
                fnUpdate(stateMgr, stepDt);
                if (g_snap.gameStatePtr) {
                    [self onBattleTick:g_snap.gameStatePtr];
                }
            }
            g_inSpeedLoop = false;
        }
    }
}

- (void)onBattleTick:(uintptr_t)gs {
    g_snap.tickCount++;
    int32_t sceneId = 0, bMode = 0;
    CW3Offsets::safeRead<int32_t>(gs + CW3Offsets::GS_OFF_SCENE_ID, sceneId);
    CW3Offsets::safeRead<int32_t>(gs + CW3Offsets::GS_OFF_BATTLE_MODE, bMode);
    if (sceneId != g_snap.sceneId) {
        bool hadRewards = (g_snap.battleGold > 0 || g_snap.battleScore > 0 ||
                           g_snap.battleDrops[0] > 0 || g_snap.battleDrops[1] > 0 ||
                           g_snap.battleDrops[4] > 0);
        if (hadRewards) {
            CW3LogInfo(@"BEST", @"Battle ended (mode=%d): finalGold=%lld score=%lld drops=[%d,%d,%d,%d,%d]",
                       g_snap.battleMode, (long long)g_snap.battleGold, (long long)g_snap.battleScore,
                       g_snap.battleDrops[0], g_snap.battleDrops[1], g_snap.battleDrops[2],
                       g_snap.battleDrops[3], g_snap.battleDrops[4]);
        }
        CW3LogInfo(@"SCENE", @"Scene changed: %d -> %d (battleMode=%d)", g_snap.sceneId, sceneId, bMode);
        resetPerBattleBackups();
    }
    g_snap.sceneId = sceneId;
    g_snap.battleMode = bMode;

    CW3Config *cfg = [CW3Config shared];
    DS3Config *d3 = [DS3Config shared];
    // Raid/Siege result packets read the salted score at submit time, which can happen after
    // the HUD leaves "inBattle". Keep the configured score pinned on both win and lose.
    if (bMode == 23) {
        if (d3.scoreOn) [self ds3SetScoreTarget:d3.scoreTarget];
        else if (cfg.scoreBoostMode > 0) [self ds3SetScoreTarget:mode23ScoreTarget(cfg.scoreBoostMode)];
    } else if (bMode == 39 || bMode == 41) {
        if (d3.gunnerScoreOn) [self ds3SetGunnerScore:d3.gunnerScoreTarget];
        else if (d3.scoreOn) [self ds3SetGunnerScore:d3.scoreTarget];
        else if (cfg.scoreBoostMode > 0) [self ds3SetGunnerScore:mode23ScoreTarget(cfg.scoreBoostMode)];
    } else if (bMode == 33 && d3.gunnerScoreOn && !d3.gunnerKillsOn) {
        [self ds3SetGunnerScore:d3.gunnerScoreTarget];
    }
    if (d3.raidScoreOn) {
        [self ds3SetRaidScoreExisting:(int32_t)d3.raidExistingScore
                             acquired:(int32_t)d3.raidAcquiredScore
                              current:(int32_t)d3.raidCurrentScore];
    }
    if (d3.teamScoreOn) {
        [self ds3SetTeamBattleScoreExisting:(int32_t)d3.teamExistingScore
                                   acquired:(int32_t)d3.teamAcquiredScore
                                    current:(int32_t)d3.teamCurrentScore];
    }
    if (d3.raidStepOn && d3.raidStepTarget > 0)
        [self ds3SetRaidStep:(int32_t)MIN(d3.raidStepTarget, 2147483647LL)];
    // Both cmd 304 builders read GS+0x24F01C; the result-state builder can run after inBattle flips false.
    if (d3.towerFloorOn && (bMode == 131 || bMode == 132))
        [self ds3SetTowerFloor:(int32_t)d3.towerFloor];

    // Target FPS selector (global — works in menus and battle: Default/30, 60, or 120 FPS)
    int32_t curFps = 0;
    if (CW3Offsets::safeRead<int32_t>(gs + CW3Offsets::GS_OFF_CUR_FPS, curFps) && curFps > 0 && curFps <= 120) {
        if (cfg.targetFps == 60 || cfg.targetFps == 120) {
            if (g_savedFps == 0) g_savedFps = curFps;
            if (curFps != (int32_t)cfg.targetFps) {
                CW3Offsets::safeWrite<int32_t>(gs + CW3Offsets::GS_OFF_REQ_FPS, (int32_t)cfg.targetFps);
            }
        } else if (g_savedFps > 0) {
            if (curFps != g_savedFps) {
                CW3Offsets::safeWrite<int32_t>(gs + CW3Offsets::GS_OFF_REQ_FPS, g_savedFps);
            }
            g_savedFps = 0;
        }
    }

    // Check if an actual battle is running:
    // - Adventure/Stage: Player Tower Entity[0] active with maxHp > 0
    // - Hero/Gunner modes (33/39/41/131): Player Hero/Gunner Entity[heroIdx] (GS+0x24D4D0) active with maxHp > 0
    uint8_t towerActive = 0;
    int64_t towerMaxHp = 0;
    CW3Offsets::safeRead<uint8_t>(gs + CW3Offsets::GS_OFF_ENTITY_POOL + CW3Offsets::ENT_OFF_ACTIVE, towerActive);
    CW3Offsets::safeRead<int64_t>(gs + CW3Offsets::GS_OFF_ENTITY_POOL + CW3Offsets::ENT_OFF_MAX_HP, towerMaxHp);
    BOOL inBattle = (towerActive != 0 && towerMaxHp > 0);

    int32_t heroIdx = -1;
    if (isHeroGunnerMode(bMode) || (!inBattle && bMode == 132)) {
        if (CW3Offsets::safeRead<int32_t>(gs + CW3Offsets::GS_OFF_HERO_ENT_IDX, heroIdx) &&
            heroIdx >= 0 && heroIdx < (int32_t)CW3Offsets::ENTITY_COUNT) {
            uintptr_t heroEnt = gs + CW3Offsets::GS_OFF_ENTITY_POOL + (size_t)heroIdx * CW3Offsets::ENTITY_STRIDE;
            uint8_t hAct = 0;
            int64_t hMax = 0;
            CW3Offsets::safeRead<uint8_t>(heroEnt + CW3Offsets::ENT_OFF_ACTIVE, hAct);
            CW3Offsets::safeRead<int64_t>(heroEnt + CW3Offsets::ENT_OFF_MAX_HP, hMax);
            if (hAct != 0 && hMax > 0) {
                inBattle = YES;
            }
        } else {
            heroIdx = -1;
        }
    }
    if (bMode == 132) {
        int32_t fl = 0;
        if (CW3Offsets::safeRead<int32_t>(gs + CW3Offsets::GS_OFF_TOWER_FLOOR, fl) && fl >= 0) {
            g_snap.towerFloor = fl;
        }
    }
    g_snap.inBattle = inBattle;

    if (inBattle) {
        if (!g_inSpeedLoop) g_battleTicks++;
        if (!g_sevenStarScanned && (g_snap.tickCount % 30 == 0)) {
            scanSevenStarUnitsIfNeeded(gs);
        }
    } else {
        g_battleTicks = 0;
    }

    // Battle Gold Modifier (Adventure Map Modes 3 & 24 -> cmd 108):
    // Yield cleanly to DS3Config when custom gold override / autoMode is active so they never fight.
    BOOL ds3OwnsGold = (d3.goldOverrideOn || d3.autoMode);
    int64_t activeGoldCap = (!ds3OwnsGold && isBattleGoldSupportedMode(bMode)) ? battleGoldTargetCap(cfg.battleGoldMode) : 0LL;
    if (inBattle && !g_inSpeedLoop && g_battleTicks >= 15) {
        if (isBattleGoldSupportedMode(bMode)) {
            int64_t curGold = 0;
            if (readBattleGoldSafe(gs, bMode, curGold)) {
                g_snap.battleGold = curGold;
                if (activeGoldCap > 0) {
                    // Keep total battle gold pinned cleanly at targetCap (neither under nor over server cap!)
                    if (curGold != activeGoldCap) {
                        if (writeBattleGoldSafe(gs, bMode, activeGoldCap)) {
                            curGold = g_snap.battleGold;
                        }
                    }
                }
                g_lastBattleGold = curGold;
                g_goldBaselineInit = true;
            }
        }

        // Score Booster across Siege (23/39/41) + any other battle mode that initializes the 8-slot salt:
        // - Mode 23 (cmd 102 -> Case 103): param[1] (sub_1001663D8) is 8-byte int64_t (up to 9.99B!), param[4] (0x21D068) is 4-byte int32_t (<= 2B)
        // - Mode 39/41 & other salted modes: param[1] (sub_1001663D8) clamped <= 2B (4-byte int32 safe!) + HUD display GS+0x24D6D8
        if (isScoreCandidateMode(bMode) && (g_snap.tickCount % 15 == 0)) {
            int64_t curSaltScore = 0;
            bool saltOk = readBattleGoldSafe(gs, bMode, curSaltScore);
            int64_t curEncScore = 0;
            bool encOk = (bMode == 23) && readEncryptedInt64At(gs + CW3Offsets::GS_OFF_MODE23_SCORE, 16, curEncScore);
            if (saltOk) g_snap.battleScore = curSaltScore;
            else if (encOk) g_snap.battleScore = curEncScore;

            bool hasTarget = false;
            int64_t targetScore = 0;
            if ((bMode == 39 || bMode == 41) && d3.gunnerScoreOn) {
                hasTarget = true;
                targetScore = d3.gunnerScoreTarget;
            } else if (d3.scoreOn) {
                hasTarget = true;
                targetScore = d3.scoreTarget;
            } else if (cfg.scoreBoostMode > 0) {
                hasTarget = true;
                targetScore = mode23ScoreTarget(cfg.scoreBoostMode);
            }
            if (hasTarget) {
                int64_t safeInt32Target = (targetScore > 2147483647LL) ? 2147483647LL : targetScore;
                int64_t saltTarget = (bMode == 23) ? targetScore : safeInt32Target;
                if (saltOk && curSaltScore != saltTarget) {
                    if (writeBattleGoldSafe(gs, bMode, saltTarget)) {
                        g_snap.battleScore = saltTarget;
                        if (!g_scoreLogged) {
                            g_scoreLogged = true;
                            CW3LogInfo(@"BEST", @"Score boost applied (mode=%d): %lld -> %lld", bMode, (long long)curSaltScore, (long long)saltTarget);
                        }
                    }
                }
                if (encOk && curEncScore != safeInt32Target) {
                    writeEncryptedInt64Set24(gs + CW3Offsets::GS_OFF_MODE23_SCORE, safeInt32Target);
                }
                if (bMode == 23) {
                    int64_t curAttk = 0;
                    if (CW3Offsets::safeRead<int64_t>(gs + CW3Offsets::GS_OFF_SIEGE_ATTKSCORE, curAttk) && curAttk != targetScore) {
                        CW3Offsets::safeWrite<int64_t>(gs + CW3Offsets::GS_OFF_SIEGE_ATTKSCORE, targetScore);
                    }
                }
                if (bMode == 39 || bMode == 41) {
                    int32_t disp = 0;
                    if (CW3Offsets::safeRead<int32_t>(gs + CW3Offsets::GS_OFF_MODE39_SCORE_DISP, disp) && disp != (int32_t)safeInt32Target) {
                        CW3Offsets::safeWrite<int32_t>(gs + CW3Offsets::GS_OFF_MODE39_SCORE_DISP, (int32_t)safeInt32Target);
                    }
                }
            }
        }

        // 5 In-Battle Drop Slots (GS+0x21D090..0x21D0D0, mode-filtered for Mode 23 & Mode 33)
        // Yield cleanly to DS3Config when per-slot dropOverrideOn is active so they never fight.
        if (!d3.dropOverrideOn && (g_snap.tickCount % 15 == 0)) {
            applyBattleDropBoosts(gs, cfg, bMode, false);
        }
    }

    // Auto-Win Farm: triggers once ~3s after battle starts so server/stage init finishes cleanly
    if (inBattle && cfg.autoWinFarm && !g_inSpeedLoop && g_battleTicks == 90) {
        [self instantWinBattle];
    }

    // 1. Cooldowns, Limits, Native Buffs, Turret & Camera Zoom
    if (cfg.noCooldown) {
        uintptr_t cdBase = gs + CW3Offsets::GS_OFF_SKILL_COOLDOWNS;
        for (size_t i = 0; i < CW3Offsets::SKILL_COOLDOWN_INTS; i++) {
            int32_t cd = 0;
            if (CW3Offsets::safeRead<int32_t>(cdBase + i * 4, cd) && cd > 0) {
                CW3Offsets::safeWrite<int32_t>(cdBase + i * 4, 0);
            }
        }
    }
    if (cfg.noUnitCooldown) {
        applyNoUnitCooldown(gs);
    }
    if (cfg.noUnitLimit) {
        int32_t spawnCnt = 0;
        if (CW3Offsets::safeRead<int32_t>(gs + CW3Offsets::GS_OFF_SPAWN_COUNT, spawnCnt) && spawnCnt > 0) {
            CW3Offsets::safeWrite<int32_t>(gs + CW3Offsets::GS_OFF_SPAWN_COUNT, 0);
        }
    }
    if (cfg.antiFreeze) {
        int32_t pf = 0;
        if (CW3Offsets::safeRead<int32_t>(gs + CW3Offsets::GS_OFF_PLAYER_FREEZE_TMR, pf) && pf > 0) {
            CW3Offsets::safeWrite<int32_t>(gs + CW3Offsets::GS_OFF_PLAYER_FREEZE_TMR, 0);
        }
    }
    if (inBattle && cfg.nativeTeamFreeze) {
        int32_t ef = 0;
        if (CW3Offsets::safeRead<int32_t>(gs + CW3Offsets::GS_OFF_ENEMY_FREEZE_TMR, ef) && ef < 60) {
            CW3Offsets::safeWrite<int32_t>(gs + CW3Offsets::GS_OFF_ENEMY_FREEZE_TMR, 120);
        }
    }
    if (inBattle && cfg.alwaysUnitUlt) {
        // Zero all 7 player unit active skill cooldown slots (GS + 2366560, stride 8)
        for (size_t slot = 0; slot < CW3Offsets::BATTLE_DECK_SLOTS; slot++) {
            uintptr_t cdAddr = gs + CW3Offsets::GS_OFF_UNIT_SKILL_CDS + slot * 8;
            int32_t cd = 0;
            if (CW3Offsets::safeRead<int32_t>(cdAddr, cd) && cd > 0) {
                CW3Offsets::safeWrite<int32_t>(cdAddr, 0);
            }
        }
    }

    // Native Special Skill Buffs (paced every 10-15 ticks)
    if (inBattle && (g_snap.tickCount % 12 == 0)) {
        if (cfg.allCombatAuras) {
            applyAllCombatAuras(gs);
        }
        if (cfg.enemyCurseAura) {
            applyEnemyCurseAura(gs);
        }
        if (cfg.sealEnemySpawn) {
            applySealEnemySpawn(gs);
        }
        if (cfg.doubleSpawn) {
            ensureSpecStarCap(gs, 68, 7);
            setSpecSkillActive(gs, 68, 1, 300);
        }
        if (cfg.zeroManaCost) {
            ensureSpecStarCap(gs, 71, 7);
            setSpecSkillActive(gs, 71, 1, 300);
        }
        if (cfg.spawnShield) {
            ensureSpecStarCap(gs, 86, 7);
            setSpecSkillActive(gs, 86, 1, 300);
        }
        if (cfg.permSkillBuffs && isHeroGunnerMode(bMode)) {
            applyHeroSkillBuffs(gs, heroIdx);
        }
        if (cfg.stripEnemySpecSkills) {
            stripEnemyActiveSpecSkills(gs);
        }
        if (cfg.globalBattleAdvantage) {
            int32_t adv = 0;
            if (CW3Offsets::safeRead<int32_t>(gs + CW3Offsets::GS_OFF_GLOBAL_ADVANTAGE, adv) && adv != 6) {
                CW3Offsets::safeWrite<int32_t>(gs + CW3Offsets::GS_OFF_GLOBAL_ADVANTAGE, 6);
            }
        }
        if (cfg.permSpecStorm) {
            applyPermanentSpecStorm(gs);
        }
    }

    if (inBattle) {
        applyTurretModifiers(gs, cfg);
    }

    if (inBattle && (g_snap.tickCount % 15 == 0)) {
        applyBattleDeckBuffs(gs, cfg);
    }

    // Camera Zoom (World Scale)
    if (fabsf(cfg.cameraZoom - 1.0f) > 0.02f) {
        float curScale = 0.0f;
        if (CW3Offsets::safeRead<float>(gs + CW3Offsets::GS_OFF_WORLD_SCALE, curScale) && curScale > 0.1f && curScale < 10.0f) {
            if (g_savedWorldScale <= 0.1f) g_savedWorldScale = curScale;
            float desired = g_savedWorldScale * cfg.cameraZoom;
            if (fabsf(curScale - desired) > 0.01f) {
                CW3Offsets::safeWrite<float>(gs + CW3Offsets::GS_OFF_WORLD_SCALE, desired);
            }
        }
    } else if (g_savedWorldScale > 0.1f) {
        CW3Offsets::safeWrite<float>(gs + CW3Offsets::GS_OFF_WORLD_SCALE, g_savedWorldScale);
        g_savedWorldScale = 0.0f;
    }

    // Auto-Spam Units (safe cap < 120 allies, paced every 10 ticks)
    if (inBattle && cfg.autoSpamUnits && !g_inSpeedLoop && (g_snap.tickCount % 10 == 0) && g_snap.activeAllies < 120) {
        uintptr_t addrSpawn = CW3Offsets::resolveAddress(CW3Offsets::RVA_PLAYER_SPAWN);
        uintptr_t probe = 0;
        if (CW3Offsets::safeRead<uintptr_t>(addrSpawn, probe)) {
            fn_spawn_player_unit_t fnSpawn = (fn_spawn_player_unit_t)addrSpawn;
            NSInteger target = cfg.targetDeckSlot;
            int32_t slot = (target >= 1 && target <= 7) ? (int32_t)(target - 1) : (int32_t)(g_autoSpawnCursor++ % CW3Offsets::BATTLE_DECK_SLOTS);
            uintptr_t unitBase = gs + CW3Offsets::GS_OFF_BATTLE_DECK + (size_t)slot * CW3Offsets::BATTLE_DECK_STRIDE;
            int32_t defId = -1;
            if (CW3Offsets::safeRead<int32_t>(unitBase + CW3Offsets::DECK_OFF_UNIT_DEF_ID, defId) && defId >= 0 && defId <= 9999) {
                fnSpawn((void *)gs, slot + 4, 0);
            }
        }
    }

    // Auto-Cast Skills: FIXED — only in Hero/Gunner modes (33, 39, 41, 131) using real heroIdx (GS+0x24D4D0)!
    if (inBattle && cfg.autoCastSkills && isHeroGunnerMode(bMode) && !g_inSpeedLoop && (g_snap.tickCount % 25 == 0)) {
        uintptr_t addrSkill = CW3Offsets::resolveAddress(CW3Offsets::RVA_SKILL_USE);
        uintptr_t probe = 0;
        if (CW3Offsets::safeRead<uintptr_t>(addrSkill, probe)) {
            fn_use_skill_t fnSkill = (fn_use_skill_t)addrSkill;
            int32_t castIdx = (heroIdx >= 0) ? heroIdx : 0;
            fnSkill((void *)gs, castIdx, 0);
            fnSkill((void *)gs, castIdx, 1);
        }
    }

    // 2. Entity Pool Scan (600 slots x 408 bytes)
    bool needEntityScan = (cfg.damageMultiplier > 1.01f) ||
                          (cfg.hpMultiplier > 1.01f) ||
                          cfg.oneHitKill ||
                          cfg.killAura ||
                          cfg.enemyZeroAtk ||
                          cfg.enemyFreeze ||
                          cfg.deleteEnemyProj ||
                          cfg.towerGodMode ||
                          cfg.antiFreeze ||
                          cfg.alwaysElementAdvantage ||
                          cfg.alwaysUnitUlt ||
                          cfg.megaKnockback ||
                          cfg.superArmor ||
                          (cfg.moveSpeedMult > 1.01f) ||
                          (cfg.attackSpeedMult > 1.01f) ||
                          (cfg.allyVisualScale > 1.05f) ||
                          cfg.miniEnemies ||
                          (activeGoldCap > 0 && bMode == 3) ||
                          (g_snap.tickCount % 30 == 0);
    if (!needEntityScan) return;

    int32_t allies = 0, enemies = 0;
    uintptr_t poolBase = gs + CW3Offsets::GS_OFF_ENTITY_POOL;

    for (size_t i = 0; i < CW3Offsets::ENTITY_COUNT; i++) {
        uintptr_t ent = poolBase + i * CW3Offsets::ENTITY_STRIDE;
        uint8_t active = 0;
        if (!CW3Offsets::safeRead<uint8_t>(ent + CW3Offsets::ENT_OFF_ACTIVE, active) || !active) {
            g_prevEnemyHp[i] = 0;
            g_allyBaseMaxHp[i] = 0;
            g_allyAppliedMaxHp[i] = 0;
            g_allyAppliedHpMult[i] = 0.0f;
            g_allySpriteId[i] = 0;
            g_prevAllyPosX[i] = 0.0f;
            g_frozenEnemyPosX[i] = 0.0f;
            continue;
        }

        uint8_t team = 0;
        int32_t etype = 0, spriteId = 0;
        int64_t maxHp = 0, curHp = 0;
        CW3Offsets::safeRead<uint8_t>(ent + CW3Offsets::ENT_OFF_TEAM, team);
        CW3Offsets::safeRead<int32_t>(ent + CW3Offsets::ENT_OFF_TYPE, etype);
        CW3Offsets::safeRead<int32_t>(ent + CW3Offsets::ENT_OFF_SPRITE_ID, spriteId);
        CW3Offsets::safeRead<int64_t>(ent + CW3Offsets::ENT_OFF_MAX_HP, maxHp);
        CW3Offsets::safeRead<int64_t>(ent + CW3Offsets::ENT_OFF_CUR_HP, curHp);

        BOOL isAlly = (team == CW3Offsets::ENT_TEAM_ALLY) || (i == 0) || (heroIdx >= 0 && i == (size_t)heroIdx);
        if (isAlly) {
            allies++;

            // Reset cached per-slot baselines if the engine recycled the slot without dropping active to 0
            if (g_allySpriteId[i] != 0 && spriteId != 0 && g_allySpriteId[i] != spriteId) {
                g_allyBaseMaxHp[i] = 0;
                g_allyAppliedMaxHp[i] = 0;
                g_allyAppliedHpMult[i] = 0.0f;
                g_prevAllyPosX[i] = 0.0f;
            }
            if (spriteId != 0) g_allySpriteId[i] = spriteId;

            // God Mode or Ally HP Multiplier (Units + Hero/Gunner, re-applied if game recalculates maxHp)
            if (cfg.towerGodMode && maxHp > 0 && curHp < maxHp) {
                CW3Offsets::safeWrite<int64_t>(ent + CW3Offsets::ENT_OFF_CUR_HP, maxHp);
                curHp = maxHp;
            }
            if ((etype == 1 || etype == 18) && maxHp > 0) {
                float desiredMult = fmaxf(1.0f, cfg.hpMultiplier);
                if (g_allyBaseMaxHp[i] <= 0 || (desiredMult <= 1.01f && g_allyAppliedHpMult[i] <= 1.01f)) {
                    g_allyBaseMaxHp[i] = maxHp;
                    g_allyAppliedMaxHp[i] = maxHp;
                    g_allyAppliedHpMult[i] = 1.0f;
                }
                bool multChanged = fabsf(g_allyAppliedHpMult[i] - desiredMult) > 0.05f;
                bool gameResetHp = (desiredMult > 1.01f && g_allyAppliedMaxHp[i] > 0 && maxHp != g_allyAppliedMaxHp[i]);
                if (multChanged || gameResetHp) {
                    double rawMax = (double)g_allyBaseMaxHp[i] * (double)desiredMult;
                    double capMax = (double)(INT64_MAX / 2);
                    int64_t targetMax = (!isfinite(rawMax) || rawMax >= capMax) ? (INT64_MAX / 2) : (int64_t)rawMax;
                    if (targetMax > 0) {
                        double ratio = (maxHp > 0) ? ((double)curHp / (double)maxHp) : 1.0;
                        int64_t targetCur = (int64_t)(ratio * (double)targetMax);
                        if (curHp > 0 && targetCur < 1) targetCur = 1;
                        if (targetCur > targetMax) targetCur = targetMax;
                        if (CW3Offsets::safeWrite<int64_t>(ent + CW3Offsets::ENT_OFF_MAX_HP, targetMax) &&
                            CW3Offsets::safeWrite<int64_t>(ent + CW3Offsets::ENT_OFF_CUR_HP, targetCur)) {
                            g_allyAppliedMaxHp[i] = targetMax;
                            g_allyAppliedHpMult[i] = desiredMult;
                        }
                    }
                }
            }

            // Full CC Immunity (clear Burn/Poison/Stun/Slow/Freeze status on allies)
            if (cfg.antiFreeze && (etype == 1 || etype == 18 || i == 0)) {
                int32_t stType = 0, slowDeb = 0;
                if (CW3Offsets::safeRead<int32_t>(ent + CW3Offsets::ENT_OFF_STATUS_TYPE, stType) && stType != 0) {
                    CW3Offsets::safeWrite<int32_t>(ent + CW3Offsets::ENT_OFF_STATUS_TYPE, 0);
                    CW3Offsets::safeWrite<int32_t>(ent + CW3Offsets::ENT_OFF_STATUS_TIMER, 0);
                }
                if (CW3Offsets::safeRead<int32_t>(ent + CW3Offsets::ENT_OFF_SLOW_DEBUFF, slowDeb) && slowDeb == 2) {
                    CW3Offsets::safeWrite<int32_t>(ent + CW3Offsets::ENT_OFF_SLOW_DEBUFF, 0);
                }
            }

            // Universal Attribute Counter (ENT_OFF_ELEMENT low 2 digits = 7 beats all attributes)
            if (cfg.alwaysElementAdvantage && (etype == 1 || etype == 18)) {
                int32_t elem = 0;
                if (CW3Offsets::safeRead<int32_t>(ent + CW3Offsets::ENT_OFF_ELEMENT, elem) && elem >= 0 && (elem % 100) != 7) {
                    int32_t nextElem = (elem / 100) * 100 + 7;
                    CW3Offsets::safeWrite<int32_t>(ent + CW3Offsets::ENT_OFF_ELEMENT, nextElem);
                }
            }

            // Always Unit Ult (zero passive/special attack cooldown at +272)
            if (cfg.alwaysUnitUlt && etype == 1) {
                int32_t pcd = 0;
                if (CW3Offsets::safeRead<int32_t>(ent + CW3Offsets::ENT_OFF_PASSIVE_CD, pcd) && pcd > 0) {
                    CW3Offsets::safeWrite<int32_t>(ent + CW3Offsets::ENT_OFF_PASSIVE_CD, 0);
                }
            }

            // Mega Knockback (ally units + arrows + projectiles)
            if (cfg.megaKnockback && (etype == 1 || etype == 2 || etype == 3)) {
                int32_t kb = 0;
                if (CW3Offsets::safeRead<int32_t>(ent + CW3Offsets::ENT_OFF_KB_POWER, kb) && kb < 999999) {
                    CW3Offsets::safeWrite<int32_t>(ent + CW3Offsets::ENT_OFF_KB_POWER, 999999);
                }
            }

            // Super Armor / Anti-Knockback (poise = 9999999)
            if (cfg.superArmor && etype == 1) {
                int32_t poise = 0;
                if (CW3Offsets::safeRead<int32_t>(ent + CW3Offsets::ENT_OFF_KB_RESIST, poise) && poise < 9999999) {
                    CW3Offsets::safeWrite<int32_t>(ent + CW3Offsets::ENT_OFF_KB_RESIST, 9999999);
                }
            }

            // Move Speed multiplier (ally units + Hero/Gunner)
            if (cfg.moveSpeedMult > 1.01f && (etype == 1 || etype == 18)) {
                float px = 0.0f;
                if (CW3Offsets::safeRead<float>(ent + CW3Offsets::ENT_OFF_POS_X, px)) {
                    if (g_prevAllyPosX[i] != 0.0f) {
                        float dx = px - g_prevAllyPosX[i];
                        if (fabsf(dx) > 0.01f && fabsf(dx) < 5000.0f) {
                            float boostedX = px + dx * (cfg.moveSpeedMult - 1.0f);
                            if (isfinite(boostedX)) {
                                CW3Offsets::safeWrite<float>(ent + CW3Offsets::ENT_OFF_POS_X, boostedX);
                                px = boostedX;
                            }
                        }
                    }
                    g_prevAllyPosX[i] = px;
                }
            } else {
                g_prevAllyPosX[i] = 0.0f;
            }

            // TRUE Attack Speed (Unit + Hero/Gunner including run-and-shoot states):
            // sub_100161974 only advances curFrame by +1 and resets animTick=0 per render tick,
            // so bumping animTick alone caps at 1 frame/tick. Here we safely fast-forward non-hit
            // windup/recovery frames (and idle pause frames between attacks) while ALWAYS stopping
            // on every hitTrigger != 0 frame and at totalFrames - 1 so hits fire 100% with zero freezing!
            if (cfg.attackSpeedMult > 1.01f && !g_inSpeedLoop && (etype == 1 || etype == 18 || i == 0)) {
                int32_t animState = 0;
                if (CW3Offsets::safeRead<int32_t>(ent + CW3Offsets::ENT_OFF_ANIM_STATE, animState)) {
                    bool isAttackAnim = (animState == 4 || animState == 5);
                    bool isGunnerMoveOrShoot = (etype == 18 && animState >= 1 && animState <= 9);
                    bool isUnitIdlePause = (animState == 0 && etype == 1 && i > 0 && cfg.attackSpeedMult >= 1.5f);
                    if (isAttackAnim || isGunnerMoveOrShoot || isUnitIdlePause) {
                        int32_t slowDeb = 0;
                        if (CW3Offsets::safeRead<int32_t>(ent + CW3Offsets::ENT_OFF_SLOW_DEBUFF, slowDeb) && slowDeb == 2) {
                            CW3Offsets::safeWrite<int32_t>(ent + CW3Offsets::ENT_OFF_SLOW_DEBUFF, 0);
                        }
                        int32_t animStart = -1, curFrame = -1, totalFrames = 0;
                        if (CW3Offsets::safeRead<int32_t>(ent + CW3Offsets::ENT_OFF_ANIM_START, animStart) &&
                            CW3Offsets::safeRead<int32_t>(ent + CW3Offsets::ENT_OFF_CUR_FRAME, curFrame) &&
                            CW3Offsets::safeRead<int32_t>(ent + CW3Offsets::ENT_OFF_TOTAL_FRAMES, totalFrames) &&
                            animStart >= 0 && totalFrames > 1 && totalFrames < 200 &&
                            curFrame >= 0 && curFrame < totalFrames) {
                            int32_t maxSkip = (int32_t)lroundf(cfg.attackSpeedMult) - 1;
                            if (maxSkip < 0) maxSkip = 0;
                            int32_t nextFrame = curFrame;
                            for (int32_t s = 0; s < maxSkip && nextFrame < totalFrames - 1; s++) {
                                if (isAttackAnim || isGunnerMoveOrShoot) {
                                    uint64_t idx = 15ULL * (uint64_t)nextFrame + (uint64_t)animStart;
                                    if (idx >= CW3Offsets::FRAME_TABLE_MAX_INTS) break;
                                    int32_t fHit = 0;
                                    if (!CW3Offsets::safeRead<int32_t>(gs + CW3Offsets::GS_OFF_FRAME_HIT_BASE + 4ULL * idx, fHit) || fHit != 0) {
                                        break; // Stop right on the hit frame so render sets hitTrigger & update deals damage
                                    }
                                }
                                nextFrame++;
                            }
                            if (nextFrame != curFrame) {
                                CW3Offsets::safeWrite<int32_t>(ent + CW3Offsets::ENT_OFF_CUR_FRAME, nextFrame);
                            }
                            // Force current frame's duration to expire on next render (0 wait between frames)
                            CW3Offsets::safeWrite<int32_t>(ent + CW3Offsets::ENT_OFF_ANIM_TICK, 9999);
                        }
                    }
                }
            }

            // Visual Scale (Ally Giant)
            if (cfg.allyVisualScale > 1.05f && etype == 1) {
                float sx = 0.0f;
                if (CW3Offsets::safeRead<float>(ent + CW3Offsets::ENT_OFF_SCALE_X, sx) && fabsf(sx - cfg.allyVisualScale) > 0.05f) {
                    CW3Offsets::safeWrite<float>(ent + CW3Offsets::ENT_OFF_SCALE_X, cfg.allyVisualScale);
                    CW3Offsets::safeWrite<float>(ent + CW3Offsets::ENT_OFF_SCALE_Y, cfg.allyVisualScale);
                }
            }
        } else {
            enemies++;

            // Enemy Kill Gold Bounty (Mode 3, Entity+256): prevent enemy kills from overshooting server cap!
            if (activeGoldCap > 0 && bMode == 3 && etype == 1) {
                int32_t bounty = 0;
                if (CW3Offsets::safeRead<int32_t>(ent + CW3Offsets::ENT_OFF_GOLD_BOUNTY, bounty) && bounty > 0) {
                    int64_t rem = activeGoldCap - g_snap.battleGold;
                    int32_t desiredBounty = (rem > 0) ? (int32_t)(rem > 500 ? 500 : rem) : 0;
                    if (bounty != desiredBounty) {
                        CW3Offsets::safeWrite<int32_t>(ent + CW3Offsets::ENT_OFF_GOLD_BOUNTY, desiredBounty);
                    }
                }
            }

            // Delete enemy arrows / projectiles / AoE mid-air
            if (cfg.deleteEnemyProj && (etype == 2 || etype == 3 || etype == 16)) {
                CW3Offsets::safeWrite<uint8_t>(ent + CW3Offsets::ENT_OFF_ACTIVE, 0);
                continue;
            }

            // Enemy Zero Attack (1 DMG)
            if (cfg.enemyZeroAtk && (etype == 1 || etype == 2 || etype == 3)) {
                int64_t atk = 0;
                if (CW3Offsets::safeRead<int64_t>(ent + CW3Offsets::ENT_OFF_ATK, atk) && atk > 1) {
                    CW3Offsets::safeWrite<int64_t>(ent + CW3Offsets::ENT_OFF_ATK, (int64_t)1);
                }
            }

            // UPGRADED True Enemy Freeze: Native Freeze status (6 -> blocks attack in sub_10002A634!) + posX lock
            if (cfg.enemyFreeze && etype == 1) {
                int32_t stType = 0, stTmr = 0;
                CW3Offsets::safeRead<int32_t>(ent + CW3Offsets::ENT_OFF_STATUS_TYPE, stType);
                CW3Offsets::safeRead<int32_t>(ent + CW3Offsets::ENT_OFF_STATUS_TIMER, stTmr);
                if (stType != 6 || stTmr < 30) {
                    CW3Offsets::safeWrite<int32_t>(ent + CW3Offsets::ENT_OFF_STATUS_TYPE, 6);
                    CW3Offsets::safeWrite<int32_t>(ent + CW3Offsets::ENT_OFF_STATUS_TIMER, 120);
                }
                float px = 0.0f;
                if (CW3Offsets::safeRead<float>(ent + CW3Offsets::ENT_OFF_POS_X, px)) {
                    if (g_frozenEnemyPosX[i] == 0.0f) {
                        g_frozenEnemyPosX[i] = px;
                    } else if (fabsf(px - g_frozenEnemyPosX[i]) > 0.05f) {
                        CW3Offsets::safeWrite<float>(ent + CW3Offsets::ENT_OFF_POS_X, g_frozenEnemyPosX[i]);
                    }
                }
            } else {
                g_frozenEnemyPosX[i] = 0.0f;
            }

            // Mini Enemies visual scale
            if (cfg.miniEnemies && etype == 1) {
                float sx = 0.0f;
                if (CW3Offsets::safeRead<float>(ent + CW3Offsets::ENT_OFF_SCALE_X, sx) && sx > 0.45f) {
                    CW3Offsets::safeWrite<float>(ent + CW3Offsets::ENT_OFF_SCALE_X, 0.4f);
                    CW3Offsets::safeWrite<float>(ent + CW3Offsets::ENT_OFF_SCALE_Y, 0.4f);
                }
            }

            // Kill Aura, 1-Hit Kill, or Damage Multiplier
            if (cfg.killAura && etype == 1 && curHp > 0) {
                CW3Offsets::safeWrite<int64_t>(ent + CW3Offsets::ENT_OFF_CUR_HP, (int64_t)0);
                g_prevEnemyHp[i] = 0;
            } else if (cfg.oneHitKill && etype == 1 && curHp > 1) {
                CW3Offsets::safeWrite<int64_t>(ent + CW3Offsets::ENT_OFF_CUR_HP, (int64_t)1);
                g_prevEnemyHp[i] = 1;
            } else if (cfg.damageMultiplier > 1.01f && curHp > 0) {
                int64_t prev = g_prevEnemyHp[i];
                if (prev > curHp && prev <= maxHp) {
                    int64_t dmg = prev - curHp;
                    int64_t extra = (int64_t)((double)dmg * (double)(cfg.damageMultiplier - 1.0f));
                    int64_t nextHp = (curHp > extra) ? (curHp - extra) : 0;
                    CW3Offsets::safeWrite<int64_t>(ent + CW3Offsets::ENT_OFF_CUR_HP, nextHp);
                    curHp = nextHp;
                }
                g_prevEnemyHp[i] = curHp;
            }
        }
    }

    g_snap.activeAllies = allies;
    g_snap.activeEnemies = enemies;
}

#pragma mark - One-Tap Actions

- (void)instantWinBattle {
    uintptr_t gs = g_snap.gameStatePtr;
    if (!gs) return;
    uintptr_t poolBase = gs + CW3Offsets::GS_OFF_ENTITY_POOL;
    int destroyed = 0;
    for (size_t i = 1; i < CW3Offsets::ENTITY_COUNT; i++) {
        uintptr_t ent = poolBase + i * CW3Offsets::ENTITY_STRIDE;
        uint8_t active = 0, team = 0;
        int32_t etype = 0;
        if (!CW3Offsets::safeRead<uint8_t>(ent + CW3Offsets::ENT_OFF_ACTIVE, active) || !active) continue;
        CW3Offsets::safeRead<uint8_t>(ent + CW3Offsets::ENT_OFF_TEAM, team);
        CW3Offsets::safeRead<int32_t>(ent + CW3Offsets::ENT_OFF_TYPE, etype);
        if (team == CW3Offsets::ENT_TEAM_ENEMY && (etype == 4 || i == 1)) {
            CW3Offsets::safeWrite<int64_t>(ent + CW3Offsets::ENT_OFF_CUR_HP, (int64_t)0);
            destroyed++;
        }
    }
    CW3LogInfo(@"ACTION", @"Instant Win triggered (enemy towers zeroed=%d)", destroyed);
}

- (int)softenEnemyCastle {
    uintptr_t gs = g_snap.gameStatePtr;
    if (!gs) return 0;
    uintptr_t poolBase = gs + CW3Offsets::GS_OFF_ENTITY_POOL;
    int softened = 0;
    for (size_t i = 1; i < CW3Offsets::ENTITY_COUNT; i++) {
        uintptr_t ent = poolBase + i * CW3Offsets::ENTITY_STRIDE;
        uint8_t active = 0, team = 0;
        int32_t etype = 0;
        if (!CW3Offsets::safeRead<uint8_t>(ent + CW3Offsets::ENT_OFF_ACTIVE, active) || !active) continue;
        CW3Offsets::safeRead<uint8_t>(ent + CW3Offsets::ENT_OFF_TEAM, team);
        CW3Offsets::safeRead<int32_t>(ent + CW3Offsets::ENT_OFF_TYPE, etype);
        if (team != CW3Offsets::ENT_TEAM_ENEMY) continue;
        if (!(etype == 4 || i == 1)) continue;
        int64_t hp = 0;
        if (!CW3Offsets::safeRead<int64_t>(ent + CW3Offsets::ENT_OFF_CUR_HP, hp)) continue;
        if (hp <= 1) continue;
        CW3Offsets::safeWrite<int64_t>(ent + CW3Offsets::ENT_OFF_CUR_HP, (int64_t)1);
        softened++;
    }
    CW3LogInfo(@"ACTION", @"Enemy castle softened to 1 HP (n=%d)", softened);
    return softened;
}

- (void)healAllAllies {
    uintptr_t gs = g_snap.gameStatePtr;
    if (!gs) return;
    uintptr_t poolBase = gs + CW3Offsets::GS_OFF_ENTITY_POOL;
    int healed = 0;
    for (size_t i = 0; i < CW3Offsets::ENTITY_COUNT; i++) {
        uintptr_t ent = poolBase + i * CW3Offsets::ENTITY_STRIDE;
        uint8_t active = 0, team = 0;
        if (!CW3Offsets::safeRead<uint8_t>(ent + CW3Offsets::ENT_OFF_ACTIVE, active) || !active) continue;
        CW3Offsets::safeRead<uint8_t>(ent + CW3Offsets::ENT_OFF_TEAM, team);
        if (team == CW3Offsets::ENT_TEAM_ALLY || i == 0) {
            int64_t maxHp = 0;
            if (CW3Offsets::safeRead<int64_t>(ent + CW3Offsets::ENT_OFF_MAX_HP, maxHp) && maxHp > 0) {
                CW3Offsets::safeWrite<int64_t>(ent + CW3Offsets::ENT_OFF_CUR_HP, maxHp);
                CW3Offsets::safeWrite<int32_t>(ent + CW3Offsets::ENT_OFF_STATUS_TYPE, 0);
                CW3Offsets::safeWrite<int32_t>(ent + CW3Offsets::ENT_OFF_STATUS_TIMER, 0);
                healed++;
            }
        }
    }
    CW3LogInfo(@"ACTION", @"Healed all allies & tower (count=%d)", healed);
}

- (void)pushbackEnemies {
    uintptr_t gs = g_snap.gameStatePtr;
    if (!gs) return;
    uintptr_t poolBase = gs + CW3Offsets::GS_OFF_ENTITY_POOL;
    int pushed = 0;
    for (size_t i = 1; i < CW3Offsets::ENTITY_COUNT; i++) {
        uintptr_t ent = poolBase + i * CW3Offsets::ENTITY_STRIDE;
        uint8_t active = 0, team = 0;
        int32_t etype = 0;
        if (!CW3Offsets::safeRead<uint8_t>(ent + CW3Offsets::ENT_OFF_ACTIVE, active) || !active) continue;
        CW3Offsets::safeRead<uint8_t>(ent + CW3Offsets::ENT_OFF_TEAM, team);
        CW3Offsets::safeRead<int32_t>(ent + CW3Offsets::ENT_OFF_TYPE, etype);
        if (team == CW3Offsets::ENT_TEAM_ENEMY && etype == 1) {
            float px = 0.0f;
            if (CW3Offsets::safeRead<float>(ent + CW3Offsets::ENT_OFF_POS_X, px)) {
                float nextX = px + 350.0f;
                CW3Offsets::safeWrite<float>(ent + CW3Offsets::ENT_OFF_POS_X, nextX);
                g_frozenEnemyPosX[i] = nextX;
                pushed++;
            }
        }
    }
    CW3LogInfo(@"ACTION", @"Pushback Enemies triggered (pushed=%d)", pushed);
}

- (void)pullEnemiesFront {
    uintptr_t gs = g_snap.gameStatePtr;
    if (!gs) return;
    float towerX = 0.0f, worldScale = 1.0f;
    CW3Offsets::safeRead<float>(gs + CW3Offsets::GS_OFF_ENTITY_POOL + CW3Offsets::ENT_OFF_POS_X, towerX);
    CW3Offsets::safeRead<float>(gs + CW3Offsets::GS_OFF_WORLD_SCALE, worldScale);
    if (worldScale < 0.1f || worldScale > 10.0f) worldScale = 1.0f;
    float targetX = towerX + 260.0f * worldScale;

    uintptr_t poolBase = gs + CW3Offsets::GS_OFF_ENTITY_POOL;
    int pulled = 0;
    for (size_t i = 1; i < CW3Offsets::ENTITY_COUNT; i++) {
        uintptr_t ent = poolBase + i * CW3Offsets::ENTITY_STRIDE;
        uint8_t active = 0, team = 0;
        int32_t etype = 0;
        if (!CW3Offsets::safeRead<uint8_t>(ent + CW3Offsets::ENT_OFF_ACTIVE, active) || !active) continue;
        CW3Offsets::safeRead<uint8_t>(ent + CW3Offsets::ENT_OFF_TEAM, team);
        CW3Offsets::safeRead<int32_t>(ent + CW3Offsets::ENT_OFF_TYPE, etype);
        if (team == CW3Offsets::ENT_TEAM_ENEMY && etype == 1) {
            CW3Offsets::safeWrite<float>(ent + CW3Offsets::ENT_OFF_POS_X, targetX);
            g_frozenEnemyPosX[i] = targetX;
            pulled++;
        }
    }
    CW3LogInfo(@"ACTION", @"Pulled enemies to front x=%.1f (count=%d)", targetX, pulled);
}

- (void)triggerStormPreset:(NSInteger)preset {
    uintptr_t gs = g_snap.gameStatePtr;
    if (!gs) return;
    if (preset == 0) {
        // Meteor Storm (#15 Meteor Rain, #18 Giant Meteor, #19 Heavy Barrage)
        setSpecSkillActive(gs, 15, 1, 240);
        setSpecSkillActive(gs, 18, 1, 240);
        setSpecSkillActive(gs, 19, 1, 240);
        CW3LogInfo(@"ACTION", @"Triggered Meteor Storm (#15, #18, #19)");
    } else if (preset == 1) {
        // Lightning & Ice Storm (#16, #20, #24, #25)
        setSpecSkillActive(gs, 16, 1, 240);
        setSpecSkillActive(gs, 20, 1, 240);
        setSpecSkillActive(gs, 24, 1, 240);
        setSpecSkillActive(gs, 25, 1, 240);
        CW3LogInfo(@"ACTION", @"Triggered Lightning & Ice Storm (#16, #20, #24, #25)");
    } else {
        // Apocalypse: ALL 12 player special storms simultaneously (#15..#26)!
        for (size_t idx = 15; idx <= 26; idx++) {
            setSpecSkillActive(gs, idx, 1, 240);
        }
        CW3LogInfo(@"ACTION", @"Triggered APOCALYPSE (ALL 12 storms #15..#26)");
    }
}

- (void)resetCameraZoom {
    CW3Config *cfg = [CW3Config shared];
    cfg.cameraZoom = 1.0f;
    [cfg save];
    if (g_snap.gameStatePtr && g_savedWorldScale > 0.1f) {
        CW3Offsets::safeWrite<float>(g_snap.gameStatePtr + CW3Offsets::GS_OFF_WORLD_SCALE, g_savedWorldScale);
        g_savedWorldScale = 0.0f;
    }
    CW3LogInfo(@"ACTION", @"Camera Zoom reset to 1.0x");
}

- (void)restoreOriginalDeckIfNeeded {
    uintptr_t gs = g_snap.gameStatePtr;
    if (!gs || !g_deckBackupValid) return;
    for (size_t slot = 0; slot < CW3Offsets::BATTLE_DECK_SLOTS; slot++) {
        if (g_savedDeckDefIds[slot] >= 0) {
            uintptr_t unitBase = gs + CW3Offsets::GS_OFF_BATTLE_DECK + slot * CW3Offsets::BATTLE_DECK_STRIDE;
            CW3Offsets::safeWrite<int32_t>(unitBase + CW3Offsets::DECK_OFF_UNIT_DEF_ID, g_savedDeckDefIds[slot]);
        }
    }
    g_snap.current7StarDefId = -1;
}

- (void)step7StarUnit:(NSInteger)delta {
    uintptr_t gs = g_snap.gameStatePtr;
    if (gs && !g_sevenStarScanned) {
        scanSevenStarUnitsIfNeeded(gs);
    }
    CW3Config *cfg = [CW3Config shared];
    if (g_sevenStarCount > 0) {
        NSInteger next = (cfg.sevenStarIndex + delta) % g_sevenStarCount;
        if (next < 0) next += g_sevenStarCount;
        cfg.sevenStarIndex = next;
        g_snap.current7StarDefId = g_sevenStarDefIds[next];
    } else {
        cfg.sevenStarIndex = MAX(0, cfg.sevenStarIndex + delta);
    }
    [cfg save];
    if (gs && cfg.swap7StarUnit) {
        applyBattleDeckBuffs(gs, cfg);
    }
}

- (NSString *)injectBattleGold:(int64_t)amount {
    uintptr_t gs = g_snap.gameStatePtr;
    if (!gs || amount < 0) return @"Chưa vào trận (GameState=null)";
    int32_t bMode = g_snap.battleMode;
    if (!isBattleGoldSupportedMode(bMode)) {
        CW3LogWarn(@"GOLD", @"Blocked battleGold inject in mode=%d (only Adventure/Defense)", bMode);
        return [NSString stringWithFormat:@"%@ không dùng vàng trận (chỉ Thám Hiểm / Phòng Thủ Căn Cứ)!", CW3ModeDisplayName(bMode)];
    }
    int64_t curGold = 0;
    if (!readBattleGoldSafe(gs, bMode, curGold)) {
        CW3LogWarn(@"GOLD", @"Cannot inject battle gold in mode=%d (not in battle / salt uninitialized)", bMode);
        return [NSString stringWithFormat:@"%@ chưa sẵn sàng vàng trận (Trong trận=%@)", CW3ModeDisplayName(bMode), g_snap.inBattle ? @"CÓ" : @"KHÔNG"];
    }
    if (writeBattleGoldSafe(gs, bMode, amount)) {
        g_lastBattleGold = g_snap.battleGold;
        CW3LogInfo(@"GOLD", @"Injected battle gold (mode=%d): %lld -> %lld", bMode, (long long)curGold, (long long)g_snap.battleGold);
        return [NSString stringWithFormat:@"Đã bơm vàng (%@): %lld → %lld", CW3ModeShortName(bMode), (long long)curGold, (long long)g_snap.battleGold];
    }
    return @"Lỗi ghi vàng trận";
}

- (NSString *)injectBattleDropsNow {
    uintptr_t gs = g_snap.gameStatePtr;
    if (!gs) return @"Chưa vào trận (GameState=null)";
    CW3Config *cfg = [CW3Config shared];
    applyBattleDropBoosts(gs, cfg, g_snap.battleMode, true);
    CW3LogInfo(@"BEST", @"Injected battle drop slots (mode=%d): [%d, %d, %d, %d, %d]",
               g_snap.battleMode,
               g_snap.battleDrops[0], g_snap.battleDrops[1], g_snap.battleDrops[2],
               g_snap.battleDrops[3], g_snap.battleDrops[4]);
    return [NSString stringWithFormat:@"Đã bơm vật phẩm (%@): [%d, %d, %d, %d, %d]",
            CW3ModeShortName(g_snap.battleMode),
            g_snap.battleDrops[0], g_snap.battleDrops[1], g_snap.battleDrops[2],
            g_snap.battleDrops[3], g_snap.battleDrops[4]];
}

- (CW3RuntimeSnapshot)snapshot {
    return g_snap;
}

#pragma mark - DeepSeek Mod (DS3) bridge

- (BOOL)ds3SetAdventureGoldTotal:(int64_t)total {
    uintptr_t gs = g_snap.gameStatePtr;
    if (!gs || total < 0) return NO;
    int32_t bMode = g_snap.battleMode;
    if (!isAdventureMapMode(bMode)) return NO;
    return writeBattleGoldSafe(gs, bMode, total);
}

- (BOOL)ds3PinPlaytimeFrames:(int32_t)frames {
    uintptr_t gs = g_snap.gameStatePtr;
    if (!gs || frames < 0) return NO;
    int32_t cur = 0;
    if (!CW3Offsets::safeRead<int32_t>(gs + CW3Offsets::GS_OFF_PLAYTIME_FRAMES, cur)) return NO;
    if (cur >= frames) return YES; // playtime only ever grows; never shrink what the server already expects
    return CW3Offsets::safeWrite<int32_t>(gs + CW3Offsets::GS_OFF_PLAYTIME_FRAMES, frames);
}

- (BOOL)ds3SetDropSlot:(NSInteger)slot amount:(NSInteger)amt {
    uintptr_t gs = g_snap.gameStatePtr;
    if (!gs || slot < 0 || slot >= (NSInteger)CW3Offsets::BATTLE_DROP_SLOTS) return NO;
    int64_t v = (slot == 0) ? (int64_t)amt * 100LL : (int64_t)amt;
    if (v < 0) v = 0;
    if (v > 2147483647LL) v = 2147483647LL;
    uintptr_t addr = gs + CW3Offsets::GS_OFF_BATTLE_DROPS_BASE + (size_t)slot * CW3Offsets::BATTLE_DROP_STRIDE;
    BOOL ok = writeEncryptedIntSet48(addr, (int32_t)v);
    if (ok) g_snap.battleDrops[slot] = (int32_t)v;
    return ok;
}

- (int64_t)ds3ReadAdventureBonus {
    uintptr_t gs = g_snap.gameStatePtr;
    if (!gs) return -1;
    int32_t bonus = 0;
    if (!readEncryptedIntAt(gs + CW3Offsets::GS_OFF_ADV_BONUS_GOLD, 16, bonus)) return -1;
    return (int64_t)bonus;
}

- (int64_t)ds3ReadAdventureEarned {
    uintptr_t gs = g_snap.gameStatePtr;
    if (!gs) return -1;
    int32_t earned = 0;
    if (!readEncryptedIntAt(gs + CW3Offsets::GS_OFF_ADV_EARNED_GOLD, 16, earned)) return -1;
    return (int64_t)earned;
}

- (BOOL)ds3SetScoreTarget:(int64_t)value {
    uintptr_t gs = g_snap.gameStatePtr;
    if (!gs || value < 0) return NO;
    int32_t bMode = g_snap.battleMode;
    if (!isScoreCandidateMode(bMode)) return NO;

    int64_t safeInt32 = (value > 2147483647LL) ? 2147483647LL : value;
    int64_t saltTarget = (bMode == 23) ? value : safeInt32;
    BOOL ok = NO, changed = NO;

    int64_t curSalt = 0;
    if (readBattleGoldSafe(gs, bMode, curSalt)) {
        ok = YES;
        if (curSalt != saltTarget && writeBattleGoldSafe(gs, bMode, saltTarget)) changed = YES;
    }
    if (bMode == 23) {
        int64_t curEnc = 0;
        if (readEncryptedInt64At(gs + CW3Offsets::GS_OFF_MODE23_SCORE, 16, curEnc)) {
            ok = YES;
            if (curEnc != safeInt32 &&
                writeEncryptedInt64Set24(gs + CW3Offsets::GS_OFF_MODE23_SCORE, safeInt32)) changed = YES;
        }
        int64_t curAttk = 0;
        if (CW3Offsets::safeRead<int64_t>(gs + CW3Offsets::GS_OFF_SIEGE_ATTKSCORE, curAttk)) {
            ok = YES;
            if (curAttk != value &&
                CW3Offsets::safeWrite<int64_t>(gs + CW3Offsets::GS_OFF_SIEGE_ATTKSCORE, value)) changed = YES;
        }
    }
    if (bMode == 39 || bMode == 41) {
        int32_t disp = 0;
        if (CW3Offsets::safeRead<int32_t>(gs + CW3Offsets::GS_OFF_MODE39_SCORE_DISP, disp) &&
            disp != (int32_t)safeInt32 &&
            CW3Offsets::safeWrite<int32_t>(gs + CW3Offsets::GS_OFF_MODE39_SCORE_DISP, (int32_t)safeInt32)) {
            changed = YES;
        }
    }
    if (ok) {
        g_snap.battleScore = saltTarget;
        if (changed) CW3LogInfo(@"DS3", @"score target %lld applied (mode=%d)", (long long)value, bMode);
    }
    return ok;
}

- (BOOL)ds3SetRaidScoreExisting:(int32_t)existing acquired:(int32_t)acquired current:(int32_t)current {
    uintptr_t gs = g_snap.gameStatePtr;
    if (!gs) return NO;
    if (existing < 0) existing = 0;
    if (acquired < 0) acquired = 0;
    if (current < 0) current = 0;
    const size_t offs[3] = {
        CW3Offsets::GS_OFF_RAID_SCORE_EXIST,
        CW3Offsets::GS_OFF_RAID_SCORE_ACQ,
        CW3Offsets::GS_OFF_RAID_SCORE_CUR
    };
    const int32_t vals[3] = { existing, acquired, current };
    int wrote = 0;
    BOOL changed = NO;
    for (int i = 0; i < 3; i++) {
        int32_t cur = 0;
        if (!CW3Offsets::safeRead<int32_t>(gs + offs[i], cur)) continue;
        if (cur == vals[i]) { wrote++; continue; }
        if (CW3Offsets::safeWrite<int32_t>(gs + offs[i], vals[i])) {
            wrote++;
            changed = YES;
        }
    }
    if (wrote > 0 && g_snap.battleMode == 22) g_snap.battleScore = current;
    if (changed) CW3LogInfo(@"DS3", @"raid score exist=%d acq=%d cur=%d", existing, acquired, current);
    return (wrote > 0);
}

- (BOOL)ds3SetTeamBattleScoreExisting:(int32_t)existing acquired:(int32_t)acquired current:(int32_t)current {
    uintptr_t gs = g_snap.gameStatePtr;
    if (!gs) return NO;
    if (existing < 0) existing = 0;
    if (acquired < 0) acquired = 0;
    if (current < 0) current = 0;
    const size_t offs[3] = {
        CW3Offsets::GS_OFF_TEAM_SCORE_EXIST,
        CW3Offsets::GS_OFF_TEAM_SCORE_ACQ,
        CW3Offsets::GS_OFF_TEAM_SCORE_CUR
    };
    const int32_t vals[3] = { existing, acquired, current };
    int wrote = 0;
    BOOL changed = NO;
    for (int i = 0; i < 3; i++) {
        int32_t cur = 0;
        if (!CW3Offsets::safeRead<int32_t>(gs + offs[i], cur)) continue;
        if (cur == vals[i]) { wrote++; continue; }
        if (CW3Offsets::safeWrite<int32_t>(gs + offs[i], vals[i])) {
            wrote++;
            changed = YES;
        }
    }
    if (wrote > 0 && g_snap.battleMode == 24) g_snap.battleScore = current;
    if (changed) CW3LogInfo(@"DS3", @"team battle score exist=%d acq=%d cur=%d", existing, acquired, current);
    return (wrote > 0);
}

- (BOOL)ds3SetGunnerScore:(int64_t)value {
    uintptr_t gs = g_snap.gameStatePtr;
    if (!gs || value < 0) return NO;
    int64_t safeInt32 = (value > 2147483647LL) ? 2147483647LL : value;
    int32_t bMode = g_snap.battleMode;
    BOOL ok = NO, changed = NO;
    if (bMode == 39 || bMode == 41) {
        int64_t curSalt = 0;
        if (readBattleGoldSafe(gs, bMode, curSalt)) {
            ok = YES;
            if (curSalt != safeInt32 && writeBattleGoldSafe(gs, bMode, safeInt32)) changed = YES;
        }
        int32_t disp = 0;
        if (CW3Offsets::safeRead<int32_t>(gs + CW3Offsets::GS_OFF_MODE39_SCORE_DISP, disp)) {
            ok = YES;
            if (disp != (int32_t)safeInt32 &&
                CW3Offsets::safeWrite<int32_t>(gs + CW3Offsets::GS_OFF_MODE39_SCORE_DISP, (int32_t)safeInt32)) changed = YES;
        }
    } else if (bMode == 33) {
        int32_t cur = 0;
        if (CW3Offsets::safeRead<int32_t>(gs + CW3Offsets::GS_OFF_GUNNER_KILLS, cur)) {
            ok = YES;
            if (cur != (int32_t)safeInt32 &&
                CW3Offsets::safeWrite<int32_t>(gs + CW3Offsets::GS_OFF_GUNNER_KILLS, (int32_t)safeInt32)) changed = YES;
        }
    } else {
        return NO;
    }
    if (ok) {
        g_snap.battleScore = safeInt32;
        if (changed) CW3LogInfo(@"DS3", @"gunner score %lld applied (mode=%d)", (long long)safeInt32, bMode);
    }
    return ok;
}

- (BOOL)ds3SetGunnerKills:(int32_t)kills {
    uintptr_t gs = g_snap.gameStatePtr;
    if (!gs || kills < 0) return NO;
    if (g_snap.battleMode != 33) return NO;
    return CW3Offsets::safeWrite<int32_t>(gs + CW3Offsets::GS_OFF_GUNNER_KILLS, kills);
}

- (BOOL)ds3SetGunnerResultP0:(int32_t)value {
    uintptr_t gs = g_snap.gameStatePtr;
    if (!gs || value < 0 || g_snap.battleMode != 33) return NO;
    uintptr_t addr = gs + CW3Offsets::GS_OFF_GUNNER_RESULT_P0;
    int32_t cur = 0;
    if (!CW3Offsets::safeRead<int32_t>(addr, cur)) return NO;
    if (cur == value) return YES;
    if (!CW3Offsets::safeWrite<int32_t>(addr, value)) return NO;
    CW3LogInfo(@"DS3", @"gunner result p0 %d -> %d (mode33 cmd278)", cur, value);
    return YES;
}

- (BOOL)ds3SetGunnerResultP2:(int32_t)value {
    uintptr_t gs = g_snap.gameStatePtr;
    if (!gs || value < 0 || g_snap.battleMode != 33) return NO;
    uintptr_t addr = gs + CW3Offsets::GS_OFF_GUNNER_RESULT_P2;
    int32_t cur = 0;
    if (!CW3Offsets::safeRead<int32_t>(addr, cur)) return NO;
    if (cur == value) return YES;
    if (!CW3Offsets::safeWrite<int32_t>(addr, value)) return NO;
    CW3LogInfo(@"DS3", @"gunner result p2 %d -> %d (mode33 cmd278)", cur, value);
    return YES;
}

- (BOOL)ds3SetTowerFloor:(int32_t)floor {
    uintptr_t gs = g_snap.gameStatePtr;
    if (!gs || floor < 0) return NO;
    if (g_snap.battleMode != 132 && g_snap.battleMode != 131) return NO;
    int32_t cur = -1;
    if (CW3Offsets::safeRead<int32_t>(gs + CW3Offsets::GS_OFF_TOWER_FLOOR, cur) && cur == floor) return YES;
    BOOL ok = CW3Offsets::safeWrite<int32_t>(gs + CW3Offsets::GS_OFF_TOWER_FLOOR, floor);
    if (ok) CW3LogInfo(@"DS3", @"tower floor -> %d (mode=%d)", floor, g_snap.battleMode);
    return ok;
}

- (BOOL)ds3SetPlainWindowSlot:(NSInteger)idx value:(int32_t)value {
    uintptr_t gs = g_snap.gameStatePtr;
    if (!gs) return NO;
    if (g_snap.battleMode != 3) return NO;
    size_t off = 0;
    if (idx == 6) off = CW3Offsets::GS_OFF_CMD108_P4;
    else if (idx == 9) off = CW3Offsets::GS_OFF_CMD108_P9;
    else return NO;
    return CW3Offsets::safeWrite<int32_t>(gs + off, value);
}

- (BOOL)ds3ReadRaidRecord:(int64_t *)seq idx:(int32_t *)idxOut {
    uintptr_t gs = g_snap.gameStatePtr;
    if (!gs) return NO;
    int32_t idx = -1;
    if (!CW3Offsets::safeRead<int32_t>(gs + CW3Offsets::GS_OFF_RAID_INDEX, idx)) return NO;
    if (idx < 0 || idx > 63) return NO;
    uintptr_t rec = gs + CW3Offsets::GS_OFF_RAID_RECORD + (size_t)idx * CW3Offsets::RAID_RECORD_STRIDE;
    int64_t seqVal = 0;
    if (!CW3Offsets::safeRead<int64_t>(rec + CW3Offsets::RAID_RECORD_OFF_STG_SEQ, seqVal)) return NO;
    if (seq) *seq = seqVal;
    if (idxOut) *idxOut = idx;
    return YES;
}

- (BOOL)ds3SetRaidStgSeq:(int64_t)seq {
    uintptr_t gs = g_snap.gameStatePtr;
    if (!gs || seq < 0 || seq > 2147483647LL) return NO;
    int32_t idx = -1;
    if (!CW3Offsets::safeRead<int32_t>(gs + CW3Offsets::GS_OFF_RAID_INDEX, idx)) return NO;
    if (idx < 0 || idx > 63) return NO;
    uintptr_t rec = gs + CW3Offsets::GS_OFF_RAID_RECORD + (size_t)idx * CW3Offsets::RAID_RECORD_STRIDE;
    // cmd 222 builders load only the low 32 bits and sign-extend; write exactly that field.
    BOOL ok = CW3Offsets::safeWrite<int32_t>(rec + CW3Offsets::RAID_RECORD_OFF_STG_SEQ, (int32_t)seq);
    if (ok) CW3LogInfo(@"DS3", @"raid[%d].stg_seq -> %d", idx, (int32_t)seq);
    return ok;
}

#pragma mark - Deep exploit wave (2026-12-17)

- (BOOL)ds3SetAdventureStage:(int32_t)stage {
    uintptr_t gs = g_snap.gameStatePtr;
    if (!gs || stage < 0) return NO;
    if (g_snap.battleMode != 3) return NO;
    int32_t chap = stage / 10, num = stage % 10;
    BOOL okA = writeEncryptedIntSet24(gs + CW3Offsets::GS_OFF_ADV_STAGE_CHAP, chap);
    BOOL okB = writeEncryptedIntSet24(gs + CW3Offsets::GS_OFF_ADV_STAGE_NUM, num);
    return okA && okB;
}

- (BOOL)ds3SetAdventureExpectedStage:(int32_t)inputStage {
    uintptr_t gs = g_snap.gameStatePtr;
    if (!gs || inputStage < 1 || g_snap.battleMode != 3) return NO;
    int32_t expected = inputStage - 1;
    BOOL ok = YES;
    for (int i = 0; i < 3; i++) {
        ok = writeEncryptedIntSet24(gs + CW3Offsets::GS_OFF_ADV_EXPECT_BASE
                                    + (size_t)i * CW3Offsets::GS_OFF_ADV_EXPECT_STRIDE, expected) && ok;
    }
    return ok;
}

- (BOOL)ds3SetAdventureWindowSlot:(NSInteger)slot value:(int32_t)value {
    uintptr_t gs = g_snap.gameStatePtr;
    if (!gs || g_snap.battleMode != 3) return NO;
    switch (slot) {
        case 4: return CW3Offsets::safeWrite<uint8_t>(gs + CW3Offsets::GS_OFF_ADV_WIN_SLOT4, (uint8_t)(value & 1));
        case 5: return CW3Offsets::safeWrite<uint8_t>(gs + CW3Offsets::GS_OFF_ADV_WIN_SLOT5, (uint8_t)(value & 1));
        case 7: return CW3Offsets::safeWrite<int32_t>(gs + CW3Offsets::GS_OFF_ADV_WIN_SLOT7, value);
        case 8: return CW3Offsets::safeWrite<int32_t>(gs + CW3Offsets::GS_OFF_ADV_WIN_SLOT8, value);
        default: return NO;
    }
}

- (BOOL)ds3TamperRaidRecordStage:(int32_t)stage level:(int32_t)level limit:(int32_t)limit {
    uintptr_t gs = g_snap.gameStatePtr;
    if (!gs || g_snap.battleMode != 104) return NO;
    int32_t idx = -1;
    if (!CW3Offsets::safeRead<int32_t>(gs + CW3Offsets::GS_OFF_RAID_INDEX, idx)) return NO;
    if (idx < 0 || idx > 63) return NO;
    uintptr_t rec = gs + CW3Offsets::GS_OFF_RAID_RECORD + (size_t)idx * CW3Offsets::RAID_RECORD_STRIDE;
    if (!CW3Offsets::safeWrite<int32_t>(rec + CW3Offsets::RAID_RECORD_OFF_STAGE, stage)) return NO;
    if (!CW3Offsets::safeWrite<int32_t>(rec + CW3Offsets::RAID_RECORD_OFF_LEVEL, level)) return NO;
    if (!CW3Offsets::safeWrite<int32_t>(rec + CW3Offsets::RAID_RECORD_OFF_LIMIT, limit)) return NO;
    // Inbound gate: rec+0xE4 == sub_100036B14(gs, stage+level+limitime)
    uintptr_t fnAddr = CW3Offsets::resolveAddress(CW3Offsets::RVA_CHECKSUM);
    uintptr_t probe = 0;
    if (!CW3Offsets::safeRead<uintptr_t>(fnAddr, probe)) return NO;
    typedef int32_t (*ds3ChecksumFn)(void *, int64_t);
    int32_t sum = stage + level + limit;
    int32_t chk = ((ds3ChecksumFn)fnAddr)((void *)gs, (int64_t)sum);
    return CW3Offsets::safeWrite<int32_t>(rec + CW3Offsets::RAID_RECORD_OFF_CHKSUM, chk);
}

- (BOOL)ds3SetTeamFields:(int32_t)a b:(int32_t)b {
    uintptr_t gs = g_snap.gameStatePtr;
    if (!gs || g_snap.battleMode != 106) return NO;
    BOOL okA = CW3Offsets::safeWrite<int32_t>(gs + CW3Offsets::GS_OFF_TEAM_FIELD_A, a);
    BOOL okB = CW3Offsets::safeWrite<int32_t>(gs + CW3Offsets::GS_OFF_TEAM_FIELD_B, b);
    return okA && okB;
}

- (int)ds3UnlockAllStars {
    uintptr_t gs = g_snap.gameStatePtr;
    if (!gs) return 0;
    int n = 0;
    for (int t = 0; t < 3; t++) {
        for (int ch = 0; ch < 20; ch++) {
            for (int st = 0; st < 10; st++) {
                uintptr_t addr = gs + CW3Offsets::GS_OFF_STAR_GRID
                    + (size_t)t * CW3Offsets::STAR_GRID_TYPE_STRIDE
                    + (size_t)ch * CW3Offsets::STAR_GRID_CHAP_STRIDE + (size_t)st * 4;
                int32_t cur = 0;
                if (CW3Offsets::safeRead<int32_t>(addr, cur) && cur < 3) {
                    if (CW3Offsets::safeWrite<int32_t>(addr, 3)) n++;
                }
            }
        }
    }
    return n;
}

- (int)ds3PinWalletGold:(int32_t)gold green:(int32_t)green purple:(int32_t)purple {
    uintptr_t gs = g_snap.gameStatePtr;
    if (!gs) return 0;
    const size_t offs[3] = {
        CW3Offsets::GS_OFF_WALLET_GOLD,
        CW3Offsets::GS_OFF_WALLET_GREEN,
        CW3Offsets::GS_OFF_WALLET_PURPLE
    };
    const int32_t targets[3] = { gold, green, purple };
    int n = 0;
    for (int i = 0; i < 3; i++) {
        if (targets[i] < 0) continue;
        uintptr_t addr = gs + offs[i];
        int32_t cur = 0;
        if (!readEncryptedIntAt(addr, 40, cur) || cur == targets[i]) continue;
        if (writeEncryptedIntSet48(addr, targets[i])) n++;
    }
    return n;
}

- (BOOL)ds3ReadWalletGold:(int32_t *)gold green:(int32_t *)green purple:(int32_t *)purple {
    uintptr_t gs = g_snap.gameStatePtr;
    if (!gs) return NO;
    int32_t g = 0, gr = 0, p = 0;
    if (!readEncryptedIntAt(gs + CW3Offsets::GS_OFF_WALLET_GOLD, 40, g)) return NO;
    if (!readEncryptedIntAt(gs + CW3Offsets::GS_OFF_WALLET_GREEN, 40, gr)) return NO;
    if (!readEncryptedIntAt(gs + CW3Offsets::GS_OFF_WALLET_PURPLE, 40, p)) return NO;
    if (gold) *gold = g;
    if (green) *green = gr;
    if (purple) *purple = p;
    return YES;
}

- (BOOL)ds3ReadPaidWalletMoney:(int32_t *)paidMoney crystal:(int32_t *)paidCrystal {
    uintptr_t gs = g_snap.gameStatePtr;
    if (!gs) return NO;
    int32_t pm = 0, pc = 0;
    if (!readEncryptedIntAt(gs + CW3Offsets::GS_OFF_WALLET_PMONEY, 40, pm)) return NO;
    if (!readEncryptedIntAt(gs + CW3Offsets::GS_OFF_WALLET_PCRYSTAL, 40, pc)) return NO;
    if (paidMoney) *paidMoney = pm;
    if (paidCrystal) *paidCrystal = pc;
    return YES;
}

- (BOOL)ds3PinHeartCount:(int32_t)hearts {
    uintptr_t gs = g_snap.gameStatePtr;
    if (!gs || hearts < 0) return NO;
    int32_t cur = 0;
    if (!readEncryptedIntAt(gs + CW3Offsets::GS_OFF_WALLET_HEART, 40, cur)) return NO;
    if (cur == hearts) return YES;
    return writeEncryptedIntSet48(gs + CW3Offsets::GS_OFF_WALLET_HEART, hearts);
}

- (BOOL)ds3ReadHeartCount:(int32_t *)hearts {
    uintptr_t gs = g_snap.gameStatePtr;
    if (!gs) return NO;
    int32_t h = 0;
    if (!readEncryptedIntAt(gs + CW3Offsets::GS_OFF_WALLET_HEART, 40, h)) return NO;
    if (hearts) *hearts = h;
    return YES;
}

- (int)ds3PinDailyPoints:(int32_t)points {
    uintptr_t gs = g_snap.gameStatePtr;
    if (!gs || points < 0) return 0;
    const size_t pointOffs[3] = {
        CW3Offsets::GS_OFF_DAILY_EASY_POINT,
        CW3Offsets::GS_OFF_DAILY_NORMAL_POINT,
        CW3Offsets::GS_OFF_DAILY_HARD_POINT
    };
    const size_t maxOffs[3] = {
        CW3Offsets::GS_OFF_DAILY_EASY_MAX,
        CW3Offsets::GS_OFF_DAILY_NORMAL_MAX,
        CW3Offsets::GS_OFF_DAILY_HARD_MAX
    };
    const size_t extraOffs[2] = {
        CW3Offsets::GS_OFF_QUEST_POINT,
        CW3Offsets::GS_OFF_CHALLENGE_POINT
    };
    int n = 0;
    for (int i = 0; i < 3; i++) {
        int32_t cur = 0;
        if (CW3Offsets::safeRead<int32_t>(gs + pointOffs[i], cur) && cur != points &&
            CW3Offsets::safeWrite<int32_t>(gs + pointOffs[i], points)) n++;
        // Keep the UI ratio (point / target) coherent after the pin.
        if (CW3Offsets::safeRead<int32_t>(gs + maxOffs[i], cur) && cur < points &&
            CW3Offsets::safeWrite<int32_t>(gs + maxOffs[i], points)) n++;
    }
    for (int i = 0; i < 2; i++) {
        int32_t cur = 0;
        if (CW3Offsets::safeRead<int32_t>(gs + extraOffs[i], cur) && cur != points &&
            CW3Offsets::safeWrite<int32_t>(gs + extraOffs[i], points)) n++;
    }
    return n;
}

- (BOOL)ds3ReadDailyPointsEasy:(int32_t *)easy normal:(int32_t *)normal hard:(int32_t *)hard
                         quest:(int32_t *)quest challenge:(int32_t *)challenge {
    uintptr_t gs = g_snap.gameStatePtr;
    if (!gs) return NO;
    int32_t e = 0, n = 0, h = 0, q = 0, c = 0;
    if (!CW3Offsets::safeRead<int32_t>(gs + CW3Offsets::GS_OFF_DAILY_EASY_POINT, e)) return NO;
    if (!CW3Offsets::safeRead<int32_t>(gs + CW3Offsets::GS_OFF_DAILY_NORMAL_POINT, n)) return NO;
    if (!CW3Offsets::safeRead<int32_t>(gs + CW3Offsets::GS_OFF_DAILY_HARD_POINT, h)) return NO;
    if (!CW3Offsets::safeRead<int32_t>(gs + CW3Offsets::GS_OFF_QUEST_POINT, q)) return NO;
    if (!CW3Offsets::safeRead<int32_t>(gs + CW3Offsets::GS_OFF_CHALLENGE_POINT, c)) return NO;
    if (easy) *easy = e;
    if (normal) *normal = n;
    if (hard) *hard = h;
    if (quest) *quest = q;
    if (challenge) *challenge = c;
    return YES;
}

- (BOOL)ds3SetRaidStep:(int32_t)step {
    uintptr_t gs = g_snap.gameStatePtr;
    if (!gs || step < 0 || g_snap.battleMode != 104) return NO;
    uintptr_t addr = gs + CW3Offsets::GS_OFF_RAID_STEP;
    int32_t cur = 0;
    if (!CW3Offsets::safeRead<int32_t>(addr, cur)) return NO;
    if (cur == step) { g_snap.battleScore = step; return YES; }
    if (!CW3Offsets::safeWrite<int32_t>(addr, step)) return NO;
    g_snap.battleScore = step;
    CW3LogInfo(@"DS3", @"raid curstep %d -> %d (mode=104)", cur, step);
    return YES;
}

- (BOOL)ds3SetMode23Wave:(int32_t)value {
    uintptr_t gs = g_snap.gameStatePtr;
    if (!gs || value < 0 || g_snap.battleMode != 23) return NO;
    uintptr_t addr = gs + CW3Offsets::GS_OFF_MODE23_WAVE;
    int32_t cur = 0;
    if (!CW3Offsets::safeRead<int32_t>(addr, cur)) return NO;
    if (cur == value) return YES;
    if (!CW3Offsets::safeWrite<int32_t>(addr, value)) return NO;
    CW3LogInfo(@"DS3", @"mode23 wave %d -> %d (cmd102 p5)", cur, value);
    return YES;
}

- (BOOL)ds3SetToken160Source:(int32_t)value {
    uintptr_t gs = g_snap.gameStatePtr;
    int32_t m = g_snap.battleMode;
    if (!gs || value < 0 || !(m == 22 || m == 23 || m == 24 || m == 68)) return NO;
    uintptr_t addr = gs + CW3Offsets::GS_OFF_CMD122_TOKEN160;
    int32_t cur = 0;
    if (!readEncryptedIntAt(addr, 16, cur)) return NO;
    if (cur == value) return YES;
    if (!writeEncryptedIntSet24(addr, value)) return NO;
    CW3LogInfo(@"DS3", @"token160 %d -> %d (cmd122 p5=%d, mode=%d)", cur, value, 2 * value + 0x643E, m);
    return YES;
}

- (BOOL)ds3SetToken170Source:(int32_t)value {
    uintptr_t gs = g_snap.gameStatePtr;
    int32_t m = g_snap.battleMode;
    if (!gs || value < 0 || !(m == 22 || m == 23 || m == 24 || m == 68)) return NO;
    uintptr_t addr = gs + CW3Offsets::GS_OFF_CMD122_TOKEN170;
    int32_t cur = 0;
    if (!readEncryptedIntAt(addr, 16, cur)) return NO;
    if (cur == value) return YES;
    if (!writeEncryptedIntSet24(addr, value)) return NO;
    CW3LogInfo(@"DS3", @"token170 %d -> %d (cmd122 p6=%d, mode23 p9=%d, mode=%d)",
               cur, value, 2 * value + 0x590, 2 * value + 42, m);
    return YES;
}

- (BOOL)ds3SetMode39Field:(int32_t)value {
    uintptr_t gs = g_snap.gameStatePtr;
    if (!gs || value < 0 || g_snap.battleMode != 39) return NO;
    uintptr_t addr = gs + CW3Offsets::GS_OFF_MODE39_FIELD;
    int32_t cur = 0;
    if (!CW3Offsets::safeRead<int32_t>(addr, cur)) return NO;
    if (cur == value) return YES;
    if (!CW3Offsets::safeWrite<int32_t>(addr, value)) return NO;
    CW3LogInfo(@"DS3", @"mode39 field %d -> %d (cmd274 p2)", cur, value);
    return YES;
}

- (BOOL)ds3SetMode41FieldA:(int32_t)value {
    uintptr_t gs = g_snap.gameStatePtr;
    if (!gs || value < 0 || g_snap.battleMode != 41) return NO;
    uintptr_t addr = gs + CW3Offsets::GS_OFF_MODE41_FIELD_A;
    int32_t cur = 0;
    if (!CW3Offsets::safeRead<int32_t>(addr, cur)) return NO;
    if (cur == value) return YES;
    if (!CW3Offsets::safeWrite<int32_t>(addr, value)) return NO;
    CW3LogInfo(@"DS3", @"mode41 fieldA %d -> %d (cmd274 p0)", cur, value);
    return YES;
}

- (BOOL)ds3SetMode41FieldB:(int32_t)value {
    uintptr_t gs = g_snap.gameStatePtr;
    if (!gs || value < 0 || g_snap.battleMode != 41) return NO;
    uintptr_t addr = gs + CW3Offsets::GS_OFF_MODE41_FIELD_B;
    int32_t cur = 0;
    if (!CW3Offsets::safeRead<int32_t>(addr, cur)) return NO;
    if (cur == value) return YES;
    if (!CW3Offsets::safeWrite<int32_t>(addr, value)) return NO;
    CW3LogInfo(@"DS3", @"mode41 fieldB %d -> %d (cmd274 p2)", cur, value);
    return YES;
}

@end
