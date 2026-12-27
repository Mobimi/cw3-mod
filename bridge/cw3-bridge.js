#!/usr/bin/env node
/**
 * CW3 MCP bridge — laptop side.
 *
 * Speaks MCP (JSON-RPC over stdio) to DeepSeek Harness on one end, and the
 * CW3Link HTTP server inside the running game on the other. The device is
 * discovered from its UDP beacon (port 8792); no IP typing, no rebuild when a
 * tool changes — only the game side needs a rebuild.
 *
 * Zero dependencies on purpose: this runs under whatever node the host has.
 *
 * Environment overrides (when the beacon is blocked):
 *   CW3_HOST=192.168.1.7  CW3_PORT=8791  CW3_TOKEN=<from the LINK log line>
 *
 * Each one is pinned independently: set CW3_HOST/CW3_PORT to reach the game
 * through a USB tunnel (iproxy) while the rotating token still arrives by
 * beacon. Set CW3_TOKEN too when beacons cannot reach the laptop at all.
 */

'use strict';

const dgram = require('dgram');
const net = require('net');
const path = require('path');
const fs = require('fs');
const os = require('os');

const BEACON_PORT = Number(process.env.CW3_BEACON_PORT || 8792);
const PIN_HOST = Boolean(process.env.CW3_HOST);
const PIN_PORT = Boolean(process.env.CW3_PORT);
const PIN_TOKEN = Boolean(process.env.CW3_TOKEN);
const DEVICE_TTL_MS = 20000;
const HTTP_TIMEOUT_MS = 12000;
const PROTOCOL_VERSIONS = ['2025-06-18', '2025-03-26', '2024-11-05'];

const device = {
  ip: process.env.CW3_HOST || '',
  port: Number(process.env.CW3_PORT || 0),
  token: process.env.CW3_TOKEN || '',
  ios: '',
  bundle: '',
  seenAt: process.env.CW3_HOST ? Date.now() : 0,
  beacons: 0,
  lastBeaconAt: 0,
};

let logCursor = 0;

// ---------------------------------------------------------------- discovery

function startBeacon() {
  const sock = dgram.createSocket({ type: 'udp4', reuseAddr: true });
  sock.on('error', (err) => {
    process.stderr.write(`[cw3-bridge] beacon socket error: ${err.message}\n`);
    try { sock.close(); } catch (_) { /* already closed */ }
  });
  sock.on('message', (msg, rinfo) => {
    const text = msg.toString('utf8').trim();
    if (!text.startsWith('CW3LINK1 ')) return;
    const parts = text.split(/\s+/);
    const port = Number(parts[1]);
    const token = parts[2];
    if (!port || !token) return;
    if (!PIN_HOST) device.ip = rinfo.address;
    if (!PIN_PORT) device.port = port;
    if (!PIN_TOKEN) device.token = token;
    device.ios = parts[4] || '';
    device.bundle = parts[5] || '';
    device.seenAt = Date.now();
    device.lastBeaconAt = Date.now();
    device.beacons += 1;
  });
  sock.bind(BEACON_PORT, () => {
    try { sock.setBroadcast(true); } catch (_) { /* not fatal */ }
    process.stderr.write(`[cw3-bridge] listening for CW3 beacons on udp/${BEACON_PORT}\n`);
  });
  return sock;
}

// ---------------------------------------------------------------- transport

/**
 * Raw HTTP/1.1 over a plain socket.
 *
 * `Host` is deliberately the FIRST header: the in-game parser shipped before
 * the DS3Link fix skipped one header line, so a token in line 1 was invisible
 * (it answered 401). Keeping Host first works with both that build and the
 * fixed one. Responses are plain `Content-Length` bodies with `Connection: close`.
 */
