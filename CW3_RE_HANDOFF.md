# CW3Client — Complete Reverse Engineering & Handoff Dossier (Cartoon Wars 3 iOS arm64)

> **Target Binary:** `com.gamevil.cartoonwars3.ios.apple.global.normal` (v201, iOS arm64 Mach-O, decrypted `cryptid=0`, ImageBase `0x100000000`)
> **IDA Database:** `Q:\CW3_dump\extracted\Payload\CW3.app\CW3.i64`
> **Repo & CI:** `https://github.com/Mobimi/cw3-mod` (GitHub Actions macOS Theos auto-builds standalone No-Substrate `.dylib` for ESign + rootful/rootless `.deb`, verifies zero `CydiaSubstrate` dependency)
> **Latest Green Commit:** `0692668` (CI Run `48221867571`, Artifact ID `16245128457`)

---

## 1. Hard Architectural Constraints (DO NOT VIOLATE)
1. **100% No-Substrate / Pure Objective-C Runtime Swizzling** — ZERO `CydiaSubstrate.framework`, ZERO `MSHookFunction`, ZERO `__TEXT` patching. Must work on jailed iOS 18.x sideloaded via ESign (`@executable_path/Frameworks/CW3Client.dylib`) AND Jailbreak (`.deb`).
2. **Safe Memory Access Only** — Always use `CW3Offsets::safeRead<T>` / `safeWrite<T>` (`vm_read_overwrite` / `vm_write`) so bad pointers never crash the app.
3. **User Preferences**:
   - User does **NOT** want AFK auto-farm bots, anti-cheat/jailbreak bypasses, or ad/popup blockers.
   - Keep all reward/gold/score/drop boosters grouped inside the **`Buff Best`** tab.
   - Never fake or promise purely server-computed rewards (lobby upgrade crystal rewards, daily quest rewards, post-battle wheel `rwdtype`, direct lobby wallet writes, gacha rates).

---

## 2. Live-Device Verification Results (iPhone, iOS 18.4.1, Account `vid=173500816`)
| Feature / Mode | Status | Observed Proof / Notes |
|---|---|---|
| **Adventure > Map (`Mode 3`, `cmd 108`) Gold** | **PROVEN WORKING (+8,000 REAL GOLD!)** | `+4,765`, `+5,634`, and **`+8,000`** credited to real server lobby `money`! Going way over stage cap (e.g. `9.9M`) causes server to silently credit `+0`. Exact upper ceiling above `8,000` on Stage 200 not yet maxed out (test `10K / 12K / 15K / 20K`). |
| **Siege Score (`Mode 23 / 39 / 41`)** | **PROVEN WORKING!** | User confirmed score boost worked in **Siege** on build `0692668`. |
| **Team Battle & Raid Score** | **NOT YET HOOKED (NEXT TASK!)** | User confirmed score did **NOT** boost in **Team Battle** or **Raid**. Likely uses different `battleMode` (`104`=`cmd 222`, `106`=`cmd 236`, `22`=`cmd 102`, or `131`/`24`) and/or different score offsets (`0x245E18`, `0x2454B8`, `0x245498`, `0x246024`, `0x2460DC` — see Section 5 below!). |
| **Gunner Mode (`Mode 33`, `cmd 278`)** | **PROVEN WORKING (+1 Drop)** | `Drop +1` passed 3/3 matches (`result=0`), credited `+1,800..+2,112` real gold + Gunner pieces. `Drop +20` caused server `result != 0` (0 rewards). Gunner does **NOT** return `crystal` (`Drops[1]` is auto-filtered out in Mode 33). |
| **Mode 23 (`cmd 102` -> `Case 103`) Crystal (`Drops[1]`)** | **WIRED, UNTESTED ON DEVICE** | Only mode in the entire binary where client sends `Drops[1]` (`0x21D0A0`) AND server response `Case 103` returns `money`, `crystal`, `score`, `clist`. Needs real-device test with `[NET][SVR]` log. |
| **Combat / Turret / Army / Hidden Buffs** | **WORKING** | `GS_OFF_SPEC_SKILL_BASE` fixed to `0x1E129C` (was shifted `+64` bytes before `232d597`); Hit-Safe Attack Speed, 60/120 FPS, Game Speed 1-10x, 7★ Unit Swap, Giant Tier 5, Hero/Gunner `inBattle` (`0x24D4D0`), Full Buff Ẩn (`93..101`), Enemy Curse (`14`), Seal Enemy Spawn (`89..92`) all verified. |

