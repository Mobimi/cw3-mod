# CW3 — Reward / Claim Channels Audit (mail, slist, rwdtype, gacha)

Target: `CW3.i64`, imagebase `0x100000000`. Read-only static analysis. Every claim below is
backed by an address in the IDB. Items I could not prove are prefixed **UNVERIFIED**.

---

## 0. Frame / serializer facts that the whole audit rests on

All client → server game commands use one single path (xref counts prove uniqueness):

| Step | Address | Evidence |
|---|---|---|
| `sendNetCmd(gs, cmd)` | `0x100024EDC` | 212 xrefs (every game send) |
| per-cmd param switch | `0x1000250FC` | `switch(a2)` with 307-value jump table |
| 4-byte LE writer | `0x1001A8B40` | writes LOW 32 bits of a slot |
| 8-byte LE writer | `0x1001A8BA4` | writes full 64 bits of a slot |
| leading 1-byte field | `0x1000250CC` (`sub_1001A8B90`) | source `*(u32*)(GS+0x22965C)` |
| final framing/send | `0x100025150` → `0x1001A8D48` | `sub_1001A8D48` → `0x100008680` (obfuscate) → `0x1001A8990` (send) |

Critical details for tweak writers:

* **Params are the low 32 bits of `int64 netParams[10]` at `GS+0x229050 + 8*i`.** The switch reads
  `*(u32*)&v3[2265168 + off]`, i.e. only the low half of each slot, except where
  `sub_1001A8BA4` is used (cmd 102 `p[1]`, cmd 106 `p[1]`, cmd 222 `p[0]`, cmd 104/108 specials).
* `sendNetCmd` stores the cmd id at `GS+0x2290B8` (`0x100025030`, `566318*4`) and mirrors the 10
  slots as 10 fresh `int32` at `GS+0x2290BC..0x2290E4` (`0x10002503C`). That mirror is what the
  **response handler reads back** (e.g. `0x100178760` re-reads `GS+0x229050` to branch).
* The leading 1 byte for every `cmd >= 22` is `*(u32*)(GS+0x22965C)`. That field is **only ever
  zero-initialised** (`sub_100014B2C` @ `0x100014EDC`, `STR WZR`) and has exactly two readers
  (`0x100024F78`, `0x1000251E4`). It is therefore an always-`0x00` padding byte, not a client slot.
* **No checksum on claim/list commands.** `sub_100036B14` (calcChecksum) has only 11 xrefs:
  `sub_100015A58` (cmd 304/106 builders), `sub_10001A644`, `sub_10003E124` (battle packets) and
  `0x1000256BC` inside `sendNetCmd` case 222. Mail / list / slot / reward commands never call it.
* Only two branches gate sending: `battleMode (GS+0x3C) == 444` aborts (`0x100024F1C`), and the
  connection-state word `GS+0x2290AC` must be `1` (`0x100025078`).

So "client controls the payload" for a claim command reduces to: **which GS slot does its switch
case serialise, and does the value in that slot come from client state (or from a raw write)?**

---

## 1. Mail claim — **cmd 86 (`0x56`)**, response case 87

Request builder is inside the lobby routine `sub_1001362D0`, at `0x10013EB54`–`0x10013EB8C`:

```asm
0x10013EB54  MOV  W9, #0x30              ; mail struct stride = 48
0x10013EB58  MADD X8, X8, X9, X19       ; X8 = GS + 48*mailIndex
0x10013EB64  LDRSW X9, [X8,#0x1E20C0]   ; mail[].num   (int32)
0x10013EB70  STR  X9, [X19,#0x229050]   ; netParams[0] = mail.num
0x10013EB7C  LDR  X8, [X8,#0x1E20A0]    ; mail[].type  (int64)
0x10013EB88  STR  W8, [X19,#0x2486D4]   ; UI/display mirror only
0x10013EB8C  MOV  W1, #0x56             ; cmd 86
0x10013EB90  B    loc_10014034C         ; -> BL sub_100024EDC
```

Serializer case 86 is in the "single int32 = `netParams[0]`" group
(`v11 = -28592` → `|0x220000` = `0x229050`) at `0x100025100` / `0x10002512C`.

