#pragma once

#include <stdint.h>
#include <stddef.h>
#include <mach/mach.h>
#include <mach-o/dyld.h>

// ============================================================================
// Cartoon Wars 3 (com.gamevil.cartoonwars3.ios.apple.global.normal, v201, arm64)
// 100% Verified against Q:\CW3_dump\extracted\Payload\CW3.app\CW3.i64 (base 0x100000000)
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
static constexpr uintptr_t RVA_SKILL_USE          = 0x00049DBC; // void GameState::useSkill(void *gs, int entityIdx, int skillIdx) [modes 33,39,41,131]
static constexpr uintptr_t RVA_UPDATE_ENTITY      = 0x0004AE28; // void GameState::updateEntity(void *gs, int entityIdx)
static constexpr uintptr_t RVA_USE_SPEC_SKILL     = 0x0005FED8; // int64_t GameState::useSpecialSkill(void *gs, int skillId, int isPlayer)
static constexpr uintptr_t RVA_GET_BATTLE_GOLD    = 0x0003C488; // int64_t GameState::getBattleGold(void *gs) [8-slot obfuscated]
static constexpr uintptr_t RVA_SET_BATTLE_GOLD    = 0x001663D8; // void*   GameState::setBattleGold(void *gs, int64_t gold)
static constexpr uintptr_t RVA_TOUCH_DISPATCH     = 0x001A98EC; // sub_1001A98EC(StateManager*, {0, f32 x, f32 y, i32 count, i32 phase})

// StateManager struct offsets
static constexpr size_t SM_OFF_CURRENT_STATE      = 80;         // *(void**)(stateMgr + 80) -> GameState*