---

## 3. Complete Verified Function RVAs (`CW3.i64`, base `0x100000000`)
| Symbol / Role | RVA | Signature / Notes |
|---|---|---|
| `StateManager::update` | `0x001A98D4` | `void (*)(void *stateMgr, float dt)` — used for Game Speed extra ticks |
| `StateManager::getFps` | `0x001A9934` | `int (*)(void *stateMgr)` |
| `GameState::update` | `0x0003E124` | Main battle update + end-of-battle packet dispatcher (`switch @ 0x10003E2FC`) |
| `GameState::getFps` | `0x0003DEFC` | Reads `GS + 152` (`GS_OFF_REQ_FPS`) |
| `GameState::sendNetCmd` | `0x00024EDC` | `void* (*)(void *gs, int cmdId)` — serializes `GS + 0x229050..0x229098` via `sub_1001A8B40` (4B `int32`) / `sub_1001A8BA4` (8B `int64`) |
| `GameState::spawnPlayerUnit` | `0x0002B53C` | `int64_t (*)(void *gs, int32_t slotPlus4, int32_t mode)` |
| `GameState::spawnEnemyUnit` | `0x0002DAB0` | Spawns enemy units + tracks stage bounty/counters |
| `GameState::useSkill` | `0x00049DBC` | `void (*)(void *gs, int32_t entIdx, int32_t skillIdx)` (Hero/Gunner modes `33/39/41/131`) |
| `GameState::updateEntity` | `0x0004AE28` | Entity loop + in-battle loot pickup switch (`jpt_100052C3C` cases `0..9`) |
| `GameState::useSpecialSkill` | `0x0005FED8` | Activates special skill in `GS + 0x1E129C` |
| `GameState::getBattleGold` | `0x0003C488` | `int64_t (*)(void *gs)` — 8-slot salted `int64_t` (Mode `23` 64-bit Score, Mode `39/41` Score) |
| `GameState::setBattleGold` | `0x001663D8` | `void* (*)(void *gs, int64_t val)` — full 64-bit salted writer (`GS + 0x2453E0` salt array) |
| `GameState::initBattleGoldSalt` | `0x00029B98` | Initializes `GS + 0x2453E0` salt (`[217..343]`) |
| `GameState::calcChecksum` | `0x00036B14` | `int32_t (*)(void *gs, int64_t val)` — packet checksum helper |
| `NetResponse::dispatch` | `0x0017686C` | Main server JSON response dispatcher (`switch @ 0x10017693C`, 139 cases) |
| `BattleCombat::onDeath` | `0x00161974` | Enemy death handler: Mode 3 kill gold (`0x1001641b0`), Mode 33 kill count (`0x100164840`), Mode 39/41 score (`0x100164a24`), Mode 23 score (`0x10016586c`) |
| `VictoryScreen::render` | `0x00114630` | Displays post-battle gold (`0x10011c30c`), drops (`0x10011ad88`), Mode 39/41 score (`0x100118c44`) |
| `ObjC Hooks` | Runtime | `BrickKeeperAppDelegate::applicationDidFinishLaunching:`, `bzGameMainView::mainLoop` (`stateManager` ivar at `+0x1b0`), `bzAniSprite::update:` (`loop` ivar at `+0x2c`), `ClinetConnector::Send:length:`, `ClinetConnector::OnError`, `+NSJSONSerialization::JSONObjectWithData:options:error:` |

---

## 4. Verified GameState (`GS`) & Entity Struct Offsets
*(Full list in `src/CW3Offsets.h` — key offsets summarized below)*

### Core & Telemetry
- `StateManager + 80` (`0x50`): `GameState*`
- `GS + 56` (`0x38`): `int32_t sceneId` (previous/current scene; `2`=Lobby, `68`=Battle, `26`/`35`=Loading)
- `GS + 60` (`0x3C`): `int32_t battleMode` (`3`/`24`=Adventure Map, `23`=Plunder/Siege/Endless, `33`=Gunner, `39`/`41`=Raid/Siege/Rank, `104`/`106`=Team Battle/Dungeon?, `131`=Hero, `132`=Infinite Tower)
- `GS + 80` (`0x50`): `float worldScale` (Camera Zoom)
- `GS + 148` / `152`: `int32_t curFps` / `reqFps` (30 / 60 / 120 FPS)
- `GS + 0x1DCC98`: `int32_t playtimeFrames` (sent as `input_playtime` in `cmd 108` & `cmd 304`)
- `GS + 0x229050..0x229098`: `int64_t netParams[10]` (outgoing packet parameter buffer for `sendNetCmd`)

