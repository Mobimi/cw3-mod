# CW3 iOS — SHOP PURCHASE decode (Cartoon Wars 3 v201, arm64, imagebase 0x100000000)

Status: **verified in IDA (read-only)** unless a line says `UNVERIFIED`.
IDB: `Q:\CW3_dump\extracted\Payload\CW3.app\CW3.i64`.

---

## 0. TL;DR

| Question | Answer |
|---|---|
| Command id used for buying a shop item | **cmd 130** (`0x82`) |
| Reply case that handles it | **case 131** (`0x100177038`) |
| Params in the GS param buffer | **2 × int32**: `p0` = item id (`GS+0x229050`), `p1` = const `1` (`GS+0x229058`) |
| Is the **price/cost** sent by the client? | **NO.** No price, no cost, no total, no checksum field exists in the request. Server prices by `p0` (item id). |
| Is **quantity** sent? | `p1` is sent and is **client-written**, but the vanilla client hardcodes `1`. Semantics of `p1` (count vs mode) `UNVERIFIED` server-side. |
| Exploit surface | Only `p0` (item id swap) and `p1` (value tamper after the builder). Price forgery is impossible in the client request. |

---

## 1. Request side — where cmd 130 is built

`sub_100024EDC` = `sendNetCmd(GameState *gs, int cmd)`. It serializes slots out of
`GS + 0x229050 + 8*i` into a stack buffer via `sub_1001A8B40` (append int32 LE)
/ `sub_1001A8BA4` (append int64), appends the int64 session token from
`GS + 0x235D10`, then frames + sends. Only params listed below survive on the wire.

Switch: `SUB W8, cmd, #3; CMP #0x12F` → `jpt_1000250FC` @ `0x100025738`, 304 cases
(cmd 3..306). Cmd 130 belongs to the **"2 × int32"** group:

- block `0x100025110` (`jumptable 0x1000250FC`: cases 40,44,70,74,112,118,**130**,196,198,204,208,210,214,244,246,252,282,286,290,294,302)
- `0x100025110 MOV W8,#0x229050` → `0x100025130 LDR W0,[X19,X8]` → append int32 (`p0`)
- `0x100025128 MOV W8,#0x9058` → `MOVK #0x22,LSL#16` = `0x229058` → `0x100025130` append int32 (`p1`)
- then `0x10002558C/0x100025594`: append int64 from `GS+0x235D10` (session token)
- ⇒ wire params = **8 bytes** (2×int32) + 8-byte token. No checksum helper
  `sub_100036B14` is called anywhere on this path.

### Builder (verified, `sub_1001362D0`, case 3 of `jpt_10013C14C`)

```
0x10013D450  MOV  W8, #0x22D374
0x10013D458  LDRSW X8, [X19,X8]        ; idx = *(int32*)(GS+0x22D374)   // selected shop row
0x10013D45C  CMN  W8, #1
0x10013D460  B.EQ <default>            ; idx == -1 -> abort, nothing sent
0x10013D464  MOV  W9, #0x38            ; 56-byte stride
0x10013D468  MADD X8, X8, X9, X19      ; entry = GS + idx*56
0x10013D46C  MOV  W9, #0x22D390
0x10013D474  LDRSW X8, [X8,X9]         ; itemId = *(int32*)(entry + 0x22D390) = *(GS+0x22D390+idx*56)
0x10013D478  MOV  W9, #0x229050
0x10013D480  STR  X8, [X19,X9]         ; p0 = itemId
0x10013D484  MOV  W8, #0x229058
0x10013D48C  MOV  W9, #1
0x10013D490  STR  X9, [X19,X8]         ; p1 = 1  (hardcoded)
0x10013D4AC  MOV  W1, #0x82             ; cmd = 130
0x10013D4B0  B    loc_100136A08         ; -> sub_100024EDC
```

**Nothing else is written before the send.** No balance check, no price
multiplication, no "can I afford it" test on this path (it only checks
`idx != -1`).

### Shop list table used as the id source