// GameState core offsets
static constexpr size_t GS_OFF_SCENE_ID           = 56;         // int32_t current scene/screen ID
static constexpr size_t GS_OFF_BATTLE_MODE        = 60;         // int32_t battle mode (3=Stage, 24=PvP/Def, 33/39/41/131=Hero/Raid/Siege, 106/132=Dungeon/Raid)
static constexpr size_t GS_OFF_WORLD_SCALE        = 80;         // float world scale
static constexpr size_t GS_OFF_CUR_FPS            = 148;        // int32_t current FPS
static constexpr size_t GS_OFF_REQ_FPS            = 152;        // int32_t requested FPS (read by GameState::getFps)
static constexpr size_t GS_OFF_MODE23_SCORE       = 0x21D068;   // EncryptedInt64 (vtable+16 getPtr, +24 set): Mode 23 (cmd 102 -> Case 103) battle score
static constexpr size_t GS_OFF_SIEGE_ATTKSCORE    = 0x21D118;   // int64_t Siege attkscore (RX 103 @ 0x10017ED80, login @ 0x100196F2C L86)
static constexpr size_t GS_OFF_RAID_SCORE_EXIST   = 0x21D030;   // int32_t Mode 22 Raid Existing Score (UI @ 0x10011BF24, copy @ 0x10001E00C)
static constexpr size_t GS_OFF_RAID_SCORE_ACQ     = 0x21D034;   // int32_t Mode 22 Raid Acquired Score / getscore (RX 103 @ 0x10018F048)
static constexpr size_t GS_OFF_RAID_SCORE_CUR     = 0x21D038;   // int32_t Mode 22 Raid Current Score / mini1score (RX 103 @ 0x10018F070)
static constexpr size_t GS_OFF_TEAM_SCORE_EXIST   = 0x21D19C;   // int32_t Mode 24 Team Battle Existing Score (UI @ 0x10011C194, copy @ 0x1000379E8)
static constexpr size_t GS_OFF_TEAM_SCORE_ACQ     = 0x21D1A0;   // int32_t Mode 24 Team Battle Acquired Score / getscore (RX 103 @ 0x10018F104)
static constexpr size_t GS_OFF_TEAM_SCORE_CUR     = 0x21D1A4;   // int32_t Mode 24 Team Battle Current Score / mini3score (RX 103 @ 0x10018F12C)
static constexpr size_t GS_OFF_BATTLE_DROPS_BASE  = 0x21D090;   // EncryptedInt[5] stride 16 (vtable+40 get, +48 set): 0=GoldBox, 1=Crystal, 2=Drop3, 3=Drop4, 4=GunnerPiece (Modes 23 & 33)
static constexpr size_t BATTLE_DROP_SLOTS         = 5;
static constexpr size_t BATTLE_DROP_STRIDE        = 16;
static constexpr size_t GS_OFF_MODE23_WAVE        = 0x21D0F8;   // int32_t Mode 23 wave/kill counter sent in cmd 102 param[5]
static constexpr size_t GS_OFF_CMD122_TOKEN160    = 0x21D160;   // EncryptedInt (get16/set24): cmd122 p5 = 0x643E + 2*source
static constexpr size_t GS_OFF_CMD122_TOKEN170    = 0x21D170;   // EncryptedInt (get16/set24): cmd122 p6 = 0x590 + 2*source; mode23 cmd102 p9 = 2*source + 42
static constexpr size_t GS_OFF_MODE39_FIELD       = 0x24D6D0;   // int32_t Mode 39 cmd 274 param[2] source
static constexpr size_t GS_OFF_MODE41_FIELD_A     = 0x24D6D4;   // int32_t Mode 41 cmd 274 param[0] source
static constexpr size_t GS_OFF_MODE41_FIELD_B     = 0x24D6E0;   // int32_t Mode 41 cmd 274 param[2] source
static constexpr size_t GS_OFF_TOWER_FLOOR        = 0x24F01C;   // int32_t Tower outbound p1 (Modes 131 & 132 -> cmd 304), also read in result countdown
static constexpr size_t GS_OFF_RESULT_STATE       = 0x157414;   // int32_t result/state machine (cmd 222 p1, cmd 108 p0; 2 = earned-only gold)
static constexpr size_t GS_OFF_MODE39_SCORE_DISP  = 0x24D6D8;   // int32_t Mode 39/41 (Raid/Siege cmd 274) HUD & Victory screen score counter
static constexpr size_t GS_OFF_PLAYTIME_FRAMES    = 0x1DCC98;   // int32_t battle duration counter sent in cmd 108 param[2] (input_playtime) & cmd 304
static constexpr size_t GS_OFF_ADV_BONUS_GOLD     = 0x1DF348;   // EncryptedInt (vtable+16 getPtr, +24 set): Adventure (Mode 3) stage clear bonus gold [cmd 108]
static constexpr size_t GS_OFF_ADV_EARNED_GOLD    = 0x1DF358;   // EncryptedInt (vtable+16 getPtr, +24 set): Adventure (Mode 3 & 24) in-battle earned gold [cmd 108]
static constexpr size_t GS_OFF_GOLD_SALT          = 2380768;    // 0x2453E0: int64_t[10] random salt [217..343] for Mode 23/39/41 battle gold [sub_100029B98]

// Wallet EncryptedInts (vtable+40 getPtr, +48 setter; verified in reports/currency.md).
static constexpr size_t GS_OFF_WALLET_GOLD        = 0x150DA8;   // money
static constexpr size_t GS_OFF_WALLET_GREEN       = 0x150DB8;   // crystal / crytal

static constexpr size_t GS_OFF_WALLET_PURPLE      = 0x150DC8;   // redcry
static constexpr size_t GS_OFF_WALLET_PMONEY      = 0x150DD8;   // p_money / buy_money / paid_money
static constexpr size_t GS_OFF_WALLET_PCRYSTAL    = 0x150DE8;   // p_crystal / buy_crystal / paid_crystal
static constexpr size_t GS_OFF_WALLET_HEART       = 0x1573E0;   // heartcnt (EncryptedInt, vtable+40 get, +48 set)