### Economy, Score & Drops
- `GS + 0x1DF348`: `EncryptedInt` (`vtable+16 getPtr`, `vtable+24 set` -> `sub_100321688` shadow store) — Adventure Map (`Mode 3`) stage clear base bonus gold
- `GS + 0x1DF358`: `EncryptedInt` (`vtable+16 getPtr`, `vtable+24 set`) — Adventure Map (`Mode 3 & 24`) in-battle earned kill gold
- `GS + 0x2453E0`: `int64_t[10]` salt `[217..343]` for `sub_10003C488` / `sub_1001663D8`
- `GS + 0x21D068`: `EncryptedInt64` (`vtable+16 getPtr`, `vtable+24 set`) — Mode 23 secondary score/gold (serialized as 4-byte `int32_t` in `cmd 102` `param[4]`, **clamp `<= 2,000,000,000`!**)
- `GS + 0x21D090..0x21D0D0`: `EncryptedInt[5]` stride `16` (`vtable+40 getPtr`, `vtable+48 set`):
  - `[0]` `0x21D090`: Gold Box (sprite `249`, native pickup `+100`)
  - `[1]` `0x21D0A0`: **Crystal** (sprite `250`, native `+1` — ONLY returned by server in Mode 23 `Case 103`, NOT in Gunner Mode 33!)
  - `[2]` `0x21D0B0`: Drop #3 (sprite `252`)
  - `[3]` `0x21D0C0`: Drop #4 (sprite `624`)
  - `[4]` `0x21D0D0`: Gunner Piece (sprite `215` — Mode 33 `cmd 278`)
- `GS + 0x21D0F8`: `int32_t` Mode 23 wave/kills (`cmd 102` `param[5]`)
- `GS + 0x24D6D8`: `int32_t` Mode 39/41 HUD & Victory screen score display
- `GS + 0x24F01C`: `int32_t` Infinite Tower (`Mode 132`) current floor
- `GS + 0x24E3CC`: `int32_t` Gunner (`Mode 33`) target kill count (included in `cmd 278` checksum — do not corrupt)

### Combat, Entities & Buffs
- `GS + 0x1360` (`4960`): `Entity[600]`, stride `0x198` (`408` bytes):
  - `+0` active (`u8`), `+4/+8/+16` posXYZ (`f32`), `+20` type (`1`=Unit, `2`=Arrow, `3`=Proj, `4`=Tower, `18`=Gunner), `+28` team (`1`=Ally, `0`=Enemy)
  - `+36` animState (`0`=idle, `4`=skillAtk, `5`=normalAtk), `+40` animStart, `+52` curFrame, `+56` totalFrames, `+60` animTick, `+64` hitTrigger, `+68` slowDebuff
  - `+112` maxHP (`i64`), `+120` curHP (`i64`), `+128` ATK (`i64`), `+140/+144` scaleXY (`f32`), `+248` unitDefId (`i32`), `+256` enemy kill gold bounty (`i32`), `+260/+264` statusType/Timer (`6`=Freeze), `+272` passiveCD, `+284` kbPower, `+288` kbResist
- `GS + 0x4BA38` (`309816`): frame hitTrigger lookup `GS + 309816 + 4*(15*curFrame + animStart)` (used by Hit-Safe Attack Speed)
- `GS + 0x1E129C` (`1970780`): `SpecialSkillActive[400]` `{int32_t active; int32_t timer;}` stride `8` (size `0xC80`). **NOTE:** `0x1E12DC` was an old `+64B` bug — `0x1E129C` is 100% verified!
  - Key Player Spec IDs: `5/99` ATK+30%, `8/100` SPD+50%, `11` DEF, `14` Enemy Curse (-20% ATK / +20% DMG taken), `15..26` 12 Storms, `27` Inf Ammo, `35` Crit, `45/101` Turret Multi-Shot 1.5x, `51` ManaRegen, `57/93` Kill Bounty, `63/94` Mana Leech, `67` Half Cost/CD, `68` Double Spawn, `71` Zero Mana Spawn, `86` Spawn Shield, `89..92` Seal Enemy Spawn.
