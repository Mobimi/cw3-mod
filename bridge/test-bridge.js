#!/usr/bin/env node
/**
 * End-to-end check for the laptop half of the CW3 link.
 *
 * Starts bridge/mock-device.js (same routes + beacon as src/DS3Link.mm),
 * spawns bridge/cw3-bridge.js as an MCP stdio server, then drives the real
 * JSON-RPC handshake and asserts every tool. Exit code 0 means the bridge is
 * good; the phone side is still only proven by a compiled build.
 */

'use strict';

const { spawn } = require('child_process');
const path = require('path');
const fs = require('fs');
const os = require('os');

const results = [];
let failures = 0;

function check(name, condition, detail) {
  const ok = !!condition;
  if (!ok) failures++;
  results.push(`${ok ? 'PASS' : 'FAIL'}  ${name}${detail && !ok ? `\n        ${detail}` : ''}`);
}

function sleep(ms) { return new Promise((r) => setTimeout(r, ms)); }

function startChild(file, label, withStdin, extraEnv) {
  const child = spawn(process.execPath, [path.join(__dirname, file)], {
    stdio: [withStdin ? 'pipe' : 'ignore', 'pipe', 'pipe'],
    env: Object.assign({}, process.env, extraEnv || {}),
  });
  child.stderr.on('data', (d) => process.stderr.write(`[${label}!] ${d.toString().trim()}\n`));
  // child stdout is the MCP protocol stream; only surface it for the mock.
  if (!withStdin) child.stdout.on('data', (d) => process.stderr.write(`[${label}] ${d.toString().trim()}\n`));
  return child;
}

function makeClient(child) {
  let buf = '';
  let nextId = 1;
  const pending = new Map();

  child.stdout.on('data', (d) => {
    buf += d.toString('utf8');
    let i;
    while ((i = buf.indexOf('\n')) >= 0) {
      const line = buf.slice(0, i).trim();
      buf = buf.slice(i + 1);
      if (!line) continue;
      let msg;
      try { msg = JSON.parse(line); } catch (_) {
        process.stderr.write(`[bridge out] unparseable: ${line}\n`);
        continue;
      }
      const waiter = pending.get(msg.id);
      if (waiter) { pending.delete(msg.id); waiter(msg); }
    }
  });

  return {
    notify(method, params) {
      child.stdin.write(JSON.stringify({ jsonrpc: '2.0', method, params }) + '\n');
    },
    rpc(method, params) {
      const id = nextId++;
      return new Promise((resolve, reject) => {
        pending.set(id, resolve);
        child.stdin.write(JSON.stringify({ jsonrpc: '2.0', id, method, params }) + '\n');
        setTimeout(() => {
          if (pending.has(id)) { pending.delete(id); reject(new Error(`timeout on ${method}`)); }
        }, 15000);
      });
    },
    async call(name, args) {
      const res = await this.rpc('tools/call', { name, arguments: args || {} });
      return res.result || res;
    },
    text(res) {
      return (res.content || []).map((c) => c.text || '').join('\n');
    },
  };
}