// Daily Challenge (Mode 106 -> cmd 236). p1 = difficulty (0..2), p2 = stage index (0..9).
// These are server-authoritative reply fields; response rewrite + direct pins are client-visible only.
static constexpr size_t GS_OFF_DAILY_EASY_MAX     = 0x246004;   // UI point target per difficulty
static constexpr size_t GS_OFF_DAILY_NORMAL_MAX   = 0x246008;
static constexpr size_t GS_OFF_DAILY_HARD_MAX     = 0x24600C;
static constexpr size_t GS_OFF_DAILY_EASY_POINT   = 0x246010;   // epoint
static constexpr size_t GS_OFF_DAILY_NORMAL_POINT = 0x246014;   // npoint
static constexpr size_t GS_OFF_DAILY_HARD_POINT   = 0x246018;   // hpoint
static constexpr size_t GS_OFF_DAILY_DIFFICULTY   = 0x246024;   // cmd 236 p1 (was mislabeled teamFieldA)
static constexpr size_t GS_OFF_DAILY_COUNT        = 0x2460B0;   // count from daily summary reply
static constexpr size_t GS_OFF_DAILY_POINTS_ARR   = 0x2460B4;   // daypoint[] (index = stage)
static constexpr size_t GS_OFF_DAILY_STAGE        = 0x2460DC;   // cmd 236 p2 (was mislabeled teamFieldB)
static constexpr size_t GS_OFF_QUEST_POINT        = 0x20A748;   // game.qstpoint
static constexpr size_t GS_OFF_CHALLENGE_POINT    = 0x212AA8;   // hub reply "point"
static constexpr size_t GS_OFF_RAID_STEP          = 0x245498;   // Mode 104 cmd 222 p2 curstep

// cmd 306 lobby claim / RX 307 credits money, crystal, p_money, p_crystal.
static constexpr size_t GS_OFF_CMD306_TOKEN       = 0x229734;   // server-issued int32 serialized as cmd306 p0
static constexpr size_t GS_OFF_CMD306_ARM         = 0x24FA20;   // uint8 arm flag checked by builder
static constexpr size_t GS_OFF_CMD306_DONE        = 0x24FA24;   // int32 one-shot flag; RX307 sets 1
static constexpr size_t GS_OFF_CMD306_A           = 0xA8;       // double gate 108 < A < 152
static constexpr size_t GS_OFF_CMD306_B           = 0xB0;       // double gate 23 < B < 44

// Mode 33 cmd 278 raw fields (outside checksum input p3 + drops).
static constexpr size_t GS_OFF_GUNNER_RESULT_P0   = 0x1519DC;
static constexpr size_t GS_OFF_GUNNER_RESULT_P2   = 0x24AE5C;
static constexpr size_t GS_OFF_GUNNER_KILLS       = 0x24E3CC;   // int32_t Mode 33 Gunner Campaign score/kill counter (cmd 278 p3)

// cmd 216 row table / RX217 reward handler metadata.
static constexpr size_t GS_OFF_CMD216_ROW_BASE    = 0x1CC450;   // 184-byte row table; row+0 = id sent as cmd216 p0
static constexpr size_t GS_OFF_CMD216_ROW_STRIDE  = 0xB8;
static constexpr size_t GS_OFF_CMD216_FLAG_A      = 0x245104;   // RX217 sets to 1
static constexpr size_t GS_OFF_CMD216_FLAG_B      = 0x245108;   // RX217 sets to 1
// Live Battle Entity Pool: 600 entities x 408 bytes (0x198)
static constexpr size_t GS_OFF_ENTITY_POOL        = 4960;       // 0x1360: base of Entity[600]
static constexpr size_t ENTITY_COUNT              = 600;
static constexpr size_t ENTITY_STRIDE             = 408;        // 0x198 bytes per entity

