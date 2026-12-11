#!/usr/bin/env node
/**
 * LAN reachability check: proves whether the phone can open a unicast TCP
 * connection to this laptop. Open http://<laptop-ip>:8899/ in iOS Safari.
 * Any hit is printed with the caller's address.
 */

'use strict';

const http = require('http');

const PORT = Number(process.env.LAN_TEST_PORT || 8899);

http.createServer((req, res) => {
  const from = (req.socket.remoteAddress || '').replace(/^::ffff:/, '');
  console.log(`HIT ${new Date().toISOString()} from=${from} path=${req.url} ua=${(req.headers['user-agent'] || '').slice(0, 60)}`);
  const body = `LAN unicast OK from ${from}\n`;
  res.writeHead(200, { 'Content-Type': 'text/plain; charset=utf-8', 'Content-Length': Buffer.byteLength(body) });
  res.end(body);
}).listen(PORT, '0.0.0.0', () => console.log(`[lan-test] listening on 0.0.0.0:${PORT}`));
