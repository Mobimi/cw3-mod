#!/usr/bin/env node
/**
 * USB tunnel diagnostic: spawn iproxy on a test port, push one HTTP request
 * through it, and print everything iproxy says about the usbmuxd handshake.
 *
 * Usage: node bridge/try-usb.js [devicePort] [localPort]
 */

'use strict';

const { spawn } = require('child_process');
const net = require('net');

const DEVICE_PORT = Number(process.argv[2] || 8791);
const LOCAL_PORT = Number(process.argv[3] || 8799);
const IPROXY = process.env.IPROXY || 'D:\\download\\libimobile-suite-latest_w64\\iproxy.exe';

const iproxy = spawn(IPROXY, [`${LOCAL_PORT}:${DEVICE_PORT}`, '-d'], { stdio: ['ignore', 'pipe', 'pipe'] });
iproxy.stdout.on('data', (d) => process.stdout.write(`[iproxy] ${d}`));
iproxy.stderr.on('data', (d) => process.stdout.write(`[iproxy!] ${d}`));
iproxy.on('exit', (code) => process.stdout.write(`[iproxy] exited code=${code}\n`));

setTimeout(() => {
  process.stdout.write(`[test] connecting to 127.0.0.1:${LOCAL_PORT}\n`);
  const sock = net.connect({ host: '127.0.0.1', port: LOCAL_PORT });
  let got = Buffer.alloc(0);

  sock.on('connect', () => {
    process.stdout.write('[test] local connect ok, sending probe request\n');
    sock.write(`GET /info HTTP/1.1\r\nHost: 127.0.0.1\r\nConnection: close\r\n\r\n`);
    setTimeout(() => {
      process.stdout.write('[test] no response within 4s, closing\n');
      sock.destroy();
    }, 4000);
  });
  sock.on('data', (d) => {
    got = Buffer.concat([got, d]);
    if (got.length > 4000) sock.destroy();
  });
  sock.on('end', () => {
    process.stdout.write(`[test] response (${got.length} bytes): ${got.toString('utf8').slice(0, 300)}\n`);
  });
  sock.on('error', (err) => {
    process.stdout.write(`[test] socket error: ${err.code} ${err.message}\n`);
  });
  sock.on('close', () => {
    process.stdout.write(`[test] closed, total ${got.length} bytes\n`);
    iproxy.kill();
    setTimeout(() => process.exit(0), 300);
  });
}, 2000);
