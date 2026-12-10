# CW3 — Gameplay Transport Map (verified in `CW3.i64`, imagebase 0x100000000)

Read-only analysis. Every claim below carries the address it was read from.
Anything not proven by disassembly is explicitly tagged **UNVERIFIED**.

---

## 0. Executive summary (corrects the original premise)

**Gameplay commands are NOT HTTP and NOT JSON.**

`cmd 108 / 102 / 222 / 236 / 274 / 278 / 304 …` leave the client as a **custom binary
frame over a raw TCP `CFSocket`**, obfuscated with a symmetric XOR/LCG stream. The
`NSJSONSerialization dataWithJSONObject:` + `NSMutableURLRequest setHTTPBody:` +
`NSURLConnection sendSynchronousRequest:` code in this binary belongs to:

* the CDN/patch manifest downloader (`https://dlcw3.gamevil.com/info/…`),
* the HIVE / GSDK / Facebook / Tune SDKs,
* the **social** `%s/CWarsPost/…` API (friends, and `UserAccount2`).

The single place HTTP *does* touch gameplay: `POST /CWarsPost/UserAccount2` returns the
**gameplay server IP + port**, which the client then dials with `CFSocket`. See §5.

Send path is a single funnel (one and only one xref to `CFSocketSendData` in the whole
image). Receive path is separate and *is* de-obfuscated + parsed as **JSON text**.

---

## 1. TX chain — addresses

| Stage | Address | Role |
|---|---|---|
| `GameState::update` | `0x10003E124` | fills the int64 param slots `GS+0x229050..0x229098`, then calls sendNetCmd |
| `GameState::sendNetCmd` | `0x100024EDC` (RVA `0x24EDC`) | per-cmd switch, serialises params → stack buffer, calls `sub_1001A8D48` |
| frame builder | `0x1001A8D48` | builds `[u32 len][obfuscated cmd+params]` into globals, then sends |
| obfuscator | `0x100008680` | XOR/LCG, in place, `len+2` bytes |
| socket send | `0x1001A8990` | `CFDataCreate` + `CFSocketSendData` (only send path) |

`0x1001A8D48` has exactly **one** caller (`0x100025160`, inside `sub_100024EDC`).
`_CFSocketSendData` has exactly **one** xref (`0x1001A89F8`, inside `sub_1001A8990`).

### 1.1 Param buffer is rebuilt on every send

`sub_100024EDC` starts with `bzero` of the 0x34450-byte stack buffer:

```
10002508c  BL  _bzero                 ; bzero(v37, 0x34450)   <-- rebuilt every call
```

then `v36 = 0` and the per-cmd switch appends params. It exits early without building
anything when the session state is not “connected”:

```c
if ( *((_DWORD *)result + 15) == 444 ) return result;     // 0x100024EEC: GS+0x3C == 444
...
if ( *((_DWORD *)v3 + 566315) != 1 ) goto LABEL_10;       // not connected -> reconnect
LABEL_10: sub_1001A8D38(3); *((_DWORD *)v3 + 566315) = 2;
```

---

## 2. TX frame layout (exact, verified)

`sub_1001A8D48(arg0 = int16 cmd, arg1 = param buf, arg2 = int len)`:

```
1001a8d88  STRB W0,  [SP,__src]        ; payload[0] = cmd & 0xFF        <-- u16 LE cmd
1001a8d8c  LSR  W8,  W0, #8
1001a8d90  STRB W8,  [SP,var_34487]    ; payload[1] = (cmd>>8) & 0xFF
1001a8d98  ADD  X0,  X8, #2
1001a8d9c  SXTW X2,  W19
1001a8da0  BL   _memcpy                ; memcpy(payload+2, param_buf, len)
1001a8da4  ADD  W22, W19, #2           ; L = len + 2
1001a8dac  ADD  X0,  SP, __src
1001a8db0  ADD  X1,  SP, __src
1001a8db4  MOV  X2,  X20
1001a8db8  BL   sub_100008680          ; obfuscate L bytes IN PLACE
1001a8dc4  STRB W22, [X8]              ; +0  = L        (little endian)
1001a8dcc  STRB W9,  [X8,#+1]          ; +1  = L>>8
1001a8dd4  STRB W9,  [X8,#+2]          ; +2  = L>>16
1001a8ddc  STRB W9,  [X8,#+3]          ; +3  = L>>24
1001a8de4  ADD  X1,  SP, __src
1001a8de8  MOV  X2,  X20
1001a8dec  BL   _memcpy                ; memcpy(&unk_1006531BC, payload, L)
```