// Verified Entity field offsets (relative to Entity base = GS + 4960 + i * 408)
static constexpr size_t ENT_OFF_ACTIVE            = 0;          // uint8_t (1 = active)
static constexpr size_t ENT_OFF_POS_X             = 4;          // float
static constexpr size_t ENT_OFF_POS_Y             = 8;          // float
static constexpr size_t ENT_OFF_POS_Z             = 16;         // float
static constexpr size_t ENT_OFF_TYPE              = 20;         // int32_t (1=Unit, 2=Arrow, 3=Proj/AoE, 4=Tower, 15=Shield, 16=Effect, 18=Gunner, 19=Pet)
static constexpr size_t ENT_OFF_SPRITE_ID         = 24;         // int32_t sprite/npc ID
static constexpr size_t ENT_OFF_TEAM              = 28;         // uint8_t (1=Ally/Player, 0=Enemy)
static constexpr uint8_t ENT_TEAM_ALLY            = 1;
static constexpr uint8_t ENT_TEAM_ENEMY           = 0;
static constexpr size_t ENT_OFF_ANIM_STATE        = 36;         // int32_t (0=idle, 1=walk, 4=skillAtk, 5=normalAtk, 10=die) [sub_10002A634]
static constexpr size_t ENT_OFF_ANIM_START        = 40;         // int32_t frame-table start index (15 ints/frame) [sub_10002A634]
static constexpr size_t ENT_OFF_CUR_FRAME         = 52;         // int32_t current frame index in animation (DO NOT ZERO — freezes attack!)
static constexpr size_t ENT_OFF_TOTAL_FRAMES      = 56;         // int32_t total frames in current animation
static constexpr size_t ENT_OFF_ANIM_TICK         = 60;         // int32_t frame tick accumulator (+20/tick in sub_100161974 -> REAL attack speed!)
static constexpr size_t ENT_OFF_HIT_TRIGGER       = 64;         // int32_t hit trigger flag set by frame table (1=melee, 2/3=ranged, 4=special)
static constexpr size_t ENT_OFF_SLOW_DEBUFF       = 68;         // int32_t (2 = slowed: halves animTick to +10/tick)
static constexpr size_t ENT_OFF_HIT_FLASH_TMR     = 104;        // int32_t victim hit-flash timer (15 frames)
static constexpr size_t ENT_OFF_MAX_HP            = 112;        // int64_t (5072 - 4960)
static constexpr size_t ENT_OFF_CUR_HP            = 120;        // int64_t (5080 - 4960)
static constexpr size_t ENT_OFF_ATK               = 128;        // int64_t (5088 - 4960)
static constexpr size_t ENT_OFF_SCALE_X           = 140;        // float (1.0f = 0x3F800000)
static constexpr size_t ENT_OFF_SCALE_Y           = 144;        // float
static constexpr size_t ENT_OFF_UNIT_DEF_ID       = 248;        // int32_t (5208 - 4960)
static constexpr size_t ENT_OFF_GOLD_BOUNTY       = 256;        // int32_t (0x1460 - 0x1360) enemy kill gold bounty in Mode 3 [sub_100161974 @ 0x1001641b0]
static constexpr size_t ENT_OFF_STATUS_TYPE       = 260;        // int32_t (0=none, 1=burn, 2=poison, 3=stun, 4=slow, 6=freeze -> blocks attack!)
static constexpr size_t ENT_OFF_STATUS_TIMER      = 264;        // int32_t status duration frames [sub_1000CEF98]
static constexpr size_t ENT_OFF_PASSIVE_CD        = 272;        // int32_t unit special/passive attack cooldown (<=59 allows ult trigger in sub_10002A634)
static constexpr size_t ENT_OFF_KB_POWER          = 284;        // int32_t knockback power [sub_1000592E0 @ 0x10005C290]
static constexpr size_t ENT_OFF_KB_RESIST         = 288;        // int32_t knockback resistance / poise [sub_1000592E0 @ 0x10005C2DC]
static constexpr size_t ENT_OFF_ELEMENT           = 292;        // int32_t attribute (%100: 1=Scissors,2=Rock,3=Paper,7=All-Counter) [sub_1000592E0]

// Animation table & UnitDef table (live RAM tables in GameState)
static constexpr size_t GS_OFF_FRAME_HIT_BASE     = 309816;     // 0x4BA38: int32_t hitTrigger at GS + 309816 + 4*(15*curFrame + animStart) [sub_100161974]
static constexpr size_t FRAME_TABLE_MAX_INTS      = 100000;     // Safe bounds check for GS+309760..709760 frame table
static constexpr size_t GS_OFF_ANIM_TABLE         = 1374084;    // 52 bytes/spriteId: valid if [0] > 0 [sub_10002A634]
static constexpr size_t ANIM_TABLE_STRIDE         = 52;
static constexpr size_t GS_OFF_UNITDEF_TABLE      = 1472336;    // 0x167750: 272 bytes (0x110) per defId [sub_10002B53C]
static constexpr size_t UNITDEF_STRIDE            = 272;        // 0x110
static constexpr size_t UNITDEF_OFF_SPRITE_ID     = 0;          // EncryptedInt (vtable + 40 -> int32_t*)
static constexpr size_t UNITDEF_OFF_STAR_GRADE    = 96;         // 0x60: EncryptedInt (vtable + 40 -> 1..7 stars)
static constexpr size_t UNITDEF_SCAN_MAX          = 1000;       // Safe upper bound for live UnitDef scan