function request(dev, pathname, body, timeoutMs) {
  return new Promise((resolve, reject) => {
    const ms = timeoutMs || HTTP_TIMEOUT_MS;
    const payload = body === undefined ? '' : JSON.stringify(body);
    const sock = net.connect({ host: dev.ip, port: dev.port });
    let buf = Buffer.alloc(0);
    let done = false;

    const finish = (err, value) => {
      if (done) return;
      done = true;
      clearTimeout(timer);
      try { sock.destroy(); } catch (_) { /* already gone */ }
      if (err) reject(err); else resolve(value);
    };

    const timer = setTimeout(() => {
      const err = new Error(`timeout after ${ms}ms`);
      err.code = 'ETIMEDOUT';
      finish(err);
    }, ms);

    sock.on('connect', () => {
      const headers = [
        `Host: ${dev.ip}:${dev.port}`,
        `X-CW3-Token: ${dev.token}`,
        'Accept: application/json',
      ];
      if (payload) {
        headers.push('Content-Type: application/json', `Content-Length: ${Buffer.byteLength(payload)}`);
      }
      headers.push('Connection: close');
      const head = `${payload ? 'POST' : 'GET'} ${pathname} HTTP/1.1\r\n${headers.join('\r\n')}\r\n\r\n`;
      // One write: the in-game parser is happiest when the head and body arrive together.
      sock.write(payload ? head + payload : head);
    });

    sock.on('data', (d) => { buf = Buffer.concat([buf, d]); });
    sock.on('error', (err) => finish(err));
    sock.on('end', () => {
      try { finish(null, parseHttpResponse(buf)); } catch (err) { finish(err); }
    });
  });
}

function parseHttpResponse(buf) {
  const split = buf.indexOf('\r\n\r\n');
  if (split < 0) throw new Error('incomplete HTTP response (no header terminator)');
  const head = buf.slice(0, split).toString('utf8').split('\r\n');
  const status = Number((head[0].split(' ')[1]) || 0);
  let length = -1;
  const headers = {};
  for (const line of head.slice(1)) {
    const i = line.indexOf(':');
    if (i < 0) continue;
    const k = line.slice(0, i).trim().toLowerCase();
    const v = line.slice(i + 1).trim();
    headers[k] = v;
    if (k === 'content-length') length = Number(v);
  }
  const body = buf.slice(split + 4);
  if (length >= 0 && body.length !== length) {
    throw new Error(`short body: got ${body.length} of ${length} bytes`);
  }
  return { status, headers, body };
}

async function api(dev, pathname, body, timeoutMs) {
  const res = await request(dev, pathname, body, timeoutMs);
  const text = res.body.toString('utf8');
  if (res.status === 401) {
    throw new Error('401 bad token — the game probably relaunched and rotated it; wait for the next beacon or update CW3_TOKEN');
  }
  if (!text) throw new Error(`HTTP ${res.status} with empty body`);
  let json;
  try { json = JSON.parse(text); } catch (_) {
    throw new Error(`HTTP ${res.status}, non-JSON body: ${text.slice(0, 200)}`);
  }
  if (json && json.ok === false && json.err) throw new Error(json.err);
  return json;
}

function describeDevice() {
  if (!device.ip || !device.port || !device.token) return 'no device: no beacon received yet';
  const age = Math.round((Date.now() - (device.lastBeaconAt || device.seenAt)) / 1000);
  const portSource = Number(process.env.CW3_PORT) ? 'env' : 'beacon';
  return `device ${device.ip}:${device.port} (${portSource}) token=${device.token.slice(0, 4)}… ` +
    `beacons=${device.beacons} last=${age}s ago ios=${device.ios || '?'}`;
}

function currentDevice() {
  if (!device.ip || !device.port || !device.token) {
    throw new Error('no CW3 device yet — open Cartoon Wars 3 on the phone and wait for a beacon ' +
      '(the game logs a LINK line with port + token). If the LAN blocks broadcast, set CW3_HOST/CW3_PORT/CW3_TOKEN.');
  }
  if (Date.now() - device.seenAt > DEVICE_TTL_MS) {
    // A pinned host+port stays valid without beacons as long as the token is known.
    if (!(PIN_HOST && PIN_PORT && device.token)) {
      throw new Error(`device ${device.ip}:${device.port} went quiet for >${DEVICE_TTL_MS / 1000}s ` +
        '(game backgrounded or killed?). Bring CW3 to the foreground and retry.');
    }
  }
  return device;
}

function sleep(ms) { return new Promise((r) => setTimeout(r, ms)); }

function ok(text, extra) {
  const content = [{ type: 'text', text }];
  if (extra) content.push(...extra);
  return { content };
}

function fail(text) {
  return { content: [{ type: 'text', text }], isError: true };
}