Resulting wire frame:

| off | size | field | obfuscated? |
|---|---|---|---|
| +0 | 4 | `u32 LE` `L = 2 + (1 if cmd>=22) + paramsLen` | **no** (plaintext length) |
| +4 | 2 | `u16 LE` cmd | yes |
| +6 | 1 | seq byte — `*(u8*)(GS+0x22965C)`; `GS+0x229660` when the cmd-72 path set the special flag | yes |
| +7 | n | params | yes |
| total | `4 + L` | stored at `0x1006531AC` | |

**Correction to the earlier note:** the payload is `[u16 cmd][1-byte seq][params]`, not
`[u16 cmd][params]`. The extra byte is written before the switch for every `cmd >= 22`:

```
1000250c0  CMP  W20, #0x16            ; cmd >= 22 ?
1000250c4  B.LT loc_1000250E0
1000250c8  MOV  W8,  #0x965C
1000250cc  MOVK W8,  #0x22,LSL#16     ; W8 = 0x22965C
1000250d0  LDR  W0,  [X19,X8]         ; W0 = *(u32*)(GS+0x22965C)
1000250d4  ADD  X1,  SP, var_34488
1000250d8  ADD  X2,  SP, var_3448C
1000250dc  BL   sub_1001A8B90         ; 1-byte writer  -> payload[0]
```

`sub_1001A8B90` is a one-byte writer (`*(_BYTE *)(a2 + (*a3)++) = result;`, `0x1001A8B90`).
`GS+0x22965C` is a session counter (incremented once at session start at `0x100024F80..`),
`GS+0x229660` is the cmd-72 counter incremented in `0x100024F2C..0x100024F60`.

### 2.1 Obfuscation (symmetric, no key schedule)

`sub_100008680(input, output, len)` — encrypt, in place, `L` bytes:

```c
v4 = 283738444;
do {
  v5 = *a1++;
  *a2++ = v5 ^ BYTE1(v4);                                             // BYTE1 = (v>>8)&0xFF
  v4 = 393487444 * (v4 + (unsigned __int8)(v5 ^ BYTE1(v4))) + 908595484;
} while (--a3);
```

`sub_1000086D4(input, output, len)` (`0x1000086D4`) is the receive-side inverse:

```c
v4 = 283738444;
do {
  v5 = *a1++;                        // ciphertext byte
  *a2++ = v5 ^ BYTE1(v4);            // plaintext
  v4 = 393487444 * (v4 + v5) + 908595484;   // NOTE: advances on the CIPHERTEXT byte
} while (--a3);
```

Because the receive version advances the LCG on the ciphertext byte (identical to the
byte the send version feeds it), **the same formula works both ways**:

```
key_i  = (v_i >> 8) & 0xFF
out_i  = in_i ^ key_i
v_i+1  = (393487444 * (v_i + out_i) + 908595484) mod 2^32 ,  v_0 = 283738444
```

No key, no nonce, no MAC. It is obfuscation only, not integrity.

### 2.2 Globals holding the last frame

| global | meaning |
|---|---|
| `0x1006531B8` | `u32 LE` length `L` of the last frame (plaintext) |
| `0x1006531BC` | obfuscated payload `[cmd u16][seq][params]`, `L` bytes |
| `0x1006531AC` | total frame length = `L + 4` (what `CFDataCreate`/`CFSocketSendData` uses) |
| `0x1006531A0` | socket state machine (`1`=init, `2`=opened, `3`=sending, `4`=sent/closed, `5/6/7`=errors) |
| `0x1006531A4` | last error code |
| `0x100653198` | `CFSocketRef` |
| `0x100653190` | connector object pointer = **`GS + 0x10`** (set in `sub_100014B2C` at `0x100014ED8`) |