- `GS + 0x1D9228` (`1937960`): `SpecDef` table stride `96` (`+0` EncryptedInt star cap, `vtable+40/+48`)
- `GS + 0x24D4D0`: `int32_t heroEntIdx` (player entity index in Hero/Gunner modes `33/39/41/131`)
- `GS + 0x1D5448` (`1922120`): `BattleDeck[7]` stride `184` (`+4` defId, `+8` enchant, `+60` level `0..29`, `+76` giantGrade `500`=Tier 5, `+148` petId, `+152` petLevel)
- `GS + 0x167750` (`1472336`): `UnitDef` table stride `272` (`+0` spriteId, `+96` starGrade `1..7`)

---

## 5. Complete Client->Server Battle Reward Packet Map (63 Total Commands Audited)
| Battle Mode | Cmd Sent | Call Site in `CW3.i64` | Outgoing Payload (`0x229050+`) & Width | Server Response Case & Keys | Mod Status |
|---|---|---|---|---|---|
| **3 & 24** (Adventure > Map) | **`cmd 108`** (`0x6C`) | `0x1000458d8` (Win) / `0x1000437c0` (`cmd 102`, Lose) | `p[0]=win(1/2)`, **`p[1]=*(0x1DF358)+*(0x1DF348)` (4B gold)**, `p[2]=*(0x1DCC98)` (playtime), `p[3]=10*0x1FF490+0x1FF4A0`, `p[4..9]`, + 8B session token `GS+0x235D10` | **`Case 109`** (`0x1001848c8`): `input_gold`, `goldup`, `input_playtime`, `input_stage`, `rwdtype`, `rwvalue`, `game:{money,crystal,...}` | **WORKING (+8,000 verified!)** — test higher caps (`10K/12K/15K`) |
| **23** (Plunder/Siege/Endless) | **`cmd 102`** (`0x66`) + `cmd 122` | `0x10003f4a8` | `p[0]=2`, **`p[1]=sub_10003C488` (8B `int64_t` Score!)**, `p[2]=Drops[0]` (4B GoldBox), **`p[3]=Drops[1]` (4B Crystal!)**, `p[4]=*(0x21D068)` (4B!), `p[5]=*(0x21D0F8)`, `p[6]=Drops[2]`, `p[7]=Drops[3]`, `p[8]=cksum(p[1])`, `p[9]=2*(*(0x21D170))+42` | **`Case 103`** (`0x10017ec18`): **`money`, `crystal`, `score` (`longLongValue`), `clist`** | **Wired (Score up to 9.99B + Crystal)** |
| **33** (Gunner Stage) | **`cmd 278`** (`0x116`) | `0x1000439b8` | `p[0]=stage`, `p[1]=win`, `p[2]=0x24AE5C`, `p[3]=0x24E3CC` (kills), `Drops[0..4]`, `cksum(0x24E3CC+sum(Drops))*100+rand` | **`Case 279`** (`0x10017a590`): `result`, `gold`, `money`, `piece`, `ismed`, `isgold` (NO `crystal`!) | **WORKING (`Drop +1` 3/3 pass)** |
| **39 & 41** (Siege / Hero Rank) | **`cmd 274`** (`0x112`) | `0x100017e6c` / `0x100042134` | `p[0]=idx`, **`p[1]=sub_10003C488` (4B `int32_t` Score!)**, `p[2]=0x24D6B0`(M39)/`0x24D6E0`(M41), `p[3]=cksum(p[1])`, `p[4]=0/1`, `p[5]=0/card` | **`Case 275`** (`0x10017a070`): `result`, `score1..score6` | **WORKING (Siege confirmed!)** |
| **104** (`0x68`) — **CHECK FOR TEAM BATTLE / RAID!** | **`cmd 222`** (`0xDE`) | `0x100042730` & `0x10004544c` | `p[0]=*(0x2454B8)` (8B via `sub_1001A8BA4`!), `p[1]=*(0x245E18)` (or `0x2454C0/BC/C4/59C` + `cksum` @ `0x1000453b4..0x10004544c`!), `p[2]=*(0x245498)` | **`Case 223`** (`0x10017ede8`): `result`, `mlist` | **TODO — Inspect in `CW3.i64`!** |
| **106** (`0x6A`) — **CHECK FOR TEAM BATTLE / RAID!** | **`cmd 236`** (`0xEC`) | `0x1000454b8` | `p[0]=...`, `p[1]=*(0x246024)`, `p[2]=*(0x2460DC)`, `p[3]=...` (`0x100045454..0x1000454b8`) | **`Case 237`** (`0x1001796fc`): `result`, `type`, `count` | **TODO — Inspect in `CW3.i64`!** |
| **132** (`0x84`) (Infinite Tower) | **`cmd 304`** (`0x130`) | `0x100017f30` / `0x10004371c` | `p[0]=1`, `p[1]=*(0x24F01C)` (floor), `p[2]=clearedFloor`, `p[3]=*(0x1DCC98)`, `p[4]=cksum(p[1]+p[2]+p[3]+1)` | **`Case 305`** (`0x10017e65c`): `result`, `floor`, `poss_floor`, `money`, `getmoney` | `inBattle` + floor display supported |
| **Lobby Claim** (`scene == 2`) | **`cmd 306`** (`0x132`) | `0x100136d00` | 0 params (server-computed) | **`Case 307`** (`0x10017e7dc`): `result`, `money`, `crystal`, `p_money`, `p_crystal` | Server-authoritative (cannot spoof) |
| **Other Mode (`cmd 98`)** | **`cmd 98`** (`0x62`) | `0x1000408f0` | `0x248A98`, `0x248B50`, `0x2486C5`, `0x2486CC` | **`Case 99`** (`0x100184a7c`): `result`, `vid`, `nickname`, `score`, `rarecomb`, `townlev`, `plist` | **TODO — Check if this is Team Battle / Raid!** |

