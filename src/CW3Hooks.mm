#import "CW3Hooks.h"
#import "CW3Offsets.h"
#import "CW3Config.h"
#import "CW3Logger.h"
#import <objc/runtime.h>
#include <math.h>
#include <string.h>

typedef void *(*fn_state_mgr_update_t)(void *stateMgr, float dt);
typedef void *(*fn_send_net_cmd_t)(void *gameState, int32_t cmdId);
typedef float *(*fn_enc_float_ptr_t)(void *encFloatObj);
typedef int32_t *(*fn_enc_int_ptr_t)(void *encIntObj);
typedef void (*fn_enc_int_set_t)(void *encIntObj, int32_t *valPtr);
typedef int64_t (*fn_spawn_player_unit_t)(void *gameState, int32_t slotPlus4, int32_t mode);
typedef void (*fn_use_skill_t)(void *gameState, int32_t entityIdx, int32_t skillIdx);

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

static void applyInstantFullMana(uintptr_t gs) {
    writeEncryptedFloat(gs + CW3Offsets::GS_OFF_PLAYER_MANA, 99999.0f, true, false);
}

static void applyLockEnemyMana(uintptr_t gs) {
    writeEncryptedFloat(gs + CW3Offsets::GS_OFF_ENEMY_MANA, 0.0f, false, true);
}

static void applyInfiniteGunnerArrows(uintptr_t gs) {
    if (!gs) return;
    uintptr_t arrowObj = gs + CW3Offsets::GS_OFF_GUNNER_ARROWS;
    uintptr_t vtable = 0, fnAddr = 0;
    if (!CW3Offsets::safeRead<uintptr_t>(arrowObj, vtable) || vtable < 0x100000000ULL) return;
    if (!CW3Offsets::safeRead<uintptr_t>(vtable + 16, fnAddr) || fnAddr < 0x100000000ULL) return;
    fn_enc_int_ptr_t getPtr = (fn_enc_int_ptr_t)fnAddr;
    int32_t *pArrows = getPtr((void *)arrowObj);
    if (pArrows) {
        int32_t cur = 0;
        if (CW3Offsets::safeRead<int32_t>((uintptr_t)pArrows, cur) && cur < 999) {
            CW3Offsets::safeWrite<int32_t>((uintptr_t)pArrows, 999);
        }
    }
}

static void applyPermanentSkillBuffs(uintptr_t gs) {
    static const int kBuffIds[] = {2, 3, 4, 5, 6, 8, 9, 12, 16};
    for (size_t i = 0; i < sizeof(kBuffIds) / sizeof(kBuffIds[0]); i++) {
        int id = kBuffIds[i];
        uint8_t on = 1;
        int32_t tmr = 300;
        CW3Offsets::safeWrite<uint8_t>(gs + CW3Offsets::GS_OFF_SKILL_BUFF_FLAGS + (size_t)id, on);
        CW3Offsets::safeWrite<int32_t>(gs + CW3Offsets::GS_OFF_SKILL_BUFF_TIMERS + (size_t)id * 4, tmr);
    }
}

static void applyPermanentSpecStorm(uintptr_t gs) {
    // Keep any already-active player special skill (idx 15..26) running continuously
    for (size_t idx = 15; idx <= 26; idx++) {
        uintptr_t base = gs + CW3Offsets::GS_OFF_SPEC_SKILL_BASE + idx * 8;
        int32_t active = 0, timer = 0;
        if (CW3Offsets::safeRead<int32_t>(base, active) && active == 1) {
            if (CW3Offsets::safeRead<int32_t>(base + 4, timer) && timer < 120) {
                CW3Offsets::safeWrite<int32_t>(base + 4, 180);
            }
        }
    }
}

static void applyNoUnitCooldown(uintptr_t gs) {
    if (!gs) return;
    int32_t zero = 0;
    for (size_t slot = 0; slot < CW3Offsets::UNIT_COOLDOWN_SLOTS; slot++) {
        uintptr_t cdObj = gs + CW3Offsets::GS_OFF_UNIT_COOLDOWNS + slot * CW3Offsets::UNIT_COOLDOWN_STRIDE;
        uintptr_t vtable = 0;
        uintptr_t setAddr = 0;
        if (!CW3Offsets::safeRead<uintptr_t>(cdObj, vtable) || vtable < 0x100000000ULL) continue;
        if (!CW3Offsets::safeRead<uintptr_t>(vtable + 48, setAddr) || setAddr < 0x100000000ULL) continue;
        fn_enc_int_set_t setFn = (fn_enc_int_set_t)setAddr;
        setFn((void *)cdObj, &zero);
    }
}