`sub_1001A8990` (`0x1001A8990`) — the only transmitter:

```c
Native = CFSocketGetNative(qword_100653198);
result = recv(Native, &v4, 0, 0);            // zero-length probe = liveness check
if ((_DWORD)result == -1) { dword_1006531A4 = 7; ... OnError(7); return result; }
if (dword_1006531AC < 1) return result;
v2 = CFDataCreate(nullptr, (const UInt8 *)&word_1006531B8, dword_1006531AC);
if (CFSocketSendData(qword_100653198, nullptr, v2, 10.0)) { ... OnError(5); }
dword_1006531A0 = 4;
```

---

## 3. `cmd → params` table

All params live in `int64_t netParams[10]` at **`GS+0x229050`** (stride 8).
The writers emit **little-endian** values; the 4-byte writer only emits the **low 32 bits**
of the 64-bit slot, so any boosted value must fit `int32`.

### 3.1 Verified by disassembly

**cmd 108 (`0x6C`)** — call site `0x1000458D8` inside `GameState::update`:

```
100045794  MOV  W8, #0x1DF358 ; LDR X8,[X0] ; LDR X8,[X8,#0x10] ; BLR   ; EncryptedInt get
1000457b0  LDR  W8, [X0] ; SXTW X8, W8
1000457c4  STR  X8, [X19,#0x229058]        ; p[1] = GS+0x1DF358
1000457d0  LDRSW X8,[X19,#0x1DCC98]
1000457dc  STR  X8, [X19,#0x229060]        ; p[2] = playtime
1000457e8  ... EncryptedInt 0x1FF490 ... 0x1FF4A0
100045828  STR  X8, [X19,#0x229068]        ; p[3] = 10*Enc(0x1FF490) + Enc(0x1FF4A0)
100045834  LDRB W8, [X19,#0x228C8C] ; EOR #1
100045848  STR  X8, [X19,#0x229070]        ; p[4] = byte(0x228C8C) ^ 1
100045854  LDRB W8, [X19,#0x22F554]
100045860  STR  X8, [X19,#0x229078]        ; p[5]
10004586c  LDRSW X8,[X19,#0x233154]
100045878  STR  X8, [X19,#0x229080]        ; p[6]
100045884  LDR  W8, [X19,#0x233208] ; CSET NE
100045898  STR  X8, [X19,#0x229088]        ; p[7] = (0x233208 != 0)
1000458a4  LDRSW X8,[X19,#0x245394] ; ADD #1
1000458b4  STR  X8, [X19,#0x229090]        ; p[8] = (0x245394) + 1
1000458c0  LDRSW X8,[X19,#0x24479C]
1000458cc  STR  X8, [X19,#0x229098]        ; p[9]
1000458d0  MOV  W1, #0x6C
1000458d8  BL   sub_100024EDC              ; sendNetCmd(gs, 108)
```

`p[0]` (`0x229050`, the win flag) is stored elsewhere in `GameState::update` — **UNVERIFIED
address**.

Writer side (`0x100025560`, case 108):

```
100025560  MOV  X21, #0                  ; case 108
100025564  MOV  W8,  #0x229050 ; ADD X23, X19, X8
100025570  LDR  W0,  [X23,X21]           ; low 32 bits of int64 slot
10002557c  BL   sub_1001A8B40            ; 4-byte LE writer
100025580  ADD  X21, X21, #8 ; CMP X21, #0x50 ; B.NE   ; 10 iterations, p[0..9]
10002558c  MOV  W8,  #0x235D10 ; LDR X0, [X19,X8]
1000255a0  BL   sub_1001A8BA4            ; 8-byte LE writer: session token
```

⇒ **cmd 108 payload = 10 × int32 (p0..p9) + 1 × int64 (GS+0x235D10) = 48 bytes**
(+1 seq +2 cmd ⇒ `L = 51`, frame 55 bytes).

**cmd 102 (`0x66`)** — writer `0x100025484`, call site `0x10003F4A8`:

```
100025484  MOV  X23, #0                ; case 102
100025490  ADD  X8, X19, X23,LSL#3 ; LDR X0, [X8,#0x229050]
1000254a0  CMP  X23, #1
1000254a4  B.NE loc_1000254B4
1000254a8  BL   sub_1001A8BA4          ; p[1] -> 8 BYTES
1000254ac  MOV  W23, #2 ; B loc_100025490
1000254b4  BL   sub_1001A8B40          ; p[0], p[2..p[9] -> 4 bytes
1000254b8  ADD  X23, X23, #1 ; CMP X23, #0xA ; B.NE
1000254c4  B    loc_10002558C         ; then the 8-byte token at GS+0x235D10
```

⇒ **cmd 102 payload = p0(4B), p1(8B), p2..p9(4B), token(8B) = 52 bytes** (`L = 55`, frame 59).

Call site `0x10003F420..0x10003F4A8` (checksum computed here — see §6):

```
10003f450  MOV  X0, X19 ; BL sub_10003C488     ; score getter
10003f458  BL   sub_100036B14                   ; calcChecksum(gs, score)
10003f460  MOV  W9, #0x229090 ; STR X8,[X19,X9] ; p[8] = cksum(score)
10003f46c  ... EncryptedInt 0x21D170 ...
10003f488  LSL W8, W8, #1 ; ADD W8, W8, #0x2A
10003f49c  STR X8, [X19,#0x229098]              ; p[9] = 2*Enc(0x21D170) + 42
10003f4a0  MOV W1, #0x66 ; MOV X0, X19
10003f4a8  BL   sub_100024EDC                   ; sendNetCmd(gs, 102)
```

**cmd 106 (`0x6A`)** — writer `0x10002551C`: 7 params, `p[1]` is the only 8-byte one
(`CMP X23,#1` → `sub_1001A8BA4`, `CMP X23,#7`). **cmd 222** — `0x100025654`: `p0` (8B),
`p1` (4B), `p2` (4B), then `sub_100036B14` cksum (4B), all inside sendNetCmd.
**cmd 224** — `0x1000256C4`: `p0` (8B) then `GS+0x229078` (4B). **cmd 238** — `0x1000256E0`:
`GS+0x2463EC` (4B) + `GS+0x2463F0` (4B).

**cmd 104** — `0x1000254C8`: 10 × int32 read from `GS+0x245E90` (stride 4) — *not* from the
param array — then a `"%s"` string built from `GS+0x245480+0x97`.

### 3.2 Recovered from the switch (Hex-Rays, `sub_100024EDC` @ `0x100024EDC`)

Grouped exactly as the jump table shares blocks. `4B` = `sub_1001A8B40`, `8B` =
`sub_1001A8BA4`, `S` = string via `sub_1001A8A84`. **All of §3.2 except the five cmds in
§3.1 is UNVERIFIED-by-disasm** (read from decompiled pseudocode only).