/// Turn a socket failure into the one thing the human should try next.
function hintForTransport(err) {
  const code = err.code || '';
  if (code === 'ETIMEDOUT' || code === 'EHOSTUNREACH' || code === 'ENETUNREACH') {
    return 'Beacon arrives but TCP does not: the game is almost certainly backgrounded ' +
      '(iOS freezes the process, so nothing accepts the connection) — bring Cartoon Wars 3 ' +
      'to the foreground and keep it there while probing. If it is already in the foreground, ' +
      'the router is isolating wireless clients (AP/client isolation) — turn that off, or feed ' +
      'the bridge CW3_HOST/CW3_PORT/CW3_TOKEN from the [LINK] log line over a path that allows unicast.';
  }
  if (code === 'ECONNREFUSED') {
    if (PIN_HOST && /^(127\.|localhost)/.test(device.ip)) {
      return `Nothing is listening on ${device.ip}:${device.port}: the USB tunnel is down or iproxy exited. ` +
        `Start it again: iproxy.exe ${device.port} ${device.port} (phone plugged in, unlocked, Trusted).`;
    }
    return 'Nothing is listening on that port. Either the app relaunched on another port ' +
      '(wait for a fresh beacon) or the link never bound — check the [LINK] line in the game log.';
  }
  if (code === 'ECONNRESET' || code === 'EPIPE') {
    return 'Connection dropped mid-request — token mismatch or the app crashed. Re-read the token from the newest beacon.';
  }
  return 'Unexpected transport failure; see the code above.';
}

// ---------------------------------------------------------------- tools