// Tower Turret / Bow Gunner (verified in sub_100062ADC & sub_100065870)
static constexpr size_t GS_OFF_PLAYER_TURRET_FIRE = 1380944;    // uint8_t (1 = firing continuously)
static constexpr size_t GS_OFF_ENEMY_TURRET_FIRE  = 1380945;    // uint8_t (0 = silence enemy turret)
static constexpr size_t GS_OFF_GUNNER_ARROWS      = 1405768;    // 0x157348: EncryptedInt (vtable + 16 -> int32_t* player arrows)
static constexpr size_t GS_OFF_ENEMY_ARROWS       = 1405800;    // EncryptedInt (vtable + 16 -> int32_t* enemy arrows)
static constexpr size_t GS_OFF_AUTO_BATTLE        = 1953024;    // uint8_t (1 = native Auto-Aim + Auto-Battle)
static constexpr size_t GS_OFF_TURRET_SPLIT_LV    = 2179504;    // 0x2141B0: EncryptedInt (vtable + 40 get, + 48 set; >=3 => 5-way spread!)
static constexpr size_t GS_OFF_TURRET_DMG         = 2179664;    // 0x214250: float player turret arrow ATK
static constexpr size_t GS_OFF_TURRET_FIRE_RATE   = 2179672;    // 0x214258: float fire-delay reduction (15.0 - val, clamped >= 2 frames)

// Mana, Cooldowns & Unit Limits
static constexpr size_t GS_OFF_PLAYER_MANA        = 1382984;    // 0x151A48: EncryptedFloat (vtable + 16 -> float*)
static constexpr size_t GS_OFF_ENEMY_MANA         = 1383000;    // 0x151A58: EncryptedFloat (vtable + 16 -> float*)
static constexpr size_t GS_OFF_PLAYER_MAX_MANA    = 1383016;    // 0x151A68: EncryptedFloat (vtable + 16 -> float*)
static constexpr size_t GS_OFF_UNIT_COOLDOWNS     = 1383056;    // 0x151A90: EncryptedInt[8] stride 16 (vtable + 48 set)
static constexpr size_t UNIT_COOLDOWN_SLOTS       = 8;
static constexpr size_t UNIT_COOLDOWN_STRIDE      = 16;
static constexpr size_t GS_OFF_SPAWN_COUNT        = 2307700;    // int32_t player spawned unit counter (cap 200)
static constexpr size_t GS_OFF_UNIT_SKILL_CDS     = 2366560;    // int32_t[7] stride 8: player unit active skill cooldowns [sub_10002A634]
static constexpr size_t GS_OFF_ENEMY_FREEZE_TMR   = 2384892;    // int32_t native enemy team freeze timer [sub_100064954]
static constexpr size_t GS_OFF_PLAYER_FREEZE_TMR  = 2384896;    // int32_t native player team freeze timer [sub_100064954]

// Hero / Gunner Mode Skills & Buffs (modes 33, 39, 41, 131)
static constexpr size_t GS_OFF_HERO_ENT_IDX       = 0x0024D4D0; // int32_t player Hero/Gunner entity index in modes 33/39/41/131
static constexpr size_t GS_OFF_SKILL_COOLDOWNS    = 2413792;    // int32_t[32] hero/gunner skill cooldowns
static constexpr size_t SKILL_COOLDOWN_INTS       = 32;
static constexpr size_t GS_OFF_SKILL_BUFF_FLAGS   = 2413840;    // uint8_t active player hero/gunner buff flags[heroIdx*20 + buffId]
static constexpr size_t GS_OFF_SKILL_BUFF_TIMERS  = 2413900;    // int32_t active player hero/gunner buff timers[heroIdx*80 + buffId*4]
static constexpr size_t HERO_BUFF_FLAG_STRIDE     = 20;         // verified sub_100049DBC L257
static constexpr size_t HERO_BUFF_TIMER_STRIDE    = 80;         // verified sub_100049DBC L258

