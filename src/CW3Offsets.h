#pragma once

#include <stdint.h>
#include <stddef.h>
#include <mach/mach.h>
#include <mach-o/dyld.h>

// ============================================================================
// Cartoon Wars 3 (com.gamevil.cartoonwars3.ios.apple.global.normal, v201, arm64)
// Verified against Q:\CW3_dump\extracted\Payload\CW3.app\CW3 (imagebase 0x100000000)
// ============================================================================

namespace CW3Offsets {

// Function RVAs (relative to Mach-O __TEXT base 0x100000000)
static constexpr uintptr_t RVA_STATE_MGR_UPDATE   = 0x001A98D4; // void StateManager::update(void *stateMgr, float dt)
static constexpr uintptr_t RVA_STATE_MGR_GETFPS   = 0x001A9934; // int  StateManager::getFps(void *stateMgr)
static constexpr uintptr_t RVA_GAMESTATE_UPDATE   = 0x0003E124; // void GameState::update(void *gameState)
static constexpr uintptr_t RVA_GAMESTATE_GETFPS   = 0x0003DEFC; // int  GameState::getFps(void *gameState)
static constexpr uintptr_t RVA_GAMESTATE_NETCMD   = 0x00024EDC; // void* GameState::sendNetCmd(void *gameState, int cmdId)
static constexpr uintptr_t RVA_PLAYER_SPAWN       = 0x0002B53C; // int64_t GameState::spawnPlayerUnit(void *gs, int slotPlus4, int mode)
static constexpr uintptr_t RVA_UNIT_SPAWN         = 0x0002DAB0; // GameState::spawnEnemyUnit(...)
static constexpr uintptr_t RVA_SKILL_USE          = 0x00049DBC; // void GameState::useSkill(void *gameState, int entityIdx, int skillIdx)
static constexpr uintptr_t RVA_BATTLE_TICK        = 0x0004AE28; // GameState::battleTick(void *gameState)

// StateManager struct offsets
static constexpr size_t SM_OFF_CURRENT_STATE      = 80;         // *(void**)(stateMgr + 80) -> GameState*

// GameState struct offsets
static constexpr size_t GS_OFF_SCENE_ID           = 56;         // int32_t current scene/screen ID
static constexpr size_t GS_OFF_BATTLE_MODE        = 60;         // int32_t battle mode (33, 39, 41, 131, 132)
static constexpr size_t GS_OFF_WORLD_SCALE        = 80;         // float world scale
static constexpr size_t GS_OFF_CUR_FPS            = 148;        // int32_t current FPS
static constexpr size_t GS_OFF_REQ_FPS            = 152;        // int32_t requested FPS

// Live Battle Entity Pool: 600 entities x 408 bytes (0x198)
static constexpr size_t GS_OFF_ENTITY_POOL        = 4960;       // base of Entity[600]
static constexpr size_t ENTITY_COUNT              = 600;
static constexpr size_t ENTITY_STRIDE             = 408;        // 0x198 bytes per entity

static constexpr size_t ENT_OFF_ACTIVE            = 0;          // uint8_t (1 = active)
static constexpr size_t ENT_OFF_POS_X             = 4;          // float
static constexpr size_t ENT_OFF_POS_Y             = 8;          // float
static constexpr size_t ENT_OFF_POS_Z             = 16;         // float
static constexpr size_t ENT_OFF_TYPE              = 20;         // int32_t (1 = Unit, 3/16 = Projectile/Effect, 4 = Tower, 18 = Gunner)
static constexpr size_t ENT_OFF_TEAM              = 28;         // uint8_t (1 = Ally/Player, 0 = Enemy — verified in 0x10002B53C vs 0x10002DAB0)
static constexpr uint8_t ENT_TEAM_ALLY            = 1;
static constexpr uint8_t ENT_TEAM_ENEMY           = 0;
static constexpr size_t ENT_OFF_ATK_COOLDOWN      = 52;         // int32_t (0x1394 - 0x1360: attack cooldown timer for Unit + Gunner)
static constexpr size_t ENT_OFF_ATK_HIT_TIMER     = 104;        // int32_t (0x13C8 - 0x1360: attack hit-frame delay timer)
static constexpr size_t ENT_OFF_MAX_HP            = 112;        // int64_t (4960 + 112 = 5072)
static constexpr size_t ENT_OFF_CUR_HP            = 120;        // int64_t (4960 + 120 = 5080)
static constexpr size_t ENT_OFF_ATK               = 128;        // int64_t (4960 + 128 = 5088)
static constexpr size_t ENT_OFF_SCALE_X           = 140;        // float (1.0f = 0x3F800000)
static constexpr size_t ENT_OFF_SCALE_Y           = 144;        // float
static constexpr size_t ENT_OFF_BUFF_TIMER        = 240;        // int32_t (4960 + 240 = 5200)
static constexpr size_t ENT_OFF_UNIT_DEF_ID       = 248;        // int32_t (4960 + 248 = 5208)

// Mana, Gunner Arrows & Cooldowns
static constexpr size_t GS_OFF_PLAYER_MANA        = 1382984;    // 0x151A48: EncryptedFloat (vtable + 16 -> float* currentMana)
static constexpr size_t GS_OFF_ENEMY_MANA         = 1383000;    // 0x151A58: EncryptedFloat (vtable + 16 -> float* enemyMana)
static constexpr size_t GS_OFF_PLAYER_MAX_MANA    = 1383016;    // 0x151A68: EncryptedFloat (vtable + 16 -> float* maxMana)
static constexpr size_t GS_OFF_UNIT_COOLDOWNS     = 1383056;    // 0x151A90: EncryptedInt[8] stride 16 (vtable + 40 get, + 48 set)
static constexpr size_t UNIT_COOLDOWN_SLOTS       = 8;
static constexpr size_t UNIT_COOLDOWN_STRIDE      = 16;
static constexpr size_t GS_OFF_GUNNER_ARROWS      = 1405768;    // 0x157348: EncryptedInt (vtable + 16 -> int32_t* arrows)
static constexpr size_t GS_OFF_SPAWN_COUNT        = 2307700;    // int32_t player spawned unit counter (cap 200)
static constexpr size_t GS_OFF_ENEMY_FREEZE_TMR   = 2384892;    // int32_t native enemy team freeze timer (sub_100064954)
static constexpr size_t GS_OFF_PLAYER_FREEZE_TMR  = 2384896;    // int32_t native player team freeze timer (sub_100064954)
static constexpr size_t GS_OFF_SKILL_COOLDOWNS    = 2413792;    // int32_t cooldown timers (8*slot + 4*skill)
static constexpr size_t SKILL_COOLDOWN_INTS       = 32;         // clearable cooldown timer window
static constexpr size_t GS_OFF_SKILL_BUFF_FLAGS   = 2413840;    // uint8_t active player skill buff flags[buffId] (sub_100049DBC)
static constexpr size_t GS_OFF_SKILL_BUFF_TIMERS  = 2413900;    // int32_t active player skill buff timers[buffId] (sub_100049DBC)
static constexpr size_t GS_OFF_SPEC_SKILL_BASE    = 1970844;    // struct { int32_t active; int32_t timer; } stride 8 (idx 15..26 = player)

// Battle Player Deck Units: 7 slots x 184 bytes (verified in sub_10002B53C @ 0x10002B53C)
static constexpr size_t GS_OFF_BATTLE_DECK        = 1922120;    // base of BattleDeck[7]
static constexpr size_t BATTLE_DECK_SLOTS         = 7;
static constexpr size_t BATTLE_DECK_STRIDE        = 184;
static constexpr size_t DECK_OFF_UNIT_DEF_ID      = 4;          // int32_t HIDWORD(__dst[0])
static constexpr size_t DECK_OFF_ENCHANT          = 8;          // int32_t LODWORD(__dst[1])
static constexpr size_t DECK_OFF_LEVEL            = 60;         // int32_t HIDWORD(__dst[7]) (0..29)
static constexpr size_t DECK_OFF_GIANT_GRADE      = 76;         // int32_t HIDWORD(__dst[9])
static constexpr size_t DECK_OFF_PET_ID           = 148;        // int32_t HIDWORD(__dst[18])
static constexpr size_t DECK_OFF_PET_LEVEL        = 152;        // int32_t LODWORD(__dst[19])

// Runtime ASLR helpers
inline uintptr_t getImageSlide() {
    static uintptr_t slide = 0;
    static bool init = false;
    if (!init) {
        slide = (uintptr_t)_dyld_get_image_vmaddr_slide(0);
        init = true;
    }
    return slide;
}

inline uintptr_t resolveAddress(uintptr_t rva) {
    return getImageSlide() + 0x100000000ULL + rva;
}

// Safe memory probe using vm_read_overwrite to avoid SIGSEGV on invalid pointers
template <typename T>
inline bool safeRead(uintptr_t addr, T &out) {
    if (addr < 0x100000000ULL) return false;
    vm_size_t outSize = 0;
    kern_return_t kr = vm_read_overwrite(
        mach_task_self(),
        (vm_address_t)addr,
        (vm_size_t)sizeof(T),
        (vm_address_t)&out,
        &outSize
    );
    return kr == KERN_SUCCESS && outSize == sizeof(T);
}

template <typename T>
inline bool safeWrite(uintptr_t addr, const T &val) {
    T dummy;
    if (!safeRead<T>(addr, dummy)) return false;
    *(T *)addr = val;
    return true;
}

} // namespace CW3Offsets
