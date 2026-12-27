# CW3 link — laptop ⇄ phone

Lets an MCP-capable agent drive the live game instead of asking a human to tap
buttons and screenshot logs.

```
DeepSeek Harness ──MCP/stdio──> bridge/cw3-bridge.js ──HTTP──> game process (src/DS3Link.mm)
                                                          <──UDP beacon──
```

- **Phone side** (`src/DS3Link.mm`, compiled into the dylib): binds `0.0.0.0:8791`
  (or 8792…8795 if busy), requires `X-CW3-Token`, and broadcasts
  `CW3LINK1 <port> <token> <ip> ios<ver> <bundle>` to UDP `8792` every 3s.
  Token is random per launch and printed in the `[LINK]` log line.
- **Laptop side** (`bridge/cw3-bridge.js`): zero dependencies, listens for the
  beacon, and exposes MCP tools. Changing a tool is a laptop-only edit — the
  game does not need a rebuild.

## Tools

| tool | what it does |
|---|---|
| `cw3_status` | device + `/info` (pid, uptime, slide, imagebase) |
| `cw3_state` | GameState*, scene, mode, inBattle, allies/enemies, battle gold/score, drop slots, adventure bonus/earned, wallet raw dump |
| `cw3_log` | new `CW3Client` log lines since the last call |
| `cw3_hooks` | hook table (OK/FAIL + address) |
| `cw3_act` | combat/reward actions, packet replay, bypass presets, and macro control; call with `name` and optional `arg` |
| `cw3_mem_read` / `cw3_mem_write` | absolute address or module RVA, hex or int |
| `cw3_enc` | decode an `EncryptedInt`/`EncryptedInt64` through its own vtable getter |
| `cw3_cfg` | validated single-field write to a writable numeric `DS3Config` property, then save; returns the clamped value |
| `cw3_shot` | window screenshot to PNG on the laptop (GL surfaces may be black) |
| `cw3_tap` / `cw3_swipe` | synthetic touch through `bzGameMainView`'s own touch methods |
| `cw3_macro` | learn, replay, loop, clear or query the in-process macro recorder |
| `cw3_entities` | page the live 600-entity battle pool |
| `cw3_watch` | poll a memory region and return only changed samples |

`cw3_act` names `claimLobby306` and `probe216` call the game's own network
commands with the live session state. They are deliberate server probes, not
auto-loop features; `probe216` takes a row id in `arg` and may consume the
corresponding card/unit if the server accepts it.

## Wiring into DSH

Already done in `~/.dsh/profiles/desktop/cordis.patch.yml`: an insert entry
`cw3-link-mcp` starts `node.exe bridge/cw3-bridge.js` over stdio as server name
`cw3`, so tools appear as `mcp__cw3__*`. Remove that block to unhook it.

If the beacon never arrives, point the bridge at the phone directly instead:

```powershell
$env:CW3_HOST='192.168.1.23'; $env:CW3_PORT='8791'; $env:CW3_TOKEN='<from the LINK log line>'
```

## Two things that bite on iOS 14+

1. **Local network permission.** The app needs `NSLocalNetworkUsageDescription`
   in its Info.plist or iOS silently denies LAN traffic (broadcast and inbound
   connections alike). Add it with Sideloadly/Azule's plist editor when the link
   cannot reach the phone:
   ```xml
   <key>NSLocalNetworkUsageDescription</key>
   <string>Debug link to the CW3 mod panel on the local network.</string>
   ```
2. **Foreground only.** The listener dies when iOS suspends the app, so keep
   Cartoon Wars 3 in the foreground while using the link.

## Test without a phone

```powershell
node bridge\test-bridge.js
```

Starts `bridge/mock-device.js` (same routes + beacon), drives the real MCP
handshake, and asserts every tool. Exit code 0 means the bridge contract passes;
it does not prove the native iOS side or server acceptance.

## Security

Plaintext HTTP on the LAN, token broadcast in the beacon, and `/mem` plus
`/act` accept writes. Anyone who can see the beacon on the same network can
drive the game. Home network only — do not run this on public Wi-Fi.
