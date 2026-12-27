#!/usr/bin/env node
/**
 * Fake CW3Link device for testing bridge/cw3-bridge.js on the laptop.
 * Serves the same routes as src/DS3Link.mm and unicasts the beacon to loopback
 * (a real 255.255.255.255 broadcast does not cross loopback, so the beacon is
 * sent directly to 127.0.0.1:8792 where the bridge listens).
 */

'use strict';

const http = require('http');
const dgram = require('dgram');
const crypto = require('crypto');

const PORT = Number(process.env.MOCK_PORT || 8791);
const BEACON_PORT = Number(process.env.MOCK_BEACON_PORT || 8792);
const TOKEN = process.env.MOCK_TOKEN || 'deadbeefcafebabe';

// 1x1 transparent PNG
const PNG = Buffer.from(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
  'base64'
);

const logs = [];
let totalLines = 0;
let requests = 0;
const startedAt = Date.now();

// Seed a ring buffer that looks like the real tweak's output.
for (const line of [
  '[21:00:00.000][INFO][INIT] === CW3Client v3.0.0 ULTIMATE session started ===',
  '[21:00:00.001][INFO][INIT] ASLR slide: 0x100000000 | ImageBase: 0x200000000',
  '[21:00:00.010][ HOOK][HOOK] bzGameMainView::mainLoop @ 0x1234 -> OK',
  '[21:00:00.020][INFO][LINK] LINK 8791 tok=deadbeefcafebabe ip=127.0.0.1',
  '[21:00:05.000][NET ][TXWIRE] cmd=108 seq=7 len=44',
]) {
  logs.push(line);
  totalLines++;
}
if (logs.length > 2000) logs.splice(0, logs.length - 2000);

function json(res, code, obj) {
  const body = Buffer.from(JSON.stringify(obj));
  res.writeHead(code, { 'Content-Type': 'application/json', 'Content-Length': body.length });
  res.end(body);
}

function readBody(req) {
  return new Promise((resolve) => {
    const chunks = [];
    req.on('data', (c) => chunks.push(c));
    req.on('end', () => {
      const text = Buffer.concat(chunks).toString('utf8');
      if (!text) return resolve({});
      try { resolve(JSON.parse(text)); } catch (_) { resolve({}); }
    });
  });
}

const server = http.createServer(async (req, res) => {
  requests++;
  const url = new URL(req.url, 'http://device');
  if (req.headers['x-cw3-token'] !== TOKEN) {
    return json(res, 401, { ok: false, err: 'bad token' });
  }

  if (url.pathname === '/info') {
    return json(res, 200, {
      ok: true, port: PORT, ip: '127.0.0.1', pid: 4242,
      uptime: Math.floor((Date.now() - startedAt) / 1000), requests,
      slide: 4096, imagebase: 4294971392, ios: '16.5', model: 'iPhone',
    });
  }
  if (url.pathname === '/state') {
    return json(res, 200, {
      ok: true, gs: '0x1a2b3c4d0', scene: 2, mode: 3, inBattle: true,
      allies: 5, enemies: 3, gold: 8000, score: 100, towerFloor: 0,
      drops: [0, 0, 0, 0, 0], ticks: 42,
      adventureBonus: 1000, adventureEarned: 7000,
      walletRaw: 'ab'.repeat(128),
      walletGold: 99999999, walletGreen: 99999, walletPurple: 999999,
      walletPaidGold: 123456, walletPaidCrystal: 7890,
      dailyEasy: 999999, dailyNormal: 999999, dailyHard: 999999,
      questPoint: 999999, challengePoint: 999999,
      stageCaps: { '200': 8000 },
    });
  }
  if (url.pathname === '/log') {
    let since = Number(url.searchParams.get('since') || 0);
    const max = Math.min(Math.max(Number(url.searchParams.get('max') || 400), 1), 5000);
    const firstAbs = totalLines > logs.length ? totalLines - logs.length : 0;
    let dropped = false;
    if (since < firstAbs) { since = firstAbs; dropped = true; }
    if (since > totalLines) since = totalLines;
    let slice = logs.slice(since - firstAbs);
    if (slice.length > max) { slice = slice.slice(slice.length - max); dropped = true; }
    return json(res, 200, { ok: true, lines: slice, next: totalLines, dropped });
  }
  if (url.pathname === '/hooks') {
    return json(res, 200, { ok: true, hooks: {
      'bzGameMainView::mainLoop': { ok: true, addr: '0x1234', detail: 'GameSpeed' },
      'ClinetConnector::Send:length:': { ok: true, addr: '0x2345', detail: 'Socket Send logger' },
    } });
  }
  if (url.pathname === '/shot') {
    res.writeHead(200, { 'Content-Type': 'image/png', 'Content-Length': PNG.length });
    return res.end(PNG);
  }

  const body = await readBody(req);

  if (url.pathname === '/mem') {
    if (!body.addr && !body.rva) {
      return json(res, 200, { ok: false, err: 'need addr or rva' });
    }
    if (body.op === 'write') {
      return json(res, 200, { ok: true, addr: body.addr || '0x1000', size: 8 });
    }
    const size = Number(body.size || 16);
    return json(res, 200, {
      ok: true, addr: body.addr || '0x1000', size,
      hex: crypto.randomBytes(size).toString('hex'), int: 12345,
    });
  }
  if (url.pathname === '/act') {
    return json(res, 200, { ok: true, action: body.name, result: `${body.name} fired` });
  }
  if (url.pathname === '/tap') {
    return json(res, 200, { ok: true, tap: [body.x, body.y], holdMs: body.holdMs || 60 });
  }
  if (url.pathname === '/swipe') {
    return json(res, 200, { ok: true, swipe: [body.x1, body.y1, body.x2, body.y2], ms: body.ms || 500 });
  }
  if (url.pathname === '/cfg') {
    return json(res, 200, { ok: true, key: body.key, value: body.value });
  }
  if (url.pathname === '/enc') {
    return json(res, 200, { ok: true, addr: body.addr, vt: '0x2000', fn: '0x3000', value: 9999999 });
  }
  return json(res, 404, { ok: false, err: 'no such route' });
});

server.listen(PORT, '0.0.0.0', () => {
  console.log(`[mock] device on 0.0.0.0:${PORT} token=${TOKEN}`);
});

const beacon = dgram.createSocket('udp4');
const packet = Buffer.from(`CW3LINK1 ${PORT} ${TOKEN} 127.0.0.1 ios16.5 com.gamevil.cartoonwars3.mock`);
setInterval(() => {
  beacon.send(packet, BEACON_PORT, '127.0.0.1', () => { /* best effort */ });
}, 500);

// Keep the log alive so cw3_log has something new to show.
setInterval(() => {
  logs.push(`[${new Date().toISOString()}][NET ][TXWIRE] tick=${totalLines}`);
  totalLines++;
  if (logs.length > 2000) logs.splice(0, logs.length - 2000);
}, 1000);

process.on('SIGTERM', () => {
  try { beacon.close(); } catch (_) {}
  server.close(() => process.exit(0));
});
