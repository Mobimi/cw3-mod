#import "CW3Hooks.h"
#import "CW3Offsets.h"
#import "CW3Config.h"
#import "CW3Logger.h"
#include <substrate.h>
#include <math.h>
#include <string.h>

typedef void *(*fn_state_mgr_update_t)(void *stateMgr, float dt);
typedef void *(*fn_send_net_cmd_t)(void *gameState, int32_t cmdId);

static fn_state_mgr_update_t orig_state_mgr_update = nullptr;
static fn_send_net_cmd_t     orig_send_net_cmd     = nullptr;

static CW3RuntimeSnapshot g_snap = {0};
static int64_t g_prevEnemyHp[CW3Offsets::ENTITY_COUNT] = {0};
static float   g_prevAllyPosX[CW3Offsets::ENTITY_COUNT] = {0};
static bool    g_inSpeedLoop = false;

static void *hook_state_mgr_update(void *stateMgr, float dt) {
    if (!orig_state_mgr_update) return nullptr;

    uintptr_t gs = 0;
    if (stateMgr && CW3Offsets::safeRead<uintptr_t>((uintptr_t)stateMgr + CW3Offsets::SM_OFF_CURRENT_STATE, gs)) {
        if (gs != g_snap.gameStatePtr && gs > 0x100000000ULL) {
            g_snap.gameStatePtr = gs;
            CW3LogInfo(@"ENGINE", @"Captured GameState* = 0x%lx", (unsigned long)gs);
        }
    }

    if (g_inSpeedLoop) {
        return orig_state_mgr_update(stateMgr, dt);
    }

    CW3Config *cfg = [CW3Config shared];
    int steps = (int)lroundf(fmaxf(1.0f, fminf(cfg.gameSpeed, 5.0f)));
    void *ret = nullptr;

    g_inSpeedLoop = true;
    for (int s = 0; s < steps; s++) {
        ret = orig_state_mgr_update(stateMgr, dt);
        if (g_snap.gameStatePtr) {
            [[CW3Hooks shared] onBattleTick:g_snap.gameStatePtr];
        }
    }
    g_inSpeedLoop = false;
    return ret;
}

static void *hook_send_net_cmd(void *gameState, int32_t cmdId) {
    g_snap.lastNetCmdId = cmdId;
    if ([CW3Config shared].verboseNetLog) {
        CW3LogNet(@"CMD", @"GameState::sendNetCmd(gs=0x%lx, cmd=0x%x / %d)",
                  (unsigned long)gameState, cmdId, cmdId);
    }
    return orig_send_net_cmd ? orig_send_net_cmd(gameState, cmdId) : nullptr;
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

- (void)installNativeHooks {
    uintptr_t addrUpdate = CW3Offsets::resolveAddress(CW3Offsets::RVA_STATE_MGR_UPDATE);
    uintptr_t probe = 0;
    if (CW3Offsets::safeRead<uintptr_t>(addrUpdate, probe)) {
        MSHookFunction((void *)addrUpdate, (void *)hook_state_mgr_update, (void **)&orig_state_mgr_update);
        [[CW3Logger shared] recordHook:@"StateManager::update"
                               address:addrUpdate
                                    ok:(orig_state_mgr_update != nullptr)
                                detail:@"GameSpeed + GameState capture"];
    } else {
        [[CW3Logger shared] recordHook:@"StateManager::update"
                               address:addrUpdate
                                    ok:NO
                                detail:@"Unreadable address (binary version mismatch?)"];
    }

    uintptr_t addrNet = CW3Offsets::resolveAddress(CW3Offsets::RVA_GAMESTATE_NETCMD);
    if (CW3Offsets::safeRead<uintptr_t>(addrNet, probe)) {
        MSHookFunction((void *)addrNet, (void *)hook_send_net_cmd, (void **)&orig_send_net_cmd);
        [[CW3Logger shared] recordHook:@"GameState::sendNetCmd"
                               address:addrNet
                                    ok:(orig_send_net_cmd != nullptr)
                                detail:@"NetCmd logger + QoL dispatcher"];
    } else {
        [[CW3Logger shared] recordHook:@"GameState::sendNetCmd"
                               address:addrNet
                                    ok:NO
                                detail:@"Unreadable address"];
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

    // 1. No Cooldown: zero skill/gunner cooldown timers
    if (cfg.noCooldown || cfg.gunnerOverdrive) {
        uintptr_t cdBase = gs + CW3Offsets::GS_OFF_SKILL_COOLDOWNS;
        for (size_t i = 0; i < CW3Offsets::SKILL_COOLDOWN_INTS; i++) {
            int32_t cd = 0;
            if (CW3Offsets::safeRead<int32_t>(cdBase + i * 4, cd) && cd > 0) {
                CW3Offsets::safeWrite<int32_t>(cdBase + i * 4, 0);
            }
        }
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

        if (team == 0) {
            allies++;
            // Ally Tower God Mode / HP Restore
            if (cfg.towerGodMode && maxHp > 0 && curHp < maxHp) {
                CW3Offsets::safeWrite<int64_t>(ent + CW3Offsets::ENT_OFF_CUR_HP, maxHp);
            } else if (cfg.hpMultiplier > 1.01f && etype == 1 && maxHp > 0 && curHp > 0 && curHp == maxHp) {
                // shortcut: scales freshly spawned full-HP allies once until maxHP cap; refine via spawnUnit hook later
                int64_t boosted = (int64_t)((double)maxHp * (double)cfg.hpMultiplier);
                if (boosted > maxHp && boosted < 100000000000LL) {
                    CW3Offsets::safeWrite<int64_t>(ent + CW3Offsets::ENT_OFF_MAX_HP, boosted);
                    CW3Offsets::safeWrite<int64_t>(ent + CW3Offsets::ENT_OFF_CUR_HP, boosted);
                }
            }

            // Ally Move Speed Multiplier (amplifies forward X delta smoothly)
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
            // Enemy Damage Multiplier (amplifies any HP drop observed on enemy entities)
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
    if (!orig_send_net_cmd || !g_snap.gameStatePtr) {
        CW3LogErr(@"NET", @"Cannot dispatch cmd 0x%x (%@): orig=%p gs=0x%lx",
                  cmdId, reason, (void *)orig_send_net_cmd, (unsigned long)g_snap.gameStatePtr);
        return NO;
    }
    CW3LogNet(@"QOL", @"Dispatching cmd 0x%x (%@)", cmdId, reason);
    dispatch_async(dispatch_get_main_queue(), ^{
        orig_send_net_cmd((void *)g_snap.gameStatePtr, cmdId);
    });
    return YES;
}

- (CW3RuntimeSnapshot)snapshot {
    return g_snap;
}

@end
