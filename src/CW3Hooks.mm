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
typedef void (*fn_enc_int_set_t)(void *encIntObj, int32_t *valPtr);

static void applyInstantFullMana(uintptr_t gs) {
    if (!gs) return;
    uintptr_t manaObj = gs + CW3Offsets::GS_OFF_PLAYER_MANA;
    uintptr_t vtable = 0;
    uintptr_t fnAddr = 0;
    if (!CW3Offsets::safeRead<uintptr_t>(manaObj, vtable) || vtable < 0x100000000ULL) return;
    if (!CW3Offsets::safeRead<uintptr_t>(vtable + 16, fnAddr) || fnAddr < 0x100000000ULL) return;
    fn_enc_float_ptr_t getPtr = (fn_enc_float_ptr_t)fnAddr;
    float *pMana = getPtr((void *)manaObj);
    if (pMana) {
        float cur = 0.0f;
        if (CW3Offsets::safeRead<float>((uintptr_t)pMana, cur) && cur < 99999.0f) {
            CW3Offsets::safeWrite<float>((uintptr_t)pMana, 99999.0f);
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
    if ([CW3Config shared].freeManaSpawn && g_snap.gameStatePtr) {
        applyInstantFullMana(g_snap.gameStatePtr);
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
    }
    g_snap.sceneId = sceneId;
    g_snap.battleMode = bMode;

    CW3Config *cfg = [CW3Config shared];

    // 1. No Cooldown (Skill/Gunner + Unit Spawn) & Battle Deck Unit Buffs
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
    if (g_snap.tickCount % 15 == 0) {
        applyBattleDeckBuffs(gs, cfg);
    }

    // 2. Entity Pool Scan (600 slots x 408 bytes)
    bool needEntityScan = (cfg.damageMultiplier > 1.01f) ||
                          (cfg.hpMultiplier > 1.01f) ||
                          cfg.towerGodMode ||
                          (cfg.moveSpeedMult > 1.01f) ||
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
        } else {
            enemies++;
            if (cfg.damageMultiplier > 1.01f && curHp > 0) {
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
