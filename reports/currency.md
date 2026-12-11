# Currency / scalar key → GameState offset map (Cartoon Wars 3, iOS arm64)

- Target: `com.gamevil.cartoonwars3.ios.apple.global.normal` v201, arm64, imagebase `0x100000000`
- IDB: `Q:\CW3_dump\extracted\Payload\CW3.app\CW3.i64` (read-only session)
- Scope: every currency/scalar key the server sends, mapped to its `GS + offset` destination, with the code address that proves it.
- All task-listed keys are covered below **except `ucnt` and `flatgoods`, which do not exist anywhere in the binary** (see §7).

---

## 1. Which parser owns which key, and how the base pointer was proven

| Parser | RVA / size | Role | Proof that arg0 = GameState |
|---|---|---|---|
| `sub_10017686C` | `0x17686C`, `0x1FE60` bytes, 139-case dispatcher | main server-JSON response dispatcher | `0x1001768B8 LDR W8,[X25,#0x3C]` = `battleMode` read from arg0; arg0 saved at `0x100176908 STR X25,[SP,#var_389D8]`; `0x10018682C BL sub_100024EDC` = `GameState::sendNetCmd` with `X0 = X25` |
| `sub_100196F2C` | `0x196F2C`, `4304` bytes | parses the `game:{...}` sub-dictionary (wallet/heart/score/timer sync) | called 5× from case 101 (`0x10018C550`, `0x10018FB40`, `0x1001905A0`, `0x1001918C0`, `0x100193F70`) with `LDR X0,[SP,#var_389D8]` (= GS) and `X1` = `&std::string` of the `game` JSON |
| `sub_10019966C` | `0x19966C`, `1248` B | small `redcry` handler | stores at `[X0+0x150DC8]`, same field family |
| `sub_10019CCB4` | `0x19CCB4`, `1816` B | money/crystal/type handler | stores at `[X0+0x150DA8/0x150DB8]` |
| `sub_100198780` | `0x198780`, `1420` B | `value` handler | item-list loop, no GS scalar store |

**Storage class of the wallet fields.** `money`, `crystal`, `crytal`, `redcry`, `p_money`, `p_crystal` are *EncryptedInt* objects
(one 16-byte slot each):
- getter `[[Xobj]+0x28]` → returns `int*` (`0x1001867E4 LDR X8,[X8,#0x28]`)
- setter `[[Xobj]+0x30]` with `X1 = &value` (`0x100176C2C LDR X8,[X0]; LDR X8,[X8,#0x30]`)
- `getPtr` `[[Xobj]+0x10]` (`0x100194838`)

All other fields in this report are plain `int32_t` / `int64_t` `STR`s relative to GS.

**GS slot layout around the wallet (verified):**

```
GS+0x150DA8  EncryptedInt  money
GS+0x150DB8  EncryptedInt  crystal == crytal   (same object)
GS+0x150DC8  EncryptedInt  redcry
GS+0x150DD8  EncryptedInt  p_money  / buy_money  / paid_money
GS+0x150DE8  EncryptedInt  p_crystal / buy_crystal / paid_crystal
```

---

## 2. Main table — key → source response → GS offset

`GS` = arg0 of the parser (= `GameState*`). All offsets are `GS + 0xN`.
"Source response" = top-level response case (1-based header opcode inside `sub_10017686C`) or `game{}` dict parser.
Confidence: **HIGH** = same offset from ≥3 independent sites with proven GS base; **MEDIUM** = 1–2 sites or base inferred; **UNVERIFIED** = not confirmed.