**Actual wire payload: `[0x00][mail.num int32 LE]` — 5 bytes.** No `type`, no `value`, no
`mailtype`, no `isreward`, no seq.

Response **case 87** @ `0x1001842BC` (`0x10017686C` jump-table entry index 87) logs
`"mail open ok"` (`0x10045C19E`) and reads only `result`. **UNVERIFIED (inferred from layout, not
traced end-to-end):** the currency/reward fields (`money`, `crystal`, `rwdtype`, `rwvalue`) are
consumed by the shared response tail (§3/§4) whose block starts at `0x100185224`, i.e. all
server-supplied; case 87 itself reads no currency key.

### Mail list (`mlist`) — cmd 182 and cmd 38

| Request | Sender | Response case | Keys |
|---|---|---|---|
| cmd 182 (`0xB6`) | `0x100136A30` (`sub_1001362D0`) | **183** @ `0x10017D174` | `result`, `rnum`, `mlist` |
| cmd 38 (`0x26`) | `0x100147AC4` + 7 more sites | **39** @ `0x100181D70` | `mlist` |

`mlist` parser: **`sub_100198780` @ `0x100198780`**. Reads exactly:
`expired`, `rewd_date`, `type`, `value`, `mailtype`, `num`, `send_nick`, `isreward`.
Storage (stride `0x30`, base `GS+0x1E20A0`):

| Offset | Field |
|---|---|
| `+0x00` (`0x1E20A0`) | `type` (int32) |
| `+0x08` | `value` (int32) |
| `+0x10` | `rewd_date` (int64) |
| `+0x18` | `mailtype` (int32) |
| `+0x20` (`0x1E20C0`) | **`num` (int32) — the only value ever sent back** |
| `+0x28` | `expired` (int32) |

`isreward` array at `GS+0x1E29E0 + 4*i`; `send_nick` `std::string` at `GS+0x1E25E0 + 24*i`;
per-category new-mail counters at `GS+0x1E2AA0..0x1E2AA8`.

**No `mail_seq` string exists anywhere in the binary** (full string-cache regex over
`mail_seq|mailseq|^seq` → only `stage_seq`, `stg_seq`, `quest_seq`, `series_seq`). The client
never stores, reads or sends a mail seq. The `num` field is what goes on the wire.