const TOOLS = [
  {
    name: 'cw3_status',
    description: 'Is the phone link alive? Returns the discovered device, port, launch token and /info payload.',
    inputSchema: { type: 'object', properties: {}, additionalProperties: false },
  },
  {
    name: 'cw3_state',
    description: 'Live game state: GameState pointer, scene, battle mode, in-battle flag, allies/enemies, battle gold, score, drop slots, adventure bonus/earned, decoded wallet (gold/green/purple), daily/quest points, plus a raw hex dump of the wallet region (GS+0x150D80, 128 bytes).',
    inputSchema: { type: 'object', properties: {}, additionalProperties: false },
  },
  {
    name: 'cw3_log',
    description: 'Tail the in-game CW3Client log. Cursor is kept server-side, so repeated calls return only new lines. Use reset:true to re-read from the start of the ring buffer.',
    inputSchema: {
      type: 'object',
      properties: {
        since: { type: 'number', description: 'Absolute line index to start after; omit to use the server-side cursor' },
        max: { type: 'number', description: 'Maximum lines to return (default 200)' },
        reset: { type: 'boolean', description: 'Restart from the oldest line still in the ring buffer' },
      },
      additionalProperties: false,
    },
  },
  {
    name: 'cw3_hooks',
    description: 'Hook installation status table from the tweak (OK/FAIL plus resolved address).',
    inputSchema: { type: 'object', properties: {}, additionalProperties: false },
  },
  {
    name: 'cw3_act',
    description: 'Fire one tweak one-tap action on the live game. Names: instantWin, healAllies, pushEnemiesBack, pullEnemiesFront, injectDrops, injectGold (arg = amount), applyScore, applyGunnerKills, applyTowerFloor, applyRaidSeq, mailSpam (arg = count), unlockAllStars, softenWinMap, applyWalletBypassNow, applyDailyBypassNow, claimLobby306 (explicit cmd306 claim probe), probe216 (arg = rowId; explicit cmd216 reward probe, may consume card/unit), bypassAllNow, bypassOff, replayPacket (last real wire frame, fresh seq), spamWin (arg = count), applyOnce, setBattleGold (arg = total), instantWinBattle, macroLearn (arg = slot), macroStop, macroLoop (arg = 1/0), macroReplay (arg = slot), macroClear (arg = slot), macroStatus.',
    inputSchema: {
      type: 'object',
      properties: {
        name: { type: 'string', description: 'Action name' },
        arg: { type: 'number', description: 'Optional integer argument' },
      },
      required: ['name'],
      additionalProperties: false,
    },
  },
  {
    name: 'cw3_tap',
    description: 'Tap the live game view at (x,y) in view points (the 812x375 landscape view). Drives bzGameMainView touchesBegan/Moved/Ended with a synthetic touch; optional holdMs 20..2000.',
    inputSchema: {
      type: 'object',
      properties: {
        x: { type: 'number', description: 'X in view points' },
        y: { type: 'number', description: 'Y in view points' },
        holdMs: { type: 'number', description: 'Optional touch hold in ms (20..2000, default 60)' },
      },
      required: ['x', 'y'],
      additionalProperties: false,
    },
  },
  {
    name: 'cw3_swipe',
    description: 'Swipe the live game view from (x1,y1) to (x2,y2) in view points over ms milliseconds (80..3000, default 500).',
    inputSchema: {
      type: 'object',
      properties: {
        x1: { type: 'number' }, y1: { type: 'number' }, x2: { type: 'number' }, y2: { type: 'number' },
        ms: { type: 'number', description: 'Optional duration in ms (80..3000, default 500)' },
      },
      required: ['x1', 'y1', 'x2', 'y2'],
      additionalProperties: false,
    },
  },
  {
    name: 'cw3_mem_read',
    description: 'Read process memory at an absolute address or a module RVA. Addresses are hex strings ("0x1a2b3c").',
    inputSchema: {
      type: 'object',
      properties: {
        addr: { type: 'string', description: 'Absolute address, hex' },
        rva: { type: 'string', description: 'Module RVA, hex (imagebase 0x100000000 + slide)' },
        size: { type: 'number', description: 'Bytes to read, 1..65536 (default 16)' },
      },
      additionalProperties: false,
    },
  },
  {
    name: 'cw3_mem_write',
    description: 'Write process memory at an absolute address or module RVA. Provide hex bytes, or int with an optional size 1..8.',
    inputSchema: {
      type: 'object',
      properties: {
        addr: { type: 'string', description: 'Absolute address, hex' },
        rva: { type: 'string', description: 'Module RVA, hex' },
        hex: { type: 'string', description: 'Bytes as hex, e.g. "01000000"' },
        int: { type: 'number', description: 'Integer value to write little-endian' },
        size: { type: 'number', description: 'Width for int writes, 1..8 (default 8)' },
      },
      additionalProperties: false,
    },
  },
  {
    name: 'cw3_enc',
    description: 'Decode an EncryptedInt / EncryptedInt64 at an address by calling its own vtable getter (slot 16 by default, 40 for arrays). Use wide:1 for int64.',
    inputSchema: {
      type: 'object',
      properties: {
        addr: { type: 'string', description: 'Absolute address of the EncryptedInt object, hex' },
        vt: { type: 'number', description: 'Vtable slot for the getter (default 16, arrays use 40)' },
        wide: { type: 'boolean', description: 'Call as int64 getter' },
      },
      required: ['addr'],
      additionalProperties: false,
    },
  },
  {
    name: 'cw3_cfg',
    description: 'Set one DS3Config field live (prefix must be on the allowlist: auto/drop/gold/score/slot/gunner/tower/raid/net/log/playtime/burst/wallet/daily/team/shop) and save it to disk.',
    inputSchema: {
      type: 'object',
      properties: {
        key: { type: 'string', description: 'DS3Config property name' },
        value: { description: 'New value (number, boolean or string)' },
      },
      required: ['key', 'value'],
      additionalProperties: false,
    },
  },
  {
    name: 'cw3_shot',
    description: 'Screenshot the game window on the phone and save it as PNG on the laptop; returns the path. OpenGL surfaces often come back black — treat that as a limitation, not a failure.',
    inputSchema: {
      type: 'object',
      properties: { path: { type: 'string', description: 'Optional destination path' } },
      additionalProperties: false,
    },
  },
  {
    name: 'cw3_macro',
    description: 'Drive the auto-loop macro inside the game. action=learn (slot 0 = ENTRY menu→battle, 1 = NEXT result→next battle), stop, loop (on:true/false), replay (slot), clear (slot), status.',
    inputSchema: {
      type: 'object',
      properties: {
        action: { type: 'string', description: 'learn | stop | loop | replay | clear | status' },
        slot: { type: 'number', description: '0 = ENTRY, 1 = NEXT (default 1)' },
        on: { type: 'boolean', description: 'For action=loop: true to start looping, false to stop' },
      },
      required: ['action'],
      additionalProperties: false,
    },
  },
  {
    name: 'cw3_entities',
    description: 'List live entities from the game pool (600 slots, stride 408): team, type, sprite id, hp/maxhp, atk, position and the absolute address of each slot. Use it to find a stuck enemy or to write one entity field.',
    inputSchema: {
      type: 'object',
      properties: {
        filter: { type: 'string', description: 'all | enemy | ally (default all)' },
        max: { type: 'number', description: 'Max rows to print (default 25, cap 200)' },
      },
      additionalProperties: false,
    },
  },
  {
    name: 'cw3_watch',
    description: 'Poll one memory region for N seconds and return only the samples that changed. Use it to see which field moves when a battle ends, or whether the server overwrites a value you just wrote. Max 25s per call.',
    inputSchema: {
      type: 'object',
      properties: {
        addr: { type: 'string', description: 'Absolute address, hex' },
        size: { type: 'number', description: 'Bytes per sample, 1..256 (default 16)' },
        seconds: { type: 'number', description: 'Watch window, 1..25 (default 10)' },
        intervalMs: { type: 'number', description: 'Sample period, 200..5000 (default 500)' },
      },
      required: ['addr'],
      additionalProperties: false,
    },
  },
];