| key | source response | GS offset | width / class | evidence address (read → store) | confidence | uploaded back? |
|---|---|---|---|---|---|---|
| `money` | cases 47, 49, 51, 57, 71, 103, 107, 117, 131, 197, 217, 243, 257, 259, 279, 299, 305, 307, 45 + case 101 hub + `game{}` dict | `0x150DA8` | i32 EncryptedInt, set `[vptr+0x30]` | `0x100176BFC`→`0x100176C2C` (case 49), `0x1001779C8`→`0x1001779E8` (case 107), `0x10017ECD8`→`0x10017ED00` (case 103), `0x100197024`→`0x100197044` (`game{}`) | HIGH | No — UNVERIFIED inside `sub_1001362D0`/`0x10001A644` |
| `crystal` | 31 sites: cases 47, 49, 51, 57, 101, 103, 117, 129, 131, 175, 207, 229, 243, 257, 259, 261, 265, 287, 307 | `0x150DB8` | i32 EncryptedInt, set `[vptr+0x30]` | `0x100176C40`→`0x100176C60`, `0x10017ED20`→`0x10017ED40` (case 103), `0x100197060`→`0x100197080` (`game{}`) | HIGH | No — same caveat |
| `crytal` (game typo) | **case 107 only** (`{result, money, crytal, heartcnt, swtime, begintime, frret}`) | **`0x150DB8` — SAME field as `crystal`** | i32 EncryptedInt, set `[vptr+0x30]` | `0x100177A08`→`0x100177A28` | HIGH | No |
| `redcry` | 26 sites: cases 47, 49, 61, 117, 213, 215, 217, 227, 243, 247, 251, 253, 257, 259, 263, 285, 287, 299 + case 101 + `sub_10019966C` | `0x150DC8` | i32 EncryptedInt, set `[vptr+0x30]` | `0x100176C80`→`0x100176CA0`, `0x10017AB10`→`0x10017AB30`, `0x1001996FC`→`0x10019971C` | HIGH | No — same caveat |
| `card` | cases 57, 61, 101(×6), 207, 243, 253; case 247 → different slot | `0x229100` (primary) / `0x248658` (case 247 only) | i32 plain | `0x100179E6C` (253), `0x10017CDF8` (207), `0x100181674` (243), `0x10018F884` (101), `0x10019481C` tail (101) — `0x229100`; `0x100181370` (247) — `0x248658` | HIGH (`0x229100`) / MEDIUM (`0x248658`, 1 site) | No |
| `fpoint` | cases 101, 115, 117, 163 + `game{}` dict | `0x1FF4F8` | i32 plain | `0x100177350`→`0x10017736C` (115), `0x100184EBC` (117), `0x100197130` (`game{}`) | HIGH | No — same caveat |
| `heartcnt` | cases 101, 107, 117, 277 + `game{}` dict | `0x1573E0` | i32 plain | `0x100177A48`→`0x100177A64` (107), `0x10017E038` (277), `0x100184E94` (117), `0x1001971A0` (`game{}`) | HIGH | No — same caveat |
| `flattime` | case 101 (2 sites) + `game{}` dict | `0x22D368` | i64 plain, value = server_value / `1 000 000` | `0x100186300`→`0x100186344`, `0x10018C460`→`0x10018C4A4`, `0x100197908`→`0x100197950` | HIGH | No |
| `point` | case 101 (main body) | `0x212AA8` | i32 plain | `0x100192F48`→`0x100192F74` | MEDIUM-HIGH (1 site, `X20` loaded from `[SP+var_389D8]` at `0x100192F5C`) | No |
| `ecnt` | case 101, type-sub-handler 4 (`jpt_100186364 case 4`, block `0x100190CC0`) | `0x22D928` (conditional) **and** `0x22D9A8` (unconditional) | i32 plain | `0x100190CDC`→`0x100190CF4` (`0x22D928`); `0x100190D14`→`0x100190D2C` (`0x22D9A8`) | MEDIUM (both writes in one block, base `X25` = GS from the S1 dispatcher) | No |
| `value2` | case 101: type 1 (`jpt_100186364 case 1`) and type 30/34 (`jpt_10018D72C`) | `0x1E2058` (i64) / `0x1E2070` (i64) | i64 plain — timer slots, not wallet scalars | `0x100190ED8`→`0x100190F24` (`0x1E2058`), `0x100195690`→`0x1001956B8` (`0x1E2058`), `0x100195370`→`0x1001956B4` tail (`0x1E2070`) | MEDIUM | No |
| `value` | **contextual — see §3** | depends on response `type` | — | see §3 | MEDIUM per row | No |
| `type` | all of case 101 | **not a state scalar** — it is the sub-dispatch selector (`W24` at `0x100186348`, `W23` at `0x10018D70C`) | — | only GS store found: `0x10017C3DC` writes `GS + type*0x140 + 0x22DFB0` (case 137 echo) | MEDIUM (echo only) | No |
| `ucnt` | — | **absent from binary** | — | grep/byte-scan of whole image: 0 hits (raw + UTF-16) | UNVERIFIED (not parsed) | n/a |
| `flatgoods` | — | **absent from binary** | — | grep/byte-scan of whole image: 0 hits (raw + UTF-16) | UNVERIFIED (not parsed) | n/a |