// Special Skills: Active Table (GS + 0x1E129C + idx*8, 200 player + 200 enemy slots) & Star-Cap Definitions (GS + 1937960 + idx*96)
static constexpr size_t GS_OFF_SPEC_DEF_BASE      = 1937960;    // 0x1D9228: stride 96; EncryptedInt star cap at +0 (vtable + 40 get, + 48 set)
static constexpr size_t SPEC_DEF_STRIDE           = 96;
static constexpr size_t GS_OFF_SPEC_SKILL_BASE    = 1970780;    // 0x1E129C: struct { int32_t active; int32_t timer; } stride 8 [sub_10005FED8 / sub_100036F2C]
static constexpr size_t GS_OFF_ENEMY_SPEC_BASE    = 1972380;    // 1970780 + 200*8: enemy special skills/auras [sub_10005FED8 / sub_1000592E0]
static constexpr size_t SPEC_SKILL_SLOTS          = 200;
static constexpr size_t GS_OFF_GLOBAL_ADVANTAGE   = 2216224;    // int32_t: value 6 grants Ally +20% DMG / -20% DMG taken [sub_1000592E0]
// Verified Player Special Skill Indices (triplets T1/T2/T3 + Secret Ultra 93,94,99,100,101):
//   3/4/5 + 99   = Ally ATK +30% Aura         6/7/8 + 100   = Ally Move Speed +50% Aura
//   9/10/11      = Ally DEF Aura              12/13/14      = Enemy Curse (-20% ATK, +20% DMG Taken)
//   15..26       = Player Storms (Meteor, Lightning, GiantMeteor, Barrage, Blizzard, SkyStrike...)
//   27/28/29     = Infinite Turret Ammo       33/34/35      = Ally Bonus/Crit DMG Aura
//   45/46/47+101 = Turret Multi-Shot 1.5x     49/50/51      = Mana Regen Aura
//   55/56/57+93  = Enemy Kill Bounty Bonus    61/62/63 + 94 = Mana Leech / Drop Bonus on Kill
//   65/66/67     = Half Unit Cost/CD (0.5x)   68/69/70      = Double Unit Spawn (x2 per tap!)
//   71/72/73     = Free Zero-Mana Spawn       86/87/88      = Spawn Energy Shield Bubble
//   89/90/91/92  = Native Seal Enemy Spawn (blocks enemy tower spawning across star tiers!)

// Battle Player Deck Units (in-battle copy only — safe, does not touch persistent inventory at 1885264)
static constexpr size_t GS_OFF_BATTLE_DECK        = 1922120;    // 0x1D5448: BattleDeck[7] stride 184
static constexpr size_t BATTLE_DECK_SLOTS         = 7;
static constexpr size_t BATTLE_DECK_STRIDE        = 184;
static constexpr size_t DECK_OFF_UNIT_DEF_ID      = 4;          // int32_t HIDWORD(__dst[0])
static constexpr size_t DECK_OFF_ENCHANT          = 8;          // int32_t LODWORD(__dst[1])
static constexpr size_t DECK_OFF_LEVEL            = 60;         // int32_t HIDWORD(__dst[7]) (0..29)
static constexpr size_t DECK_OFF_GIANT_GRADE      = 76;         // int32_t HIDWORD(__dst[9]) (>=100 -> tier = val/100: 500 = Giant Tier 5!)
static constexpr size_t DECK_OFF_PET_ID           = 148;        // int32_t HIDWORD(__dst[18])
static constexpr size_t DECK_OFF_PET_LEVEL        = 152;        // int32_t LODWORD(__dst[19])

// cmd 108 param window extras (DeepSeek Mod, verified against 0x1000457E0..0x1000458CC):
//   0x229080 <- int32 @ GS+0x233154, 0x229090 <- int32 @ GS+0x245394 + 1, 0x229098 <- int32 @ GS+0x24479C
static constexpr size_t GS_OFF_CMD108_P4           = 0x233154;   // int32 plain, cmd 108 param index 6
static constexpr size_t GS_OFF_CMD108_P9           = 0x24479C;   // int32 plain, cmd 108 param index 9