static void applyBattleDeckBuffs(uintptr_t gs, CW3Config *cfg) {
    if (!gs || (!cfg.unitMaxLevel && !cfg.unitMaxEnchant && !cfg.unitMaxGiant && !cfg.unitMaxPet)) return;
    NSInteger target = cfg.targetDeckSlot; // 0 = all, 1..7 = slot
    for (size_t slot = 0; slot < CW3Offsets::BATTLE_DECK_SLOTS; slot++) {
        if (target > 0 && target != (NSInteger)(slot + 1)) continue;
        uintptr_t unitBase = gs + CW3Offsets::GS_OFF_BATTLE_DECK + slot * CW3Offsets::BATTLE_DECK_STRIDE;
        int32_t defId = -1;
        if (!CW3Offsets::safeRead<int32_t>(unitBase + CW3Offsets::DECK_OFF_UNIT_DEF_ID, defId)) continue;
        if (defId < 0 || defId > 9999) continue;

        if (cfg.unitMaxLevel) {
            int32_t maxLv = 29;
            CW3Offsets::safeWrite<int32_t>(unitBase + CW3Offsets::DECK_OFF_LEVEL, maxLv);
        }
        if (cfg.unitMaxEnchant) {
            int32_t maxEnch = 20;
            CW3Offsets::safeWrite<int32_t>(unitBase + CW3Offsets::DECK_OFF_ENCHANT, maxEnch);
        }
        if (cfg.unitMaxGiant) {
            int32_t giantVal = 5;
            CW3Offsets::safeWrite<int32_t>(unitBase + CW3Offsets::DECK_OFF_GIANT_GRADE, giantVal);
        }
        if (cfg.unitMaxPet) {
            int32_t petId = -1;
            CW3Offsets::safeRead<int32_t>(unitBase + CW3Offsets::DECK_OFF_PET_ID, petId);
            if (petId < 0 || ((uint32_t)petId >> 4) > 0x270) {
                int32_t defaultPetId = 0;
                CW3Offsets::safeWrite<int32_t>(unitBase + CW3Offsets::DECK_OFF_PET_ID, defaultPetId);
            }
            int32_t maxPetLv = 30;
            CW3Offsets::safeWrite<int32_t>(unitBase + CW3Offsets::DECK_OFF_PET_LEVEL, maxPetLv);
        }
    }
}