| cmds | params |
|---|---|
| 3, 4 | 1×4B constant (`4`, `0`) |
| 14,20,24,32,38,76,78,96,110,114,126,134,136,148,150,154,158,162,164,172,178,186,188,212,254,256,268,296,306 | 1×4B from `GS+0x229734` |
| 18 | 4B `GS+0x229674`, 4B `GS+0x233258` |
| 22,36,46,48,50,62,64,68,80,84,86,92,98,116,124,128,132,146,156,166,176,180,182,184,190,216,218,232,234,240,248,250,260,262,266,270,276,280,284,288,292,298,300 | 1×4B `GS+0x229070` |
| 40,44,70,74,112,118,130,196,198,204,208,210,214,244,246,252,282,286,290,294,302 | 2×4B: `p[0]`, `GS+0x229078` |
| 42,138,304 | 5×4B `p[0..4]` |
| 52,56,58,60,82,272 | 3×4B `p[0..2]` (82 also clears `GS+0x1CC260`) |
| 54,122,206,242,264 | 7×4B `p[0..6]` |
| 66 | 8×4B `p[0..7]` |
| 72 | 4B `p[10]`, 4B `p[11]` (`GS+0x2290A0/A4`) |
| 94,192,236,258 | 4×4B `p[0..3]` |
| **102** | 4B p0, **8B p1**, 4B p2..p9, 8B token — *verified §3.1* |
| 104 | 10×4B from `GS+0x245E90`, then `S` |
| **106** | 4B p0, **8B p1**, 4B p2..p6 — *verified §3.1* |
| **108** | 10×4B p0..p9, 8B token — *verified §3.1* |
| 120,220,226,228,230 | 1×8B `p[0]` |
| 140,142 | `S` from `GS+0x22E238` |
| 144 | `S` from `GS+0x22E7E0` |
| 152 | `S` from `GS+0x22ED10` |
| 168 | `S` from `GS+0x22BA20` |
| 170 | `S` from global `qword_100652FB8` |
| 174 | `S` `"%s"` of `GS + 88*p[0] + 0x22B998` |
| 200,274 | 6×4B `p[0..5]` |
| **222** | 8B p0, 4B p1, 4B p2, 4B cksum — *verified §3.1* |
| **224** | 8B p0, 4B `GS+0x229078` — *verified §3.1* |
| **238** | 4B `GS+0x2463EC`, 4B `GS+0x2463F0` — *verified §3.1* |
| 278 | 10×4B `p[0..9]` |
| all others | no params |

Side note: for `cmd >= 22 && cmd != 110` the builder also makes a 32-bit mirror of the ten
int64 slots at `GS+0x2290BC` (`0x1000250C0..0x1000250DC` block / `vmovn_s64`), used by the
`4B` reads. The authoritative source remains the int64 slots at `GS+0x229050`.

---

## 4. RX chain — responses **are JSON text**

| Stage | Address | Role |
|---|---|---|
| CFSocket callback | `0x1001A8758` | `kCFSocketDataCallBack`: assembles frames from `byte_100687608` |
| frame assembler | `0x1001A8758` | `u32 LE` length at stream offset 0; payload copied after it |
| dispatch thunk | `0x10019A964` | `sub_10017686C(self - 16)` — vtable slot `+8` of the `GS+0x10` object |
| dispatcher | `0x10017686C` | 307-case switch on `cmd`, calls `+[NSJSONSerialization JSONObjectWithData:options:error:]` |
| de-obfuscate / de-frame | `0x1001A8E38` | `sub_1000086D4` then split cmd/body |
| u32 reader | `0x1001A8C44` | reads a `u32 LE` from the body |

`sub_1001A8758` (only the read branch):

```c
BytePtr = CFDataGetBytePtr(theData);
...
v16 = (*v15 | (v15[1] << 8) | (v15[2] << 16) & 0xFFFFFF | (v15[3] << 24)) + 4;  // u32 LE length
memcpy(byte_100687608, v15 + 4, v13 - 4);
...
(*(...)(qword_100653190 + 8))(qword_100653190, (unsigned int)(v13 - 4));   // -> sub_10019A964
```

`sub_1001A8E38(dst, len)` — the de-frame:

```c
sub_1000086D4(byte_100687608, byte_100687608, a2);                    // de-obfuscate
v4 = (unsigned __int8)byte_100687608[0] | ((unsigned __int8)byte_100687609 << 8);  // u16 LE cmd
memcpy(a1, &unk_10068760A, a2 - 2);                                  // body = payload+2
return v4;
```

Inside `sub_10017686C` every case does the same thing (`0x100176940` is one example):

```
100176940  ADD  X19, SP, ...              ; X19 = body copy
100176948  MOV  X0, X19
100176950  ADD  X1, SP, ...
100176958  BL   sub_1001A8C44             ; W0 = u32 LE at body+0  -> jsonLen
100176964  ADD  X2, X19, #4
10017696c  selRef_dataWithBytes_length_
100176978  BL   _objc_msgSend             ; [NSData dataWithBytes:body+4 length:jsonLen]
100176988  selRef_JSONObjectWithData_options_error_
10017699c  BL   _objc_msgSend             ; [NSJSONSerialization JSONObjectWithData:...]
1001769b0  ADRL X0, stru_1005748D0       ; NSLog("%@", dict)
```