async function main() {
  console.log(`node ${process.version}`);

  // Use a private beacon port so a live DSH bridge holding udp/8792 cannot steal
  // the mock's packets (Windows delivers a datagram to one bound socket).
  const TEST_BEACON_PORT = '8892';

  const mock = startChild('mock-device.js', 'mock', false, { MOCK_BEACON_PORT: TEST_BEACON_PORT });
  await sleep(700);

  const bridge = startChild('cw3-bridge.js', 'bridge', true, { CW3_BEACON_PORT: TEST_BEACON_PORT });
  const mcp = makeClient(bridge);
  await sleep(1600); // let at least one beacon arrive

  try {
    const init = await mcp.rpc('initialize', {
      protocolVersion: '2025-06-18',
      capabilities: {},
      clientInfo: { name: 'cw3-test', version: '1.0.0' },
    });
    check('initialize negotiates a protocol version',
      init.result && init.result.protocolVersion === '2025-06-18',
      JSON.stringify(init));
    check('initialize declares the tools capability',
      init.result && init.result.capabilities && init.result.capabilities.tools,
      JSON.stringify(init.result && init.result.capabilities));
    mcp.notify('notifications/initialized');

    const list = await mcp.rpc('tools/list', {});
    const tools = (list.result && list.result.tools) || [];
    const names = tools.map((t) => t.name);
    check('tools/list returns the full toolset', tools.length >= 10, names.join(','));
    for (const required of ['cw3_status', 'cw3_state', 'cw3_log', 'cw3_act', 'cw3_mem_read', 'cw3_cfg', 'cw3_shot']) {
      check(`tool present: ${required}`, names.includes(required), names.join(','));
    }
    check('every tool has an object inputSchema',
      tools.every((t) => t.inputSchema && t.inputSchema.type === 'object'));
    const actTool = tools.find((t) => t.name === 'cw3_act');
    check('cw3_act advertises the extended action set',
      ['applyGunnerKills', 'applyTowerFloor', 'applyRaidSeq', 'mailSpam', 'unlockAllStars', 'softenWinMap', 'claimLobby306', 'probe216']
        .every((name) => actTool && actTool.description.includes(name)),
      actTool && actTool.description);

    const status = mcp.text(await mcp.call('cw3_status'));
    check('cw3_status finds the device through the UDP beacon',
      status.includes('127.0.0.1:8791'), status);
    check('cw3_status reports the token prefix', /token=[0-9a-f]{4}…/.test(status), status);

    const state = mcp.text(await mcp.call('cw3_state'));
    check('cw3_state renders the snapshot', state.includes('gs=0x1a2b3c4d0') && state.includes('gold=8000'), state);
    check('cw3_state includes the wallet dump', state.includes('walletRaw(GS+0x150D80,128B)=ab'), state.slice(0, 200));
    check('cw3_state renders decoded wallet and daily points',
      state.includes('wallet gold=99999999 green=99999 purple=999999') &&
      state.includes('paidGold=123456 paidCrystal=7890') &&
      state.includes('daily easy=999999 normal=999999 hard=999999 quest=999999 point=999999'), state);

    const log1 = mcp.text(await mcp.call('cw3_log', {}));
    check('cw3_log returns seeded lines', log1.includes('CW3Client v3.0.0'), log1.slice(0, 200));
    check('cw3_log reports its cursor', /\[cursor \d+/.test(log1), log1.slice(-160));
    const log2 = mcp.text(await mcp.call('cw3_log', {}));
    check('cw3_log advances the cursor instead of replaying', /no new lines|\[cursor/.test(log2), log2.slice(0, 200));

    const hooks = mcp.text(await mcp.call('cw3_hooks'));
    check('cw3_hooks lists hook rows', hooks.includes('bzGameMainView::mainLoop'), hooks);

    const act = mcp.text(await mcp.call('cw3_act', { name: 'instantWin' }));
    check('cw3_act fires an action', act.includes('instantWin -> instantWin fired'), act);
    const towerAct = mcp.text(await mcp.call('cw3_act', { name: 'applyTowerFloor' }));
    check('cw3_act forwards new exploit actions', towerAct.includes('applyTowerFloor -> applyTowerFloor fired'), towerAct);
    const claimAct = mcp.text(await mcp.call('cw3_act', { name: 'claimLobby306' }));
    check('cw3_act forwards the explicit lobby claim probe', claimAct.includes('claimLobby306 -> claimLobby306 fired'), claimAct);
    const probe216 = mcp.text(await mcp.call('cw3_act', { name: 'probe216', arg: 123 }));
    check('cw3_act forwards the explicit cmd216 probe with row id', probe216.includes('probe216 -> probe216 fired'), probe216);
    const tap = mcp.text(await mcp.call('cw3_tap', { x: 100, y: 200 }));
    check('cw3_tap sends a synthetic touch', tap.includes('tap (100, 200) -> sent (60ms)'), tap);
    const swipe = mcp.text(await mcp.call('cw3_swipe', { x1: 300, y1: 200, x2: 100, y2: 200, ms: 400 }));
    check('cw3_swipe sends a synthetic swipe',
      swipe.includes('swipe (300, 200) -> (100, 200) -> sent (400ms)'), swipe);

    const mem = mcp.text(await mcp.call('cw3_mem_read', { addr: '0x1000', size: 8 }));
    check('cw3_mem_read returns hex + int', /0x1000 \+8 = [0-9a-f]{16}/.test(mem), mem);

    const wmem = mcp.text(await mcp.call('cw3_mem_write', { addr: '0x2000', hex: '01020304' }));
    check('cw3_mem_write reports bytes written', /wrote 8 byte\(s\)/.test(wmem), wmem);

    const cfg = mcp.text(await mcp.call('cw3_cfg', { key: 'netRingOn', value: true }));
    check('cw3_cfg confirms the saved value', cfg.includes('netRingOn = true'), cfg);

    const enc = mcp.text(await mcp.call('cw3_enc', { addr: '0x3000', wide: true }));
    check('cw3_enc decodes through the vtable', enc.includes('-> 9999999'), enc);

    const shotPath = path.join(os.tmpdir(), `cw3-test-${Date.now()}.png`);
    const shot = mcp.text(await mcp.call('cw3_shot', { path: shotPath }));
    check('cw3_shot saves a PNG', shot.includes('saved') && fs.existsSync(shotPath) && fs.statSync(shotPath).size > 40, shot);
    if (fs.existsSync(shotPath)) fs.unlinkSync(shotPath);

    const macro = mcp.text(await mcp.call('cw3_macro', { action: 'learn', slot: 1 }));
    check('cw3_macro drives the loop actions', macro.includes('learn ->'), macro);
    const macroStatus = mcp.text(await mcp.call('cw3_macro', { action: 'status' }));
    check('cw3_macro status returns the device answer', macroStatus.length > 0, macroStatus);

    const ents = mcp.text(await mcp.call('cw3_entities', { filter: 'enemy', max: 3 }));
    check('cw3_entities scans the pool', /entities: \d+ ally, \d+ enemy/.test(ents), ents.slice(0, 200));

    const watch = mcp.text(await mcp.call('cw3_watch', { addr: '0x1000', size: 8, seconds: 1, intervalMs: 200 }));
    check('cw3_watch samples a region', watch.includes('watch 0x1000 size=8') && /^\s*\+\s*\d+ms/m.test(watch), watch);

    const unknown = await mcp.call('cw3_nope', {});    check('unknown tool is reported as an error',
      unknown.isError === true && mcp.text(unknown).includes('unknown tool'), JSON.stringify(unknown));

    const ping = await mcp.rpc('tools/call', { name: 'cw3_mem_read', arguments: {} });
    check('missing address is a tool error, not a crash',
      ping.result && ping.result.isError === true, JSON.stringify(ping.result).slice(0, 200));
  } catch (err) {
    failures++;
    results.push(`FAIL  harness threw: ${err.message}`);
  } finally {
    bridge.kill();
    mock.kill();
  }

  console.log(results.join('\n'));
  console.log(`\n${results.length - failures}/${results.length} checks passed`);
  process.exit(failures === 0 ? 0 : 1);
}

main();