static CW3RuntimeSnapshot g_snap = {0};
static int64_t g_prevEnemyHp[CW3Offsets::ENTITY_COUNT] = {0};
static float   g_prevAllyPosX[CW3Offsets::ENTITY_COUNT] = {0};
static float   g_frozenEnemyPosX[CW3Offsets::ENTITY_COUNT] = {0};
static float   g_savedWorldScale = 0.0f;
static size_t  g_autoSpawnCursor = 0;
static bool    g_inSpeedLoop = false;
static ptrdiff_t g_stateMgrIvarOff = -1;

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
    if (!g_snap.gameStatePtr) return;
    CW3Config *cfg = [CW3Config shared];
    if (cfg.freeManaSpawn) {
        applyInstantFullMana(g_snap.gameStatePtr);
    }
    if (cfg.lockEnemyMana) {
        applyLockEnemyMana(g_snap.gameStatePtr);
    }
    if (cfg.infiniteArrows) {
        applyInfiniteGunnerArrows(g_snap.gameStatePtr);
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
            CW3LogInfo(@"ENGINE", @"Captured GameState* = 0x%lx (pure ObjC)", (unsigned long)gs);
        }
    }

    if (g_snap.gameStatePtr) {
        [self onBattleTick:g_snap.gameStatePtr];
    }

    // Extra ticks for Game Speed (2x..5x) without touching __TEXT / MSHookFunction
    CW3Config *cfg = [CW3Config shared];
    int steps = (int)lroundf(fmaxf(1.0f, fminf(cfg.gameSpeed, 5.0f)));
    if (steps > 1) {
        uintptr_t addrUpdate = CW3Offsets::resolveAddress(CW3Offsets::RVA_STATE_MGR_UPDATE);
        uintptr_t probe = 0;
        if (CW3Offsets::safeRead<uintptr_t>(addrUpdate, probe)) {
            fn_state_mgr_update_t fnUpdate = (fn_state_mgr_update_t)addrUpdate;
            g_inSpeedLoop = true;
            for (int s = 1; s < steps; s++) {
                fnUpdate(stateMgr, 1.0f / 60.0f);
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
        CW3LogInfo(@"SCENE", @"Scene changed: %d -> %d (battleMode=%d)", g_snap.sceneId, sceneId, bMode);
        memset(g_prevEnemyHp, 0, sizeof(g_prevEnemyHp));
        memset(g_prevAllyPosX, 0, sizeof(g_prevAllyPosX));
        memset(g_frozenEnemyPosX, 0, sizeof(g_frozenEnemyPosX));
        g_savedWorldScale = 0.0f;
    }
    g_snap.sceneId = sceneId;
    g_snap.battleMode = bMode;

    CW3Config *cfg = [CW3Config shared];

    // Check if an actual battle is running (Player Tower Entity[0] active with valid HP)
    uint8_t towerActive = 0;
    int64_t towerMaxHp = 0;
    CW3Offsets::safeRead<uint8_t>(gs + CW3Offsets::GS_OFF_ENTITY_POOL + CW3Offsets::ENT_OFF_ACTIVE, towerActive);
    CW3Offsets::safeRead<int64_t>(gs + CW3Offsets::GS_OFF_ENTITY_POOL + CW3Offsets::ENT_OFF_MAX_HP, towerMaxHp);
    BOOL inBattle = (towerActive != 0 && towerMaxHp > 0);

    // 1. Cooldowns, Limits, Freeze Timers, Buffs & Camera Zoom
    if (cfg.noCooldown || cfg.gunnerOverdrive) {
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
    if (inBattle && cfg.permSkillBuffs && (g_snap.tickCount % 15 == 0)) {
        applyPermanentSkillBuffs(gs);
    }
    if (inBattle && cfg.permSpecStorm && (g_snap.tickCount % 10 == 0)) {
        applyPermanentSpecStorm(gs);
    }
    if (g_snap.tickCount % 15 == 0) {
        applyBattleDeckBuffs(gs, cfg);
    }

    // Camera Zoom (World Scale)
    if (fabsf(cfg.cameraZoom - 1.0f) > 0.02f) {
        float curScale = 0.0f;
        if (CW3Offsets::safeRead<float>(gs + CW3Offsets::GS_OFF_WORLD_SCALE, curScale) && curScale > 0.1f && curScale < 10.0f) {
            if (g_savedWorldScale <= 0.1f) {
                g_savedWorldScale = curScale;
            }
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

    // Auto-Cast Skills (paced every 30 ticks)
    if (inBattle && cfg.autoCastSkills && !g_inSpeedLoop && (g_snap.tickCount % 30 == 0)) {
        uintptr_t addrSkill = CW3Offsets::resolveAddress(CW3Offsets::RVA_SKILL_USE);
        uintptr_t probe = 0;
        if (CW3Offsets::safeRead<uintptr_t>(addrSkill, probe)) {
            fn_use_skill_t fnSkill = (fn_use_skill_t)addrSkill;
            fnSkill((void *)gs, 0, 0);
            fnSkill((void *)gs, 0, 1);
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
                          (cfg.moveSpeedMult > 1.01f) ||
                          (cfg.attackSpeedMult > 1.01f) ||
                          (cfg.allyVisualScale > 1.05f) ||
                          cfg.miniEnemies ||
                          (g_snap.tickCount % 30 == 0);
    if (!needEntityScan) return;

    int32_t allies = 0, enemies = 0;
    uintptr_t poolBase = gs + CW3Offsets::GS_OFF_ENTITY_POOL;

    for (size_t i = 0; i < CW3Offsets::ENTITY_COUNT; i++) {
        uintptr_t ent = poolBase + i * CW3Offsets::ENTITY_STRIDE;
        uint8_t active = 0;
        if (!CW3Offsets::safeRead<uint8_t>(ent + CW3Offsets::ENT_OFF_ACTIVE, active) || !active) {
            g_prevEnemyHp[i] = 0;
            g_prevAllyPosX[i] = 0.0f;
            g_frozenEnemyPosX[i] = 0.0f;
            continue;
        }

        uint8_t team = 0;
        int32_t etype = 0;
        int64_t maxHp = 0, curHp = 0;
        CW3Offsets::safeRead<uint8_t>(ent + CW3Offsets::ENT_OFF_TEAM, team);
        CW3Offsets::safeRead<int32_t>(ent + CW3Offsets::ENT_OFF_TYPE, etype);
        CW3Offsets::safeRead<int64_t>(ent + CW3Offsets::ENT_OFF_MAX_HP, maxHp);
        CW3Offsets::safeRead<int64_t>(ent + CW3Offsets::ENT_OFF_CUR_HP, curHp);

        BOOL isAlly = (team == CW3Offsets::ENT_TEAM_ALLY) || (i == 0);
        if (isAlly) {
            allies++;
            if (cfg.towerGodMode && maxHp > 0 && curHp < maxHp) {
                CW3Offsets::safeWrite<int64_t>(ent + CW3Offsets::ENT_OFF_CUR_HP, maxHp);
            } else if (cfg.hpMultiplier > 1.01f && etype == 1 && maxHp > 0 && curHp > 0 && curHp == maxHp) {
                // shortcut: scales freshly spawned full-HP allies once until maxHP cap
                int64_t boosted = (int64_t)((double)maxHp * (double)cfg.hpMultiplier);
                if (boosted > maxHp && boosted < 100000000000LL) {
                    CW3Offsets::safeWrite<int64_t>(ent + CW3Offsets::ENT_OFF_MAX_HP, boosted);
                    CW3Offsets::safeWrite<int64_t>(ent + CW3Offsets::ENT_OFF_CUR_HP, boosted);
                }
            }

            if (cfg.moveSpeedMult > 1.01f && etype == 1) {
                float px = 0.0f;
                if (CW3Offsets::safeRead<float>(ent + CW3Offsets::ENT_OFF_POS_X, px)) {
                    if (g_prevAllyPosX[i] != 0.0f) {
                        float dx = px - g_prevAllyPosX[i];
                        if (fabsf(dx) > 0.01f && fabsf(dx) < 50.0f) {
                            float boostedX = px + dx * (cfg.moveSpeedMult - 1.0f);
                            CW3Offsets::safeWrite<float>(ent + CW3Offsets::ENT_OFF_POS_X, boostedX);
                            px = boostedX;
                        }
                    }
                    g_prevAllyPosX[i] = px;
                }
            }

            if (cfg.attackSpeedMult > 1.01f && (etype == 1 || etype == 18 || i == 0)) {
                int32_t extraSub = (int32_t)lroundf(cfg.attackSpeedMult - 1.0f);
                if (extraSub < 1) extraSub = 1;
                int32_t atkCd = 0;
                if (CW3Offsets::safeRead<int32_t>(ent + CW3Offsets::ENT_OFF_ATK_COOLDOWN, atkCd) && atkCd > 0) {
                    int32_t nextCd = (cfg.attackSpeedMult >= 4.9f) ? 0 : ((atkCd > extraSub) ? (atkCd - extraSub) : 0);
                    CW3Offsets::safeWrite<int32_t>(ent + CW3Offsets::ENT_OFF_ATK_COOLDOWN, nextCd);
                }
                int32_t hitTmr = 0;
                if (CW3Offsets::safeRead<int32_t>(ent + CW3Offsets::ENT_OFF_ATK_HIT_TIMER, hitTmr) && hitTmr > 1) {
                    int32_t nextHit = (cfg.attackSpeedMult >= 4.9f) ? 0 : ((hitTmr > extraSub) ? (hitTmr - extraSub) : 0);
                    CW3Offsets::safeWrite<int32_t>(ent + CW3Offsets::ENT_OFF_ATK_HIT_TIMER, nextHit);
                }
            }

            if (cfg.allyVisualScale > 1.05f && etype == 1) {
                float sx = 0.0f;
                if (CW3Offsets::safeRead<float>(ent + CW3Offsets::ENT_OFF_SCALE_X, sx) && fabsf(sx - cfg.allyVisualScale) > 0.05f) {
                    CW3Offsets::safeWrite<float>(ent + CW3Offsets::ENT_OFF_SCALE_X, cfg.allyVisualScale);
                    CW3Offsets::safeWrite<float>(ent + CW3Offsets::ENT_OFF_SCALE_Y, cfg.allyVisualScale);
                }
            }
        } else {
            enemies++;
            // Delete enemy projectiles / AoE effects mid-air
            if (cfg.deleteEnemyProj && (etype == 16 || etype == 3)) {
                uint8_t off = 0;
                CW3Offsets::safeWrite<uint8_t>(ent + CW3Offsets::ENT_OFF_ACTIVE, off);
                continue;
            }

            // Enemy Zero Attack (1 DMG)
            if (cfg.enemyZeroAtk && etype == 1) {
                int64_t atk = 0;
                if (CW3Offsets::safeRead<int64_t>(ent + CW3Offsets::ENT_OFF_ATK, atk) && atk > 1) {
                    CW3Offsets::safeWrite<int64_t>(ent + CW3Offsets::ENT_OFF_ATK, (int64_t)1);
                }
            }

            // Enemy Freeze (lock posX)
            if (cfg.enemyFreeze && etype == 1) {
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

            // Kill Aura (instant-kill enemy units), 1-Hit Kill (HP=1), or Damage Multiplier
            if (cfg.killAura && etype == 1 && curHp > 0) {
                CW3Offsets::safeWrite<int64_t>(ent + CW3Offsets::ENT_OFF_CUR_HP, (int64_t)0);
                curHp = 0;
                g_prevEnemyHp[i] = 0;
            } else if (cfg.oneHitKill && etype == 1 && curHp > 1) {
                CW3Offsets::safeWrite<int64_t>(ent + CW3Offsets::ENT_OFF_CUR_HP, (int64_t)1);
                curHp = 1;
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

- (void)triggerMeteorStorm {
    uintptr_t gs = g_snap.gameStatePtr;
    if (!gs) return;
    // Activate player Special Skills #15 (Meteor), #18 (Heavy AoE), #19 (Barrage) for 180 frames
    static const size_t kStormIds[] = {15, 18, 19};
    for (size_t k = 0; k < sizeof(kStormIds) / sizeof(kStormIds[0]); k++) {
        uintptr_t base = gs + CW3Offsets::GS_OFF_SPEC_SKILL_BASE + kStormIds[k] * 8;
        CW3Offsets::safeWrite<int32_t>(base, 1);
        CW3Offsets::safeWrite<int32_t>(base + 4, 180);
    }
    CW3LogInfo(@"ACTION", @"Meteor Storm triggered (skills #15, #18, #19)");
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

- (BOOL)dispatchNetCommand:(int32_t)cmdId reason:(NSString *)reason {
    uintptr_t addrNet = CW3Offsets::resolveAddress(CW3Offsets::RVA_GAMESTATE_NETCMD);
    uintptr_t probe = 0;
    if (!g_snap.gameStatePtr || !CW3Offsets::safeRead<uintptr_t>(addrNet, probe)) {
        CW3LogErr(@"NET", @"Cannot dispatch cmd 0x%x (%@): gs=0x%lx",
                  cmdId, reason, (unsigned long)g_snap.gameStatePtr);
        return NO;
    }
    g_snap.lastNetCmdId = cmdId;
    CW3LogNet(@"QOL", @"Dispatching cmd 0x%x (%@)", cmdId, reason);
    fn_send_net_cmd_t fnNet = (fn_send_net_cmd_t)addrNet;
    dispatch_async(dispatch_get_main_queue(), ^{
        fnNet((void *)g_snap.gameStatePtr, cmdId);
    });
    return YES;
}

- (CW3RuntimeSnapshot)snapshot {
    return g_snap;
}

@end