⇒ **RX frame = `[u32 LE L][ obf( u16 LE cmd | u32 LE jsonLen | json text ) ]`**
(`0x1001A8C44` reads the `u32 LE` jsonLen; the JSON starts at body+4). Response bodies are
JSON text, which is why `NetResponse::dispatch` (`0x10017686C`) contains 200+ calls to
`+[NSJSONSerialization JSONObjectWithData:options:error:]` and why the handoff's
`Case 103 → money/crystal/score/clist` key names exist.

RX buffers/state: `0x100687608` (payload), `0x1006531B4` (bytes still expected),
`0x1006531B0` (bytes assembled).

---

## 5. Where HTTP/JSON actually lives

| Consumer | Function | Detail |
|---|---|---|
| CDN manifest | `0x10001A644` | `GET https://dlcw3.gamevil.com/info/ver1.json` (`0x10001E488`), `version_1.gvs` (`0x10001E4DC`), `confvalid.json`; `NSURLRequest requestWithURL:cachePolicy:timeoutInterval:` + `+[NSURLConnection sendSynchronousRequest:…]`; one `NSURLSession sessionWithConfiguration:` branch at `~0x10001E63C` |
| Social API | `0x100031358` | `POST %s/CWarsPost/{GetFriendInfo,RequestFriend,SearchFriend,RecommandFriends,GetFriendsList,FriendResponse}`, body `arg=%@`, keys `vid`, `fr_vid`, `type`; `setHTTPMethod:@"POST"`, `Content-Length`, `setHTTPBody:`, `dataWithJSONObject:` |
| **Server allocation** | `0x10019B318` | `POST %s/CWarsPost/UserAccount2` with body `arg=%s` |
| HIVE / IAP / engagement | `0x1001C7CE0`, `0x1001E1150`, `0x10020CA40`, … | SDK-internal |

`sub_10019B318` is the only HTTP call that matters for gameplay — it hands the client the
game server endpoint:

```c
response = [NSJSONSerialization JSONObjectWithData:...];            // {"result","active","address","address2","port","port2","relogin","flist",...}
std::string::assign(a1 + 2306592, [response[@"address"] UTF8String]);
*(_DWORD *)(a1 + 2306640) = [response[@"port"] intValue];
...
sub_1001A84CC(3, address_string, port);                             // <-- installs slot 3
```

`sub_1001A84CC(idx, host, port)` (`0x1001A84CC`):

```c
strcpy((char *)&qword_10065307C[8 * idx], host);
dword_10065317C[idx] = port;
```

`sub_1001A850C` (`0x1001A850C`) then dials it: `getaddrinfo(host_table[idx], "%d" of
port_table[idx])` → `CFSocketCreate(kCFSocketDataCallBack = 0xF)` →
`CFSocketConnectToAddress(..., -10.0)` → `CFSocketCreateRunLoopSource` +
`CFRunLoopAddSource`. `sendNetCmd` calls `sub_1001A8D38(3)` (slot 3) whenever it is not
connected, i.e. **gameplay always dials idx 3 = the address issued by `/CWarsPost/UserAccount2`.**

Compiled-in fallbacks written by `sub_1001A842C` (`0x1001A842C`):
`127.0.0.1 : 9000` at slot 0 (`0x1001A8478`..`0x1001A8494`), plus a legacy
`112.175.87.146` / `13497` pair stored at host slot 16 and port index 2
(`0x1001A8498`..`0x1001A84BC`) — the two indices do not line up, so this pair looks
vestigial. **UNVERIFIED** whether it is ever used.

**No URL and no HTTP method exist for gameplay commands.**

---

## 6. Checksum / signature / encryption status

| Layer | Status | Evidence |
|---|---|---|
| Frame integrity (MAC/signature) | **none** | `sub_1001A8D48` only calls `sub_100008680`; no CommonCrypto/HMAC call in the send path |
| Frame confidentiality | XOR/LCG obfuscation only, keyless | `sub_100008680` / `sub_1000086D4` |
| Length field | plaintext, no padding | `0x1000251B8..0x1000251DC` |
| Per-command checksum *inside* params | **yes, for some cmds** | `sub_100036B14` = `GameState::calcChecksum` |

