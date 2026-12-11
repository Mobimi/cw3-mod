#!/usr/bin/env node
/**
 * Wire-level probe: capture one CW3 beacon (so we learn the exact token), then
 * try several header layouts against the in-game HTTP server and print what the
 * device answers. Run only while the MCP bridge is disabled (both want udp/8792).
 */

'use strict';

const dgram = require('dgram');
const net = require('net');

const BEACON_PORT = Number(process.env.CW3_BEACON_PORT || 8792);
const BEACON_WAIT_MS = 15000;

function sniffBeacon() {
  return new Promise((resolve, reject) => {
    const sock = dgram.createSocket({ type: 'udp4', reuseAddr: true });
    const timer = setTimeout(() => {
      try { sock.close(); } catch (_) {}
      reject(new Error('no beacon within 15s (is the game in the foreground?)'));
    }, BEACON_WAIT_MS);
    sock.on('message', (msg, rinfo) => {
      const text = msg.toString('utf8').trim();
      if (!text.startsWith('CW3LINK1 ')) return;
      clearTimeout(timer);
      try { sock.close(); } catch (_) {}
      resolve({ text, from: rinfo.address, port: rinfo.port });
    });
    sock.on('error', (e) => { clearTimeout(timer); reject(e); });
    sock.bind(BEACON_PORT);
  });
}

function talk(ip, port, rawRequest) {
  return new Promise((resolve) => {
    const sock = net.connect({ host: ip, port });
    let buf = Buffer.alloc(0);
    const timer = setTimeout(() => { sock.destroy(); resolve(`TIMEOUT (${buf.length} bytes so far)`); }, 4000);
    sock.on('connect', () => sock.write(rawRequest));
    sock.on('data', (d) => { buf = Buffer.concat([buf, d]); });
    sock.on('error', (e) => { clearTimeout(timer); resolve(`ERR ${e.code} ${e.message}`); });
    sock.on('end', () => {
      clearTimeout(timer);
      const text = buf.toString('utf8');
      const line = text.split('\r\n')[0] || '(empty)';
      const body = text.split('\r\n\r\n')[1] || '';
      resolve(`${line} | body=${body.slice(0, 120).replace(/\n/g, ' ')}`);
    });
  });
}

async function main() {
  const beacon = await sniffBeacon();
  console.log(`beacon from ${beacon.from}: ${beacon.text}`);
  const parts = beacon.text.split(/\s+/);
  const port = Number(parts[1]);
  const token = parts[2];
  console.log(`parsed port=${port} token=${token} (len ${token.length})`);

  const hostHeader = `Host: ${beacon.from}:${port}\r\n`;
  const tok = `X-CW3-Token: ${token}\r\n`;
  const layouts = {
    'A) Host first, token second': `GET /info HTTP/1.1\r\n${hostHeader}${tok}Connection: close\r\n\r\n`,
    'B) token first, Host second': `GET /info HTTP/1.1\r\n${tok}${hostHeader}Connection: close\r\n\r\n`,
    'C) token only': `GET /info HTTP/1.1\r\n${tok}Connection: close\r\n\r\n`,
    'D) Host, Accept, token': `GET /info HTTP/1.1\r\n${hostHeader}Accept: application/json\r\n${tok}Connection: close\r\n\r\n`,
    'E) no token': `GET /info HTTP/1.1\r\n${hostHeader}Connection: close\r\n\r\n`,
    'F) lowercase token header': `GET /info HTTP/1.1\r\n${hostHeader}x-cw3-token: ${token}\r\nConnection: close\r\n\r\n`,
  };

  for (const [name, req] of Object.entries(layouts)) {
    const result = await talk(beacon.from, port, req);
    console.log(`${name}: ${result}`);
  }
  process.exit(0);
}

main().catch((err) => {
  console.log(`probe failed: ${err.message}`);
  process.exit(1);
});