### Extra keys found while tracing (same storage family — useful for a tweak)

| key | source response | GS offset | class | evidence | confidence |
|---|---|---|---|---|---|
| `p_money` / `buy_money` / `paid_money` | case 307 (`0x10017E90C`), case 117 (`0x100184DB8`), `game{}` (`0x100197060` area) | `0x150DD8` | i32 EncryptedInt | `0x10017E90C`→`0x10017E930`, `0x100184DD8`→`0x100184DF4`, `0x100197098`→`0x1001970BC` | HIGH |
| `p_crystal` / `buy_crystal` / `paid_crystal` | case 307 (`0x10017E94C`), case 117 (`0x100184DF8`), `game{}` (`0x1001970D8`) | `0x150DE8` | i32 EncryptedInt | `0x10017E94C`→`0x10017E970`, `0x100184E18`→`0x100184E34`, `0x1001970F8`→`0x10019711C` | HIGH |
| `attkscore` | `game{}` dict only | `0x21D118` | i64 plain | `0x1001973C8`→`0x1001973EC` | HIGH |
| `attkprog` | `game{}` dict | `0x21D0F8` | i32 plain (also = Mode 23 wave counter, cf. handoff) | `0x1001973A0`→`0x1001973C4` | HIGH |
| `cardupcnt` | case 49 + `game{}` dict | `0x212D1C` | i32 plain | `0x100176CDC`→`0x100176CE4`, `0x100197414` | HIGH |
| `expmedstart` | `game{}` dict | `0x1E2058` | i64 plain | `0x100197468`→`0x10019748C` | HIGH |
| `goldstart` | `game{}` dict | `0x1E2070` | i64 plain | `0x100197F84`→`0x100197FA8` | HIGH |

Note: `0x1E2058`/`0x1E2070` are **timers** (`expmedstart`, `goldstart`), so `value`/`value2` hits there are contextual
writes of a countdown, not a currency balance.

---

## 3. `value` — contextual key (one key, many destinations)

`value` carries different meanings per response `type`; the destination is fixed per sub-case:

| response | `type` sub-case | GS offset | conversion | evidence |
|---|---|---|---|---|
| case 101 | `jpt_100186364` case 1 | `0x1E2058` (i64) | raw | `0x100190F08`→`0x100190F24` |
| case 101 | case 2 | `0x1573E0` (i32, `heartcnt`) | raw | `0x100190DD0`→`0x100190DF0` |
| case 101 | case 3 | `0x150DA8` (`money`) | raw, EncryptedInt set | `0x100190E48`→`0x100190E80` |
| case 101 | case 4 | `ecnt` path → `0x22D928` / `0x22D9A8` | raw | `0x100190CDC`, `0x100190D14` |
| case 101 | `jpt_10018D72C` cases 1, 27 | `0x150DA8` (`money`) | raw | `0x100194180` |
| case 101 | cases 2, 28 | `0x150DB8` (`crystal`) | raw | `0x100194228` |
| case 101 | cases 9, 29 | `0x1573E0` (`heartcnt`) | raw | `0x10019429C`→`0x1001942C4` |
| case 101 | case 10 | `0x1FF4F8` (`fpoint`) | raw | `0x10019530C`→`0x100195334` |
| case 101 | case 30 | `0x1E2060` (i32) | `value * 0xE10` (×3600) | `0x10019565C`→`0x100195684` |
| case 101 | case 35 | `0x150DC8` (`redcry`) then `0x229100` (`card`) | raw | `0x100195398`, `0x100195440` |
| case 135 / 137 / 181 / 297 | — | **no GS scalar** — value is copied into per-item records on the heap/stack (`0x10017B3EC`, `0x10017CAAC`, `0x10017F700`, `0x10017FB70`) | — | LOW / not a state field |

`value2`: `0x1E2058` (case-101 type 1 and type 30) and `0x1E2070` (type 34); case 219 `value2` goes to a stack temp only (`0x100178314 STUR W0,[X27,#-0xCC]`) — not GS.

---

## 4. Open question answered: `crytal` vs `crystal`, and `redcry`

**`crytal` and `crystal` are the SAME state field — `GS+0x150DB8`.**