// Raid / Team Battle record table (cmd 222 outbound p0 = record+0x00, 8B):
static constexpr size_t GS_OFF_RAID_RECORD         = 0x2454B8;   // RaidRecord[] base, stride 0xF0
static constexpr size_t GS_OFF_RAID_INDEX          = 0x245E18;   // int32 current record index
static constexpr size_t RAID_RECORD_STRIDE         = 0xF0;
static constexpr size_t RAID_RECORD_OFF_STG_SEQ    = 0x00;       // int64 sent as cmd 222 param[0]

// ---- Deep exploit wave (2026-12-17) ----
// cmd 108 param[3] = 10*GS[0x1FF490] + GS[0x1FF4A0] (both EncryptedInt, get16/set24)
static constexpr size_t GS_OFF_ADV_STAGE_CHAP      = 0x1FF490;
static constexpr size_t GS_OFF_ADV_STAGE_NUM       = 0x1FF4A0;
static constexpr size_t GS_OFF_ADV_EXPECT_BASE     = 0x1FF4B0; // EncryptedInt[3] stride 0x10: expected stage for p6 branch 0/1/2
static constexpr size_t GS_OFF_ADV_EXPECT_STRIDE   = 0x10;
// cmd 108 extra window slots (p4/p5 are bytes, p7/p8 int32)
static constexpr size_t GS_OFF_ADV_WIN_SLOT4       = 0x228C8C;  // p4 = byte ^ 1
static constexpr size_t GS_OFF_ADV_WIN_SLOT5       = 0x22F554;  // p5 = byte
static constexpr size_t GS_OFF_ADV_WIN_SLOT7       = 0x233208;  // p7 = (int != 0)
static constexpr size_t GS_OFF_ADV_WIN_SLOT8       = 0x245394;  // p8 = int + 1
// mode 106 (Team Battle) cmd 236 params p1/p2
static constexpr size_t GS_OFF_TEAM_FIELD_A         = 0x246024;
static constexpr size_t GS_OFF_TEAM_FIELD_B         = 0x2460DC;
// mode 104 (Raid) cmd 222 record extra fields (record = GS+0x2454B8 + idx*0xF0)
static constexpr size_t RAID_RECORD_OFF_STAGE       = 0x04;
static constexpr size_t RAID_RECORD_OFF_LEVEL       = 0x08;
static constexpr size_t RAID_RECORD_OFF_LIMIT       = 0x0C;
static constexpr size_t RAID_RECORD_OFF_CHKSUM      = 0xE4;
// checksum helper used by cmd 222/236/304/278: int32 (void *gs, int64_t val)
static constexpr uintptr_t RVA_CHECKSUM             = 0x00036B14;
// star grid: star = base + 0x370*type + 0x2C*(stage/10) + 4*(stage%10)
static constexpr size_t GS_OFF_STAR_GRID            = 0x1DF378;
static constexpr size_t STAR_GRID_TYPE_STRIDE       = 0x370;
static constexpr size_t STAR_GRID_CHAP_STRIDE       = 0x2C;

// outbound frame builder/sender (C, not hookable under the no-Substrate rule, but callable):
//   RVA_FRAME_SEND(int cmd, void *params, int len)  -> frames + obfuscates + CFSocketSendData
static constexpr uintptr_t RVA_FRAME_SEND        = 0x001A8D48;
// 1-byte session sequence stamped into every outgoing payload (payload[2] on the wire)
static constexpr size_t GS_OFF_NET_SEQ           = 0x22965C;

// Last outgoing wire frame. Built by sub_1001A8D48, shipped by CFSocketSendData in
// sub_1001A8990 (the game does NOT use ClinetConnector::Send - that class is dead code).
//   +0x00 u32 length of payload      +0x04 payload (cmd int16 LE + params, XOR-obfuscated)
// MARK: offsets are module RVAs, resolve with resolveAddress().
static constexpr size_t MOD_OFF_TX_LEN             = 0x6531B8;   // u32
static constexpr size_t MOD_OFF_TX_PAYLOAD         = 0x6531BC;   // payload bytes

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