| GS offset | Type | Role | Evidence |
|---|---|---|---|
| `GS+0x22D388` | int32 | number of shop rows | `0x10013D3D8` used as upper bound of a row index (other case) |
| `GS+0x22D390 + idx*0x38` | int32 | **item id** = request `p0` | `0x10013D474` |
| `GS+0x22D3C4 + idx*0x38` | u8 | "already done/bought" flag (client-side only) | set to 1 in reply `0x100177148`, tested at `0x10013D3FC` |
| `GS+0x22D374` | int32 | selected row index, `-1` = none | `0x10013D458`, reset at `0x100177168` |
| `GS+0x22D37C` | int32 | last successfully bought row index | written in reply `0x10017714C..0x100177154` |
| `GS+0x248650` | u8 | pending-purchase flag | cleared at `0x100177158`, `0x10018EC7C`, `0x10018ED00` |

---

## 2. Reply side — case 131 (`0x100177038`)

Standard JSON path: `sub_1001A8C44` → `dataWithBytes:length:` → `NSJSONSerialization
JSONObjectWithData:options:error:` (`0x100177094`), then:

```
0x1001770C4  objectForKeyedSubscript:"result"     (cfstr_Result @0x100576D70)
0x1001770E8  CMP W0,#6 ; switch 7 cases           (jpt_100177104 @0x100196CD4)
```

| result | target | behaviour |
|---|---|---|
| 0 (success) | `0x100177108` | reads echo `p0` from `GS+0x229050`; sets row flag `GS+0x22D3C4+idx*38 = 1`, `GS+0x22D37C = idx`, `GS+0x22D374 = -1`, `GS+0x248650 = 0`; then **`"money"`** `0x10017716C` → setter `GS+0x150DA8`; **`"crystal"`** `0x1001771AC` → setter `GS+0x150DB8`; **`"clist"`** `0x1001771EC` → card-list rebuild |
| 1 | `0x10018ECD8` | `sub_100035838(gs, GS+0x222600, 1, -1, -1, 0)`, clear `GS+0x248650` |
| **2** | `0x10018EC70` | clear `GS+0x248650`; popup/message id **`0x309`** via `sub_10003D6E8(gs, GS+0x21D428, 0, 0x309, 0, 0, GS+0x220560)`; `GS+0x1DCCA4 = 4` |
| 3 | `0x10018EC8C` | message string from `GS+0x21E220`, `GS+0x1D9200 = 0x2D`, `GS+0x1D91FC = 1` |
| 4 | `0x10018EC68` | same popup path as 3 (`GS+0x21FB10`) |
| 5 | `0x10018ED10` | clear `GS+0x22D370`, string from `GS+0x226B0` |
| 6 | `0x100185A1C` | shared tail |
| other | `def_100176BF8` | nothing |

**This is the handler that produces/consumes the observed `result` + `crystal`
pair.** It reads `crystal` on success only, but the server is free to include it
on failure too, which is exactly what the proxy log shows.

### Why the live session is cmd 130

| Live observation | Code match |
|---|---|
| `{"result":2,"crystal":103}` rejected, no `clist` follows | result 2 → `0x10018EC70` popup path, **no clist read** |
| three × `{"result":0}` each followed by a fresh `clist` | result 0 → `0x100177108` … `"clist"` at `0x1001771EC` |
| `crystal` 103 → 28 (Δ75), `card` 60 → 62 | result 0 writes `GS+0x150DB8` (crystal) and rebuilds the card list |
| `{"result":2,"crystal":28}` after the money ran out | same result-2 branch |

`card`/`clist` is the card inventory — this shop sells **card packs**, and the
reply packet itself carries `money`, `crystal`, `clist`.

---

## 3. Param layout table (request, cmd 130)

Buffer base `GS+0x229050`, 10 × 8-byte slots; this command uses 2.