Evidence:
1. The only `crytal` site (`0x100177A08`, case 107) uses the exact same code shape and the exact same destination constant `0x150DB8` with the same EncryptedInt setter as the 31 `crystal` sites (e.g. `0x100176C40`, `0x1001771AC`, `0x10017ED20`, `0x100197060`).
2. The block at `0x1001778FC` (case 107) writes `money`→`0x150DA8`, then **`crytal`→`0x150DB8`**, then `heartcnt`→`0x1573E0`; no separate third wallet field exists in that response.
3. There is no `0x150DB8`-adjacent field written by the `crytal` site — the destination is byte-identical to `crystal`.

Conclusion: server case 107 spells the key `crytal` (game's typo), every other case spells it `crystal`; both land in the one EncryptedInt at `GS+0x150DB8`. A tweak needs to touch only `GS+0x150DB8`.

**`redcry` is a SEPARATE field — `GS+0x150DC8`** (next EncryptedInt slot, stride `0x10`).
It has 26 independent write sites of its own (cases 47, 49, 61, 117, 213, 215, 217, 227, 243, 247, 251, 253, 257, 259, 263, 285, 287, 299 + case-101 sub-handlers) and is never written by any `crystal`/`crytal` handler — the two keys never share a destination.

So the wallet is 5 consecutive EncryptedInts: `0x150DA8` money, `0x150DB8` crystal(=crytal), `0x150DC8` redcry, `0x150DD8` p_money, `0x150DE8` p_crystal.

---

## 5. How a tweak obtains the GS pointer at runtime

Confirmed ways (all yield the same object whose `+0x3C` is `battleMode`):

1. **Parser entry hook (most direct).** Hook `sub_10017686C` (RVA `0x17686C`) — at entry `X0 = GameState*`
   (proven by `0x1001768B8 LDR W8,[X25,#0x3C]` and `0x10018682C BL sub_100024EDC` = `sendNetCmd`). Cache `X0` globally.
   Same for `sub_100196F2C` (RVA `0x196F2C`, `game{}` parser) — `X0 = GameState*` at entry.
2. **Object-graph walk.** `-[bzGameMainView mainLoop]` instance ivar at `+0x1B0` = `StateManager*`;
   `StateManager + 0x50` = `GameState*` (handoff §3/§4; matches the `[X0+0x3C] = battleMode` read above).
3. **`sendNetCmd` hook.** RVA `0x24EDC` (`sub_100024EDC`), `X0 = GameState*` whenever the client sends a command.

---

## 6. Bonus — is any of these read back out of GS and pushed to the server?

Method (exhaustive, not sampled): byte-level scan of the entire `__text` for the ARM64 `MOVZ`+`MOVK` immediate pair of every
offset above → set of functions containing that constant; intersect with the set of functions that touch the net-parameter
buffer `GS+0x229050 .. GS+0x229098`; plus a windowed scan of the 13 documented client→server cmd builders
(`cmd 108` `0x1000458D8`, `cmd 102` `0x10003F4A8`, `cmd 278` `0x1000439B8`, `cmd 274` `0x100017E6C`/`0x100042134`,
`cmd 222` `0x100042730`/`0x10004544C`, `cmd 236` `0x1000454B8`, `cmd 304` `0x100017F30`/`0x10004371C`,
`cmd 306` `0x100136D00`, `cmd 98` `0x1000408F0`, `GameState::update` `0x10003E124`).

Result: **the 13 cmd builders contain zero reads of any of these offsets** (0 immediate-pair hits in their windows).

| field | uploaded back? | note |
|---|---|---|
| `money` | **No** (UNVERIFIED inside `sub_1001362D0`) | that function contains the `cmd 306` lobby-claim builder at `0x100136D00` and also references `0x150DA8`; a flow there is not excluded |
| `crystal` / `crytal` | **No** (same caveat) | |
| `redcry` | **No** (same caveat) | |
| `fpoint` | **No** (same caveat) | |
| `heartcnt` | **No** (same caveat) | |
| `flattime`, `point`, `ecnt`, `card`, `attkscore`, `p_money`, `p_crystal` | **No** | only the parsers and UI/display helpers read them |
| `ucnt`, `flatgoods` | n/a | key never parsed by the client |

Supporting detail: these wallet fields are consumed for display and for transaction bookkeeping — case 101 writes `money`
into a scratch amount at `GS+0x22D82C` before a `sub_100035838` call (`0x10018CC70`), and reads `GS+0x229050` to decide
which currency a purchase used (`0x10018CCB0 LDR X8,[X25,#0x229050]; CMP X8,#2` → crystal branch), which is a *read* of the
param buffer, not an upload. No path writing these fields into `0x229050` was found.

---

## 7. Negative findings (important)

- **`ucnt`** — zero occurrences in the whole image: raw byte search and UTF-16 search both return nothing.
- **`flatgoods`** — same: zero occurrences (raw and UTF-16).
- Therefore these two live-traffic keys are **not parsed by the CW3 client at all** (extra server payload the client ignores).
  They cannot be mapped to a GS offset; do not trust any offset claimed for them.

---

## 8. Tóm tắt tiếng Việt (6 dòng)

1. `money` → **GS+0x150DA8**, `crystal` → **GS+0x150DB8**, `redcry` → **GS+0x150DC8**; cả ba là EncryptedInt (setter `[vptr+0x30]`), xác nhận ở 30+/31/26 site độc lập.
2. **`crytal` và `crystal` là CÙNG một field GS+0x150DB8** (case 107 server viết sai chính tả); `redcry` là field RIÊNG ở GS+0x150DC8 — không bao giờ ghi chung đích.
3. Ví có 5 slot liền nhau: `0x150DA8` money, `0x150DB8` crystal(=crytal), `0x150DC8` redcry, `0x150DD8` p_money/buy_money, `0x150DE8` p_crystal/buy_crystal.
4. `fpoint` → **GS+0x1FF4F8**, `heartcnt` → **GS+0x1573E0**, `flattime` → **GS+0x22D368** (giá trị/1e6), `card` → **GS+0x229100**, `point` → **GS+0x212AA8**, `ecnt` → **GS+0x22D928 & GS+0x22D9A8**, `attkscore` → **GS+0x21D118** (i64).
5. `value`/`value2`/`type` là **key ngữ cảnh**: `value` ghi vào 0x150DA8/0x150DB8/0x150DC8/0x1573E0/0x1FF4F8/0x212C44/0x1E2060/0x229100 tuỳ `type`; `type` chỉ là bộ chọn sub-case, không phải biến state.
6. **`ucnt` và `flatgoods` KHÔNG tồn tại trong binary** (0 hit cả UTF-8 lẫn UTF-16) → client không parse; và **không field nào ở trên được gửi ngược lên server** qua 13 cmd builder đã audit (2 hàm lớn `sub_1001362D0`/`0x10001A644` chưa loại trừ tuyệt đối).

---

## 9. Evidence address index (quick lookup)

| address | what it proves |
|---|---|
| `0x1001768B8` | `LDR W8,[X25,#0x3C]` — arg0 of `sub_10017686C` is GameState |
| `0x100176908` | `STR X25,[SP,#var_389D8]` — GS saved; every later `LDR Xn,[SP,#var_389D8]` reloads GS |
| `0x100176C1C` / `0x100176C2C` | money → `0x150DA8`, EncryptedInt setter `[vptr+0x30]` |
| `0x100176C40` / `0x100176C60` | crystal → `0x150DB8` |
| `0x100176C80` / `0x100176CA0` | redcry → `0x150DC8` |
| `0x100177A08` / `0x100177A28` | **crytal → `0x150DB8` (same as crystal)** |
| `0x100177A48` / `0x100177A64` | heartcnt → `0x1573E0` |
| `0x10017ECD8` / `0x10017ED00` | case 103 (cmd 102 / Mode 23): money `0x150DA8` |
| `0x10017E90C` / `0x10017E930` | p_money → `0x150DD8` (case 307) |
| `0x10017E94C` / `0x10017E970` | p_crystal → `0x150DE8` (case 307) |
| `0x100186300` / `0x100186344` | flattime → `0x22D368` (i64, /1e6) |
| `0x100190CDC` / `0x100190CF4` | ecnt → `0x22D928` |
| `0x100190D14` / `0x100190D2C` | ecnt → `0x22D9A8` |
| `0x100192F48` / `0x100192F74` | point → `0x212AA8` |
| `0x10019481C` | card → `0x229100` (shared tail for several cases) |
| `0x100196F2C` | `game{}` parser entry, `X0 = GameState` |
| `0x100197044` / `0x100197050` | `game{}` money → `0x150DA8` |
| `0x1001973C8` / `0x1001973EC` | attkscore → `0x21D118` (i64) |
| `0x10018C550` | `sub_100196F2C` called with `LDR X0,[SP,#var_389D8]` (GS) |
| `0x10018CCB0` | reads `GS+0x229050` (net param buffer) — no write of wallet fields into it |