async function callTool(name, args) {
  const dev = currentDevice();

  if (name === 'cw3_status') {
    if (!device.ip || !device.port || !device.token) return ok(describeDevice());
    let info;
    try {
      info = await api(device, '/info', undefined, 5000);
    } catch (err) {
      return ok(`${describeDevice()}\nHTTP /info FAILED: ${err.code ? err.code + ' ' : ''}${err.message}\n` +
        hintForTransport(err));
    }
    return ok(`${describeDevice()}\nUP ios=${info.ios} model=${info.model} pid=${info.pid} ` +
      `uptime=${info.uptime}s requests=${info.requests} slide=${info.slide} imagebase=${info.imagebase}`);
  }

  if (name === 'cw3_state') {
    const st = await api(dev, '/state');
    const head = `gs=${st.gs} scene=${st.scene} mode=${st.mode} inBattle=${st.inBattle} ` +
      `allies=${st.allies} enemies=${st.enemies} gold=${st.gold} score=${st.score} towerFloor=${st.towerFloor} ` +
      `drops=[${st.drops}] advBonus=${st.adventureBonus} advEarned=${st.adventureEarned} ticks=${st.ticks}`;
    const extra = st.walletRaw ? `\nwalletRaw(GS+0x150D80,128B)=${st.walletRaw}` : '';
    const caps = st.stageCaps ? `\nstageCaps=${JSON.stringify(st.stageCaps)}` : '';
    const wallet = (st.walletGold !== undefined)
      ? `\nwallet gold=${st.walletGold} green=${st.walletGreen} purple=${st.walletPurple}` +
        (st.walletPaidGold !== undefined ? ` paidGold=${st.walletPaidGold} paidCrystal=${st.walletPaidCrystal}` : '') : '';
    const daily = (st.dailyEasy !== undefined)
      ? `\ndaily easy=${st.dailyEasy} normal=${st.dailyNormal} hard=${st.dailyHard} quest=${st.questPoint} point=${st.challengePoint}` : '';
    return ok(head + extra + caps + wallet + daily);
  }

  if (name === 'cw3_log') {
    const max = Math.min(Math.max(args.max || 200, 1), 2000);
    let since = args.reset ? 0 : (typeof args.since === 'number' ? args.since : logCursor);
    const q = await api(dev, `/log?since=${since}&max=${max}`);
    logCursor = q.next;
    if (!q.lines.length) return ok(`no new lines (cursor ${q.next})`);
    const note = q.dropped ? `\n[dropped: ring buffer wrapped before the cursor]\n` : '';
    return ok(note + q.lines.join('\n') + `\n[cursor ${q.next}, ${q.lines.length} new line(s)]`);
  }

  if (name === 'cw3_hooks') {
    const q = await api(dev, '/hooks');
    const rows = Object.keys(q.hooks).sort().map((k) => {
      const h = q.hooks[k];
      return `${h.ok ? 'OK  ' : 'FAIL'} ${k} @${h.addr} ${h.detail}`;
    });
    return ok(rows.join('\n') || 'no hooks recorded');
  }

  if (name === 'cw3_act') {
    const q = await api(dev, '/act', { name: args.name, arg: args.arg });
    return ok(`${args.name} -> ${q.result || 'done'}`);
  }

  if (name === 'cw3_tap') {
    const q = await api(dev, '/tap', { x: args.x, y: args.y, holdMs: args.holdMs });
    return ok(`tap (${args.x}, ${args.y}) -> sent (${q.holdMs}ms)`);
  }

  if (name === 'cw3_swipe') {
    const q = await api(dev, '/swipe', { x1: args.x1, y1: args.y1, x2: args.x2, y2: args.y2, ms: args.ms });
    return ok(`swipe (${args.x1}, ${args.y1}) -> (${args.x2}, ${args.y2}) -> sent (${q.ms}ms)`);
  }

  if (name === 'cw3_mem_read') {
    const q = await api(dev, '/mem', { op: 'read', addr: args.addr, rva: args.rva, size: args.size });
    return ok(`${q.addr} +${q.size} = ${q.hex}\nint64=${q.int}`);
  }

  if (name === 'cw3_mem_write') {
    const body = { op: 'write', addr: args.addr, rva: args.rva };
    if (args.hex !== undefined) body.hex = args.hex;
    if (args.int !== undefined) body.int = args.int;
    if (args.size !== undefined) body.size = args.size;
    const q = await api(dev, '/mem', body);
    return ok(`wrote ${q.size} byte(s) at ${q.addr}`);
  }

  if (name === 'cw3_enc') {
    const q = await api(dev, '/enc', { addr: args.addr, vt: args.vt, wide: args.wide ? 1 : 0 });
    return ok(`${q.addr} vt=${q.vt} getter=${q.fn} -> ${q.value}`);
  }

  if (name === 'cw3_cfg') {
    const q = await api(dev, '/cfg', { key: args.key, value: args.value });
    return ok(`${q.key} = ${JSON.stringify(q.value)} (saved)`);
  }

  if (name === 'cw3_macro') {
    const slot = Number(args.slot === undefined ? 1 : args.slot);
    const map = {
      learn: ['macroLearn', slot],
      stop: ['macroStop', 0],
      loop: ['macroLoop', args.on ? 1 : 0],
      replay: ['macroReplay', slot],
      clear: ['macroClear', slot],
      status: ['macroStatus', 0],
    };
    const entry = map[args.action];
    if (!entry) throw new Error(`action must be one of ${Object.keys(map).join(', ')}`);
    const q = await api(device, '/act', { name: entry[0], arg: entry[1] });
    return ok(`${args.action} -> ${q.result || 'done'}`);
  }

  if (name === 'cw3_entities') {
    const st = await api(device, '/state');
    const POOL_OFF = 0x1360n, STRIDE = 408n, COUNT = 600n;
    const PER_CHUNK = 40n;
    const pool = BigInt(st.gs) + POOL_OFF;
    const filter = args.filter || 'all';
    const limit = Math.min(Math.max(Number(args.max || 25), 1), 200);
    const rows = [];
    const counts = { ally: 0, enemy: 0 };
    for (let i = 0n; i < COUNT; i += PER_CHUNK) {
      const base = pool + i * STRIDE;
      const size = Number((COUNT - i < PER_CHUNK ? COUNT - i : PER_CHUNK) * STRIDE);
      const q = await api(device, '/mem', { op: 'read', addr: '0x' + base.toString(16), size });
      const buf = Buffer.from(q.hex, 'hex');
      for (let off = 0; off + 408 <= buf.length; off += 408) {
        if (buf[off] !== 1) continue;
        const idx = Number(i) + off / 408;
        const team = buf[off + 28];
        const kind = team === 1 ? 'ally' : 'enemy';
        counts[kind]++;
        if (filter !== 'all' && filter !== kind) continue;
        const addr = '0x' + (base + BigInt(off)).toString(16);
        rows.push(`idx=${idx} ${kind} type=${buf.readInt32LE(off + 20)} sprite=${buf.readInt32LE(off + 24)} ` +
          `hp=${buf.readBigInt64LE(off + 120)}/${buf.readBigInt64LE(off + 112)} atk=${buf.readBigInt64LE(off + 128)} ` +
          `pos=${buf.readFloatLE(off + 4).toFixed(1)},${buf.readFloatLE(off + 8).toFixed(1)} addr=${addr}`);
      }
    }
    const head = `entities: ${counts.ally} ally, ${counts.enemy} enemy (filter=${filter})`;
    const shown = rows.slice(0, limit);
    const more = rows.length > shown.length ? `\n… ${rows.length - shown.length} more` : '';
    return ok(`${head}\n${shown.join('\n')}${more}`);
  }

  if (name === 'cw3_watch') {
    const size = Math.min(Math.max(Number(args.size || 16), 1), 256);
    const seconds = Math.min(Math.max(Number(args.seconds || 10), 1), 25);
    const intervalMs = Math.min(Math.max(Number(args.intervalMs || 500), 200), 5000);
    const rows = [];
    let prev = null;
    const startedAt = Date.now();
    const end = startedAt + seconds * 1000;
    while (Date.now() < end) {
      let line;
      try {
        const q = await api(device, '/mem', { op: 'read', addr: args.addr, size });
        if (q.hex !== prev) {
          prev = q.hex;
          line = `+${String(Date.now() - startedAt).padStart(5)}ms ${q.hex} int=${q.int}`;
        }
      } catch (err) {
        line = `+${String(Date.now() - startedAt).padStart(5)}ms ERR ${err.code || ''} ${err.message}`;
      }
      if (line) rows.push(line);
      if (Date.now() >= end) break;
      await sleep(intervalMs);
    }
    const head = `watch ${args.addr} size=${size} every ${intervalMs}ms for ${seconds}s`;
    return ok(`${head}\n${rows.length ? rows.join('\n') : 'no change in the window'}`);
  }

  if (name === 'cw3_shot') {
    const res = await request(dev, '/shot');
    if (res.status !== 200) throw new Error(`screenshot failed: HTTP ${res.status} ${res.body.toString('utf8').slice(0, 120)}`);
    const out = args.path || path.join(os.tmpdir(), `cw3-shot-${Date.now()}.png`);
    fs.writeFileSync(out, res.body);
    return ok(`saved ${res.body.length} bytes to ${out}`);
  }

  throw new Error(`unknown tool ${name}`);
}