Where `sub_100036B14` is applied:

* **cmd 222** — computed **inside** `sendNetCmd` (`0x1000256BC`), from
  `GS + 0xF0*battleMode + 0x2455A0`. Editing the param slots is safe: the game re-signs.
* **cmd 102** — computed at the **call site** `0x10003F458`: `p[8] = cksum(score)` from the
  live score getter `sub_10003C488`. Boosting the *score source* keeps `p[1]` and `p[8]`
  consistent automatically; patching `p[1]` only at packet level **desyncs** `p[8]` and the
  server answers `result != 0`.
* **cmd 274 / 304 / 278** — checksum fields live in the params (handoff §5); same rule.
* **cmd 108** — **no checksum param**; the 10 params + 8-byte token are copied verbatim
  (`0x100025560`..`0x1000255A0`). The server validates.
* **cmd 236 / 274 / 304** per handoff also carry `cksum` params — not re-verified here.

---

## 7. Recommended hook point

### 7.1 Capture (works today, already implemented)
Poll the global frame: `u32 LE L` at `0x1006531B8`, payload `L` bytes at `0x1006531BC`,
total length `0x1006531AC`. Decode = `cmd = LE16(payload[0..1])`, `seq = payload[2]`,
`params = payload[3..]`, then run the §2.1 formula over the first `L` payload bytes to
recover plaintext params.

**Caveat to the current implementation:** the frame is rebuilt on every send, so the global
only holds the *most recent* packet. A 10 Hz poll will miss frames sent back-to-back
(e.g. a burst of cmds in one tick). If exact capture is required, poll at frame rate or
capture on the socket write.

### 7.2 Modify — the honest answer

There is **no Objective-C method** anywhere between the game's param stores and the send:

* parameters are written straight to `GS+0x229050..` in `GameState::update` (a C function,
  `0x10003E124`) and `BL sub_100024EDC` follows ~20 instructions later (cmd 108:
  last store at `0x1000458CC`, call at `0x1000458D8`);
* `sub_100024EDC`, `sub_1001A8D48`, `0x1001A8990` are plain C functions called with `BL`;
* `-[ClinetConnector Send:length:]` (`0x1001ADD94`) is a *different*, **dead**
  `NSStream`-based connector — it is not in this path;
* the only ObjC class in the live path is `-` none: the connector is a C++ sub-object at
  `GS+0x10` with a vtable (`sub_1001A964` = slot `+8`), called with virtual dispatch, not
  `objc_msgSend`.

**Frame lifetime — a periodic writer does NOT win.** Both buffers are rebuilt from scratch
on every call:
`bzero(v37, 0x34450)` at `0x10002508C` (params), fresh `memcpy` into `0x1006531BC` at
`0x1001A8DE4` (frame), and `CFSocketSendData` runs synchronously inside the same call
(`0x1001A89F8`). A 10 Hz / 60 Hz writer has to land in the few-instruction window between
the game's `STR` and the `BL`; it cannot be relied on, and patching `0x1006531BC` after the
fact is overwritten by the next packet.

**What actually works with data writes only:** write the **source field** the game copies
from, before the frame is built:

| cmd | param | write target |
|---|---|---|
| 108 | `p[1]` | EncryptedInt `GS+0x1DF358` (read at `0x1000457A4`, copied at `0x1000457C4`) |
| 108 | `p[2]` | `i32 GS+0x1DCC98` |
| 102 | `p[1]` (8B score) | score source behind `sub_10003C488` / salt array `GS+0x2453E0` |
| 222 | `p[0..2]` | `GS+0x245E18`, `GS+0x245498`, `GS+0x2454B8/B0/C0` |

This is the pattern the existing tweak already uses for the adventure-gold boost, and it is
the only deterministic option under the "pure ObjC runtime swizzling, no Substrate" rule.
Do not bother writing `GS+0x229058` directly: `0x1000457C4` overwrites it in the same frame.