| GS offset | wire type | name | meaning | client-controlled? |
|---|---|---|---|---|
| `GS+0x229050` | int32 LE | `p0` | **item id** taken from `GS+0x22D390 + idx*0x38` | yes — but it is the item identity the server prices on |
| `GS+0x229058` | int32 LE | `p1` | constant `1` in the stock client (`0x10013D490`) | yes — this is the only tamperable value |
| — | int64 LE | token | session token `GS+0x235D10`, appended by `sendNetCmd` | yes (not validated here) |
| — | — | — | **no price, no cost, no total, no checksum, no signature** | — |

---

## 4. Price trust verdict

**The price is NOT part of the client request.** The buy packet is
`[cmd=130][itemId:int32][1:int32][token:int64]`; there is no monetary field at
all. Price is derived server-side from `itemId`.

Supporting evidence that prices are server-pushed data, not client data:
`"shopcost"` (`cfstr_Shopcost` @`0x100579DF0`) is parsed **in the reply
dispatcher** at `0x1001893B0` (`0x1001893E4` `JSONObjectWithData:options:4`) and
unpacked into `GS+0x21C7D0` (+ 3 arrays copied at `0x1001892E0..0x1001893A8`).
The client only *displays* what the server told it.

Consequences:

- Writing a fake price/cost in the param buffer has **no effect** — there is no
  slot for it in the serialized packet.
- Reducing the displayed price is client-only cosmetics; the debit comes from
  the reply's `crystal`/`money` fields.
- Battery of possible "free purchase": only (a) item-id confusion, (b) `p1`
  tampering, (c) packet replay / concurrency.

---

## 5. Exploit proposal (what to write where)

### 5.1 Primary — `p1` quantity/count tamper on cmd 130 (best candidate)

Write a large value into **`GS+0x229058`** *after* the builder stores `1` there
(`0x10013D490`) and *before* `sub_100024EDC` serializes. Practical hook: swizzle
`sendNetCmd`-equivalent / hook `sub_100024EDC` and, when `cmd == 130`, do
`safeWrite<int64_t>(gs + 0x229058, N)` before calling the original.

```
target  : GS + 0x229058      (int32 wire slot, stored as int64 by codegen)
value   : 50 / 100 / 200 …   (start at 5 to stay plausible, ramp up)
when    : every send of cmd 130
```

Also clear the client-side "already bought" flag so the button stays usable:
`GS+0x22D3C4 + idx*0x38 = 0` and `GS+0x22D374 = idx`.

Gain only exists **if** the server treats `p1` as a count/quantity and debits
`price(item)` instead of `price(item) * p1`. `UNVERIFIED` — the stock client
only ever sends `1`, so a server that hardcodes `1` or that validates
`p1 == 1` will reject the packet or silently ignore the field.

### 5.2 Secondary — `p0` item-id swap

`p0` is a raw int32 the server uses as the product key. You can only buy
*something else at that something else's own price* — no arbitrage unless the
server's id→product table has a mismatch (e.g. accepts an id from another
category/promo id that maps to a cheaper product). Cheap probe: enumerate ids
around the current row and watch the `crystal` delta in the reply. `UNVERIFIED`.

### 5.3 Replay / race

Result 0 sets client flags but the debit is server-side. Firing the same cmd 130
packet N times in parallel (before the first reply lands, `GS+0x248650` pending
flag aside) is the classic non-idempotent purchase bug. No client-side
anti-replay exists in this path (no nonce, no checksum, unlike cmd 278 which
carries a checksum). `UNVERIFIED` server-side.

### 5.4 Not exploitable

- Price forging: no field.
- Client-side refund/sell: see §6 — no sell command located.
- Editing the reply (`money`/`crystal` in case 131) only changes local display;
  the next state sync (`GS+0x150DA8`/`0x150DB8` setters at `0x10017716C`/`0x1001771AC`)
  overwrites it.

### Risk notes

- All three vectors are **server-trust dependent**; nothing in the client proves
  the server is lax. Test with a throwaway account only.
- Suspected duplicates/currency inflation are usually rolled back and can flag
  the account (Gamevil/Hive logs `input_*` fields server-side).