// ---------------------------------------------------------------- MCP

function send(msg) {
  process.stdout.write(JSON.stringify(msg) + '\n');
}

function reply(id, result) { send({ jsonrpc: '2.0', id, result }); }
function replyError(id, code, message) { send({ jsonrpc: '2.0', id, error: { code, message } }); }

async function handle(msg) {
  const { id, method, params } = msg;
  const isNotification = id === undefined || id === null;

  if (method === 'initialize') {
    const asked = params && params.protocolVersion;
    reply(id, {
      protocolVersion: PROTOCOL_VERSIONS.includes(asked) ? asked : PROTOCOL_VERSIONS[0],
      capabilities: { tools: { listChanged: false } },
      serverInfo: { name: 'cw3-link', version: '1.0.0' },
    });
    return;
  }
  if (method === 'notifications/initialized' || method === 'notifications/cancelled') return;
  if (method === 'ping') { if (!isNotification) reply(id, {}); return; }

  if (method === 'tools/list') {
    reply(id, { tools: TOOLS });
    return;
  }
  if (method === 'tools/call') {
    const name = params && params.name;
    const args = (params && params.arguments) || {};
    try {
      reply(id, await callTool(name, args));
    } catch (err) {
      reply(id, fail(`${name}: ${err.message}`));
    }
    return;
  }
  if (method === 'resources/list') { reply(id, { resources: [] }); return; }
  if (method === 'prompts/list') { reply(id, { prompts: [] }); return; }
  if (isNotification) return;
  replyError(id, -32601, `method not found: ${method}`);
}

function main() {
  startBeacon();
  process.stderr.write('[cw3-bridge] MCP stdio ready\n');

  let buffer = '';
  process.stdin.setEncoding('utf8');
  process.stdin.on('data', (chunk) => {
    buffer += chunk;
    let idx;
    while ((idx = buffer.indexOf('\n')) >= 0) {
      const line = buffer.slice(0, idx).trim();
      buffer = buffer.slice(idx + 1);
      if (!line) continue;
      let msg;
      try { msg = JSON.parse(line); } catch (_) {
        process.stderr.write(`[cw3-bridge] bad JSON line: ${line.slice(0, 200)}\n`);
        continue;
      }
      handle(msg).catch((err) => {
        process.stderr.write(`[cw3-bridge] handler error: ${err.message}\n`);
      });
    }
  });
  process.stdin.on('end', () => process.exit(0));
}

main();