### All 19 Server Response Cases Returning `crystal` (Exhaustive Audit of `sub_10017686C`)
`Case 47, 49, 51, 57, 101, 103 (Mode 23!), 117, 129, 131, 175, 207, 229, 243, 257, 259, 261, 265, 287, 307 (Lobby claim)`.
Only **`Case 103` (`cmd 102`, Mode `23`)** takes client-reported in-battle drops (`Drops[1]` = `0x21D0A0`) and returns `crystal`. All other 18 cases are server-authoritative (purchases, upgrades, gacha, login sync, mail/passive claim).

---

## 6. Immediate Next Tasks for Claude
1. **Enable Score Boost for Team Battle & Raid (User's #1 Request):**
   - Inspect **`cmd 98`** (`0x1000407e0..0x1000408f4` -> `Case 99` returns `score`!), **`cmd 222`** (`0x100042680..0x100042734` & `0x100045380..0x100045450`, `Mode 104`), and **`cmd 236`** (`0x100045454..0x1000454bc`, `Mode 106`) in `CW3.i64` to find the exact `battleMode` IDs, score offsets, and checksum/serialization width (`sub_1001A8B40` 4B vs `sub_1001A8BA4` 8B) for **Team Battle** and **Raid**.
   - Check `Debug` tab logs from the user when entering Team Battle & Raid to confirm their exact `battleMode` numbers.
2. **Raise Adventure > Map Gold Cap Presets:**
   - Since **`8,000` PASSED** and credited real gold on the user's iPhone, add higher probe presets (`8,000 | 12K | 15K | 20K`) or a slider so the user can find the exact max ceiling of Stage 200 (checking `[NET][SVR] inGold=... money=...`).
3. **Verify `Mode 23` Crystal (`Drops[1]`) on Real Device:**
   - Check `[NET][SVR]` log in `Mode 23` (`Case 103`) to see whether Gamevil's server credits real `crystal` from `Drops[1]` (`0x21D0A0`).

---

## 7. Build & CI Notes
- Push to `origin/main` triggers `.github/workflows/build.yml` on `macos-latest` (~60s).
- Artifact `CW3Client-iOS-arm64` contains:
  - `CW3Client.dylib` (standalone arm64 No-Substrate for ESign)
  - Rootful `.deb` and Rootless `.deb` (Dopamine/Jailbreak)
- Workflow step `Verify Mach-O arm64 & zero CydiaSubstrate dependency` runs `otool -L` and fails CI if `CydiaSubstrate` ever sneaks in.