- `p1` write must happen inside the send hook: the builder rewrites `1`
  immediately before `BL sub_100024EDC`, so patching the buffer earlier is lost.
- Do not touch the 8-byte token slot (`GS+0x235D10`) — a corrupted token is an
  instant session/desync failure.
- Cmd 130 has **no checksum**, so unlike cmd 274/278/304 you do not have to
  recompute `sub_100036B14`.

---

## 6. Secondary / related commands (requested by lead) — partial results

Both are 2 × int32 (`0x100025110` group) and their reply cases read `clist`,
so they were candidates before cmd 130 was proven. Their semantics are
**UNVERIFIED**; the builder for 290 clears the whole 600-entity array
(`GS+0x1360`, stride `0x198`, loop count `0x258`) before sending, which looks
like a battle/scene start rather than a purchase.

### cmd 290 (`0x122`) — builder `0x10013F5CC` (in `sub_1001362D0`)

```
0x10013F574  LDRSW X8,[GS+0x1CC314]            ; selected index
0x10013F580  MOV W9,#0xB8 ; MADD -> entry = GS + idx*184
0x10013F590  LDR  W9,[entry+0x1CC4F0]          ; gate: entry+0xA0 must be != 0
0x10013F5A8  LDRSW X8,[entry+0x1CC450]         ; p0 = entry+0x00
0x10013F5B4  STR  X8 -> GS+0x229050            ; p0
0x10013F5C0  STR  XZR -> GS+0x229058           ; p1 = 0
0x10013F5C4  MOV  W1,#0x122 -> sendNetCmd(290)
```

### cmd 294 (`0x126`) — builder `0x10013F444`

```
0x10013F3D4  sub_10015C764(GS) -> idx          ; -1 abort
0x10013F3F4  LDRSW X8,[GS+0x248444 + 4*idx]    ; row index (lookup table), -1 abort
0x10013F404  MOV W9,#0xB8 ; MADD -> row*184
0x10013F410  LDRSW X8,[row+0x1CC450]           ; p0 (item/unit id)
0x10013F428  LDRSW X8,[GS+0x24E470] ; ADD #1
0x10013F438  STR X8 -> GS+0x229058              ; p1 = *(GS+0x24E470) + 1
0x10013F43C  MOV W1,#0x126 -> sendNetCmd(294)
```

### What the three disputed GS fields are (best verified answer)

| Field | Verified meaning | Evidence |
|---|---|---|
| `GS+0x1CC450` | base of a **184-byte-stride (`0xB8`) row table** — same stride as the BattleDeck (`GS+0x1D5448`, handoff §4), but a distinct table. `+0x00` = row id sent as `p0`; `+0xA0` (`0x1CC4F0`) = non-zero gate | `0x10013F5A8/0x10013F410`; stride via `MOV W9,#0xB8; MADD`; `find_imm` shows 61 refs, all deck/unit-like code |
| `GS+0x1CC4F0` | **not a separate table** — it is `GS+0x1CC450 + 0xA0`, i.e. the `+0xA0` field of the same 184-byte row. Used only as a "valid/unlocked" gate (`CBZ` → skip send) | `0x10013F590`, `0x10013F3F8`…; `find_imm` 17 refs, all inside `0x10013Dxxx`–`0x10015Dxxx` lobby code |
| `GS+0x24E470` | **NOT a quantity.** It is a **slot position inside a 200-entry page**: only writer is `0x10014A0DC` `STR (W20 mod 200)` (`UMULL 0x51EB851F / LSR #0x26` = /200, `MSUB` = remainder), immediately followed by `sub_10015DB28(gs, rem+3)` | `find_imm(0x24E470)` → exactly 2 refs: `0x10013F420` (reader for cmd 294 `p1`) and `0x10014A0DC` (writer). Divisor 200 at `0x10014A0BC` `CMP W20,#0xC8` |

⇒ For cmd 294, `p1` is a **1-based grid slot**, not a buy count; cmd 130 is the
real purchase and its `p1` is a hardcoded `1`.