**If a true “modify right before serialisation” hook is ever allowed**, the single best
place is `sub_1001A8D48` @ `0x1001A8D48` — one caller, plaintext params, before
obfuscation:

```
w0 = int16 cmd            (e.g. 0x6C)
x1 = pointer to plaintext param buffer  (seq byte at [0], params at [1..])
w2 = param buffer length (int)
```

Hook with an inline hook / `hookf` (Substrate-class) — **not** possible with pure
`method_setImplementation`, because it is not an ObjC method.

### 7.3 The one ObjC selector that *is* in the data path (responses only)

`+[NSJSONSerialization JSONObjectWithData:options:error:]` (selRef `0x10062F728`) is hit
once per response inside `sub_10017686C` (200+ call sites). Swizzling it lets you read every
response dict and rewrite values before the game consumes them. Argument layout on arm64
(`objc_msgSend` → class method, self = class):

```
x0 = NSJSONSerialization class
x1 = _cmd  (sel_JSONObjectWithData:options:error:)
x2 = NSData *data      <-- the JSON body
x3 = NSJSONReadingOptions
x4 = NSError **error
return x0 = id (NSDictionary/NSArray)
```

Return a modified dictionary from the replacement to change what the game sees.
**Warning:** in `sub_10017686C` a good part of the switch branches on `cmd` and reads fields
directly; rewriting `money`/`crystal` here only changes the *local* view — the server has
already committed the authoritative value, so this fakes UI, not gold. Per project rules,
do not ship that.

---

## 8. UNVERIFIED / open items

1. `p[0]` (`0x229050`) store address for cmd 108 (the `win` flag) — not located.
2. Most rows of §3.2 are read from Hex-Rays pseudocode, not individually disassembled.
3. Whether **every** `sub_10017686C` case parses JSON; a few may read raw integers instead.
4. The compiled-in `112.175.87.146:13497` pair (host slot 16 / port index 2 mismatch) —
   usage not proven.
5. `GS+0x22965C` / `GS+0x229660` are inferred as session counters from their
   increment sites; the server-side meaning of the seq byte is not proven.
6. RX flow: it is not proven that the `u32 LE jsonLen` exists for *all* cmd cases, only for
   the cases inspected (`0x100176940`, `0x1001769BC`, …).

---

## 9. Tóm tắt (6 dòng)

1. Lệnh gameplay **không đi HTTP/JSON** — nó là frame nhị phân bọc trong `CFSocket` (TCP thô), obfuscate bằng XOR/LCG.
2. Chuỗi gửi: `GameState::update` (0x10003E124) → `sendNetCmd` (0x100024EDC) → `sub_1001A8D48` (0x1001A8D48) → obfuscate `sub_100008680` (0x100008680) → `CFSocketSendData` (0x1001A8990).
3. Frame wire = `[u32 LE L][obf( u16 LE cmd || 1 byte seq(GS+0x22965C) || params )]`, tổng `L+4`; seq byte chỉ có khi `cmd >= 22` (bản ghi trước đó thiếu byte này).
4. Không có chữ ký/MAC — chỉ obfuscate; riêng vài cmd tự mang `cksum` trong params (`sub_100036B14`), cmd 222 tự tính lúc build, cmd 102 tính ở call site nên phải boost từ nguồn.
5. Chiều nhận **là JSON**: `sub_1001A8758` → `sub_1001A8E38` (giải obfuscate) → `sub_10017686C` → `+[NSJSONSerialization JSONObjectWithData:options:error:]`, body = `[u32 LE jsonLen][json]`.
6. Không có hàm ObjC nào chen giữa lúc ghi param và lúc gửi, frame lại rebuild mỗi lần gửi ⇒ chỉ có thể sửa **field nguồn** (vd. EncryptedInt GS+0x1DF358 cho cmd 108 `p[1]`); hook đúng chỗ duy nhất là `sub_1001A8D48` (w0=cmd, x1=buf, w2=len) nhưng phải inline-hook C, không swizzle ObjC được.