**Verdict (task 1): the reward type/value is NOT client-supplied for mail.** The client supplies a
single int32 mail id (`num`) taken from the server's own `mlist` entry. The only attack surface is
substituting that int32 (IDOR / id guessing / replaying another account's id) — the reward amount
and currency are looked up server-side by that id. **UNVERIFIED whether the server checks
ownership of `num`** (server-side, not observable from the binary).

---

## 2. `slist` — slot list, not a claim

Two different `slist` producers exist; neither is a claim and neither carries an amount.

**(a) case 179 @ `0x100180650`** — response to **cmd 178 (`0xB2`)**. Item parse loop at
`0x1001807B4`–`0x1001808E8`:

* `num` → item `+0`, `reward` → item `+4` (stride 8) — `cfstr_Num` `0x100577D30`,
  `cfstr_Reward` `0x100578810` (single xref each, both here).
* `reward == 3` (`0x100180864`) takes a special branch: compares `num` against an `EncryptedInt`
  getter, tracks the minimum and stores it at **`GS+0x233204`** (initialised to `-1` /
  `0xFFFFFFFF` at `0x100180744`–`0x100180758`) → this is a "next available slot" marker, not a
  reward grant.
* **`count` is never read here.** It is read at case 237 @ `0x1001797EC` (different feature).
* Sender of cmd 178: tail send at `0x100183A70` inside the **case 159** handler
  (`"master : %@"` + `card_num`), i.e. cmd 178 is an automatic follow-up poll. Its serializer
  entry is the single-int32 `netParams[0]` group.

**(b) case 249 @ `0x100183154`** — response to **cmd 248 (`0xF8`)**, `result` + `slist`. Here the
`slist` string is handed to **`sub_1000C0B94` @ `0x1000C0B94`**, which parses `card_id` and `num`
(a card list) — **not** `reward`/`count`. Same `netParams[0]`-only request.

**Verdict (task 2):** `slist` is a *server→client* slot/state list. The client's only outbound
value is one int32 slot index. Nothing in the client can make `num`, `reward` or `count` appear in
a request, and no clamping code is reachable from the client for negative values because those
values are never echoed up. Observed `{"num":-10,"reward":1,"count":0}` is consumed at
`0x1001807B4` (num/reward) and the `count` key is ignored by this path.

---

## 3. `rwdtype` / `rwvalue` — server → client only

* CFStrings: `rwdtype` @ `0x100577930`, `rwvalue` @ `0x100577950` (cstrings `0x10045C2C5` /
  `0x10045C2CD`).
* **Exactly one xref each, both reads**, inside the shared response tail:
  `0x1001936EC` → `rwdtype` → `STR W0,[GS+0x229648]`
  `0x100193718` → `rwvalue` → `STR W0,[GS+0x22964C]`
  preceded by `input_win` → `GS+0x229644` (`0x1001936B8`, value 1/2) and another int →
  `GS+0x229640`.
* Then a loop over **5 entries at `GS+0x235C88`, stride `0x20`** (`0x100193740`–`0x100193790`)
  compares `(type, value)` and on a match sets flag byte `GS+0x1DCC04 = 1` (used by the
  post-battle reward UI at `0x100193794`).

**Verdict (task 3): the client never sends `rwdtype`/`rwvalue`.** They exist only in responses; the
battle result / wheel reward is fully server-decided. The mapping "which type id yields crystal /
red crystal" could not be established: the received pair is only compared against the local 5-entry
table at `GS+0x235C88`, and no crystal/redcry currency id is referenced in that read path.
**UNVERIFIED** (the type→currency table is server-side).

---

## 4. Gacha / rolls

* **Pet egg (the closest thing to a gacha roll): case 263 @ `0x100181E70`** — response to cmd 262.
  On `result == 0` it reads `redcry` and credits the red-crystal wallet through
  `*(vtable+0x30)` on **`GS+0x150DC8`** (`0x100181F7C`–`0x100181F98`), then reads `clist` and
  feeds it to the local card-list parser. **The prize (card id + red crystal amount) comes wholly
  from the response.**
* **IAP lucky boxes:** product ids `com.gamevil.cartoonwars3.ios.apple.global.normal.lucky_box_1`
  and `…_2` (`0x10045A4D9`, `0x10045A516`); receipt verification is response **case 143**
  (`"receip : %@"`, `0x1001844D0`) to cmd 142 (`0x1000364A8`); the purchase/treasure handler is
  `sub_100196F2C` (references `buy_crystal` @ `0x1001970D8` and `ws_readytreasure` @ `0x1001977A0`).
  StoreKit receipt → server grant.
* **Client-side RNG in the send path exists in exactly two places, neither is a prize:**
  `0x100024F70` (cmd 72 branch: `getRandom(10)+5` for a counter) and `0x1000253F0`
  (cmd 100: `getRandom(100000)+95210` stored into an `EncryptedInt` at `GS+0x21D160`, then
  `netParams[8] = 2*value + 186400` and 7 params sent — a checksum-seed pattern, not a reward).
  `0x1000251E4`-area only reads the always-zero header byte.

**Verdict (task 4): no client-side roll reporting was found. Gacha / egg / lucky box outcomes are
randomised and granted server-side; the client only renders and stores what it is told.**
**UNVERIFIED** for any reward command outside the ones listed above (≈700 functions were not
exhaustively audited).

---

## 5. Ranked candidates

| # | Candidate | Client-controlled data | Evidence strength | Server-rejection risk | Tweak complexity |
|---|---|---|---|---|---|
| 1 | **cmd 86 mail claim** | 1 × int32 mail id (`num`) only | **High** — builder + serializer + no checksum all proven | Medium-High (needs server to skip ownership check on `num`) | Very low (2 writes + 1 call) |
| 2 | cmd 102 (`0x66`) Mode 23 crystal — `netParams[3]` = `Drops[1]` | full int32 crystal **amount** | High (handoff + serializer case 102 verified: `p[1]` 8-byte, others 4-byte @ `0x100025484`) | Low-Medium (battle context required, cksum at `p[8]`) | Low |
| 3 | `slist` slot claim (cmd 178 / 248) | 1 × int32 slot index | Medium — no reward/count ever echoed up | High (nothing to gain: index only) | Low but pointless |
| 4 | `rwdtype` / `rwvalue` | **none** | High (1 read xref each) | n/a — not client-controlled | n/a |
| 5 | Gacha / pet egg / lucky box | **none** | Medium-High | n/a — server-authoritative | n/a |

**Ranking rationale:** (1) is the only true *claim* channel where a client-written value selects
the reward and where no checksum/sequence blocks arbitrary values; its weakness is that the reward
*content* is still looked up by that id. (2) is the only channel where the client supplies the
crystal **amount**, and it is a pre-existing handoff finding — kept at #2 because it needs Mode 23
context and carries a checksum field. (3)-(5) cannot be exploited as reward forges.

---

## 6. Concrete write plan — top candidate: cmd 86 (mail claim)

Preconditions (all verified at `0x100024EDC`):
`battleMode (GS+0x3C) != 444` and `GS+0x2290AC == 1` (connection ready), otherwise the packet is
silently dropped/queued.

1. Resolve `GS` (the tweak already has it; per handoff `StateManager+0x50`).
2. Write the target id:
   `safeWrite<uint64_t>(GS + 0x229050, (uint64_t)(uint32_t)mailId);`
   → `netParams[0]` low 32 bits; upper 32 bits irrelevant for case 86.
   **Value to write = the mail `num`** from the server `mlist` (memcpy of the same value the
   builder writes at `0x10013EB70`).
3. Leave `GS+0x22965C` untouched (must stay `0` — it is the leading frame byte).
4. Fire:
   `((void (*)(void*, int))0x100024EDC)(GS, 86);`  // 0x56
   Frame produced: `[cmd int16 = 0x0056][0x00][mailId int32 LE]`, then `sub_1001A8D48` appends the
   session header and `0x100008680` obfuscates. No checksum is added.
5. Response lands in case 87 (`0x1001842BC`); reward deltas arrive in the shared tail as
   `money` / `crystal` / `rwdtype` / `rwvalue` and are applied server-side.

Tweak-side notes: the id list can only be produced by the server (`cmd 182` → `case 183` →
`sub_100198780`), so a practical exploit must (a) read the parsed array at `GS+0x1E20A0+0x20` to
harvest ids, or (b) brute-force int32 ids and watch `result` in case 87. Ids are ~`2.99e8` range in
the observed session (`299470357`, `299470296`) — a blind brute-force over int32 space is not
feasible; an id-reuse (own mail, different mailbox / stale id after claim) or cross-account id test
is the only realistic probe.

Risk statement: this plan is a *replay/substitution* of a server-issued id. It does **not** forge a
reward amount. If the server validates `(user, num, isreward)` the claim returns `result != 0` and
nothing is granted. There is no client-side blocker beyond the two preconditions above.

---

## 7. Tóm tắt tiếng Việt (6 dòng)

1. Mail claim = **cmd 86 (0x56)**; client chỉ gửi `[0x00][mail.num int32]`, hoàn toàn không gửi type/value — builder tại `0x10013EB54..0x10013EB8C`, response case 87 `0x1001842BC`.
2. Chuỗi `mail_seq` **không tồn tại** trong binary; parser `mlist` `sub_100198780` chỉ lưu type/value/rewd_date/mailtype/**num**/expired, và chỉ `num` được gửi lại.
3. `slist` là danh sách slot do server trả (case 179 ← cmd 178: num/reward; case 249 ← cmd 248: card_id/num); client chỉ gửi 1 index, không bao giờ gửi reward/count nên không lạm phát được.
4. `rwdtype`/`rwvalue` chỉ có **1 xref mỗi cái và đều là đọc** (`0x1001936EC`/`0x100193718`) → server quyết định toàn bộ, client không gửi.
5. Gacha/pet egg (case 263 `0x100181E70`) cộng red crystal qua `GS+0x150DC8` và card từ response; chỉ có 2 chỗ RNG client (`0x100024F70`, `0x1000253F0`) và không chỗ nào báo prize → **server-authoritative**.
6. Xếp hạng: (1) cmd 86 IDOR mail id — evidence cao, không checksum, nhưng reward tra theo id; (2) cmd 102 Mode 23 `netParams[3]`=crystal amount mới là chỗ client điều khiển **số lượng**; (3)(4)(5) không khai thác được.