---

## 7. Sell / refund / upgrade

- **No outgoing sell or refund command was found.** Exhaustive scan of all 212
  call sites of `sub_100024EDC`: the only cmds the client ever sends are
  `3,4,18,24,38,40,42,52,72,76,82,84,94,96,98,102,104,106,108,110,112,116,118,120,122,124,126,132,136,138,140,142,144,148,150,152,154,158,164,168,170,176,182,186,188,192,198,216,222,228,230,232,236,238,242,268,278,282,290,294,304,306`
  plus one dynamic re-send of `GS+0x2290B8`. No "sell/refund" builder writes a
  negative or reversed pair of params, and there is no case that sends a
  previously-bought `p0` with an inverted sign.
- **Upgrade exists as card levelling** via `"cardupcnt"` (`0x100176CC0`, stored
  to `GS+0x212D1C`) in the cmd-49 result path (`0x100176BFC`, cases 0..4). That
  command chain also returns `money`/`crystal`/`redcry` — it is the
  card-upgrade/merge path, not a refund, and it is `UNVERIFIED` as an exploit.
- Note `GS+0x248444` (int32 lookup, used by cmd 294) and `GS+0x2290B8`/`0x2290BC`
  (deferred re-send of last cmd + 10 int32 params, flushed at `0x10018F60C` and
  `0x1001851D0` after session-live) are the only client-side replay machinery —
  remote replay is the only "refund-ish" angle available.

---

## 8. Address index

| Item | Address |
|---|---|
| `sendNetCmd` | `0x100024EDC` |
| sendNetCmd switch jump table (`cmd-3`, 304 cases) | `jpt_1000250FC` @ `0x100025738` |
| "2 × int32" serialization block | `0x100025110` |
| token append (int64, `GS+0x235D10`) | `0x10002558C` / `0x100025594` |
| **cmd 130 builder** | `0x10013D450` … `0x10013D4B0` |
| **reply case 131** | `0x100177038` |
| result switch (7 cases) | `0x1001770E8`, `jpt_100177104` @ `0x100196CD4` |
| result 0 = success | `0x100177108` |
| result 2 = currency/error popup (msg id `0x309`) | `0x10018EC70` |
| `"crystal"` cfstring | `cfstr_Crystal` @ `0x100577190` (cstring `0x10045C4B0`) |
| `"result"` cfstring | `cfstr_Result` @ `0x100576D70` (cstring `0x10045BF9D`) |
| `"clist"` cfstring | `cfstr_Clist` @ `0x100577310` |
| `"shopcost"` cfstring / parser | `0x100579DF0` / `0x1001893B0` |
| cmd 290 builder | `0x10013F5CC` |
| cmd 294 builder | `0x10013F444` |
| `GS+0x24E470` only writer | `0x10014A0DC` |

---

## 9. Tóm tắt tiếng Việt (6 dòng)

1. Lệnh mua đồ trong shop là **cmd 130 (0x82)**, phản hồi do **case 131 tại 0x100177038** xử lý.
2. Param gửi đi chỉ có **2 số int32**: `p0` = item id (`GS+0x229050`), `p1` = hằng số **1** (`GS+0x229058`) — không có giá, không có tổng tiền, không có checksum.
3. Giá **do server tự tính từ item id**; client chỉ hiển thị bảng giá server đẩy về (key `"shopcost"` parse tại `0x1001893B0`).
4. Vì thế **không thể làm giá = 0 hay giá âm từ client**; chỉ còn cửa sửa `p1` (số lượng) hoặc đổi `p0` sang id khác.
5. Hướng khai thác thực tế: hook `sub_100024EDC`, khi `cmd==130` ghi `N` vào `GS+0x229058` trước khi serialize — chỉ có lợi nếu server coi `p1` là số lượng (chưa kiểm chứng).
6. Rủi ro: mọi thứ phụ thuộc validate server, dễ bị rollback/khoá acc; test bằng acc phụ, và **đừng đụng token `GS+0x235D10`**.
