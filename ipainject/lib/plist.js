// Pure-JS Apple plist parser (XML + bplist00) and XML plist 1.0 serializer (Worker & Node safe)

const textDecoder = new TextDecoder('utf-8');
const utf16beDecoder = new TextDecoder('utf-16be');
const textEncoder = new TextEncoder();

function decodeXmlEntities(str) {
  return str
    .replace(/&lt;/g, '<')
    .replace(/&gt;/g, '>')
    .replace(/&quot;/g, '"')
    .replace(/&apos;/g, "'")
    .replace(/&#x([0-9a-fA-F]+);/g, (_, h) => String.fromCodePoint(parseInt(h, 16)))
    .replace(/&#(\d+);/g, (_, d) => String.fromCodePoint(parseInt(d, 10)))
    .replace(/&amp;/g, '&');
}

function escapeXml(str) {
  return String(str)
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;');
}

function bytesToBase64(u8) {
  let bin = '';
  for (let i = 0; i < u8.length; i++) bin += String.fromCharCode(u8[i]);
  return btoa(bin);
}

function base64ToBytes(b64) {
  const clean = b64.replace(/\s+/g, '');
  const bin = atob(clean);
  const out = new Uint8Array(bin.length);
  for (let i = 0; i < bin.length; i++) out[i] = bin.charCodeAt(i);
  return out;
}

// ---------- XML Plist Parser (tiny state-machine tokenizer, zero DOM dependency) ----------

function tokenizeXml(xml) {
  const tokens = [];
  let i = 0;
  const len = xml.length;
  while (i < len) {
    const lt = xml.indexOf('<', i);
    if (lt === -1) {
      const txt = xml.slice(i);
      if (txt.trim()) tokens.push({ type: 'text', value: decodeXmlEntities(txt) });
      break;
    }
    if (lt > i) {
      const txt = xml.slice(i, lt);
      if (txt.trim()) tokens.push({ type: 'text', value: decodeXmlEntities(txt) });
    }
    if (xml.startsWith('<!--', lt)) {
      const end = xml.indexOf('-->', lt + 4);
      i = end === -1 ? len : end + 3;
      continue;
    }
    if (xml.startsWith('<?', lt)) {
      const end = xml.indexOf('?>', lt + 2);
      i = end === -1 ? len : end + 2;
      continue;
    }
    if (xml.startsWith('<!', lt)) {
      const end = xml.indexOf('>', lt + 2);
      i = end === -1 ? len : end + 1;
      continue;
    }
    if (xml.startsWith('<![CDATA[', lt)) {
      const end = xml.indexOf(']]>', lt + 9);
      tokens.push({ type: 'text', value: xml.slice(lt + 9, end === -1 ? len : end) });
      i = end === -1 ? len : end + 3;
      continue;
    }
    const gt = xml.indexOf('>', lt + 1);
    if (gt === -1) throw new Error('XML plist bị lỗi: thiếu dấu ">".');
    const inner = xml.slice(lt + 1, gt).trim();
    if (inner.startsWith('/')) {
      tokens.push({ type: 'close', tag: inner.slice(1).trim() });
    } else if (inner.endsWith('/')) {
      const tag = inner.slice(0, -1).trim().split(/\s+/)[0];
      tokens.push({ type: 'self', tag });
    } else {
      const tag = inner.split(/\s+/)[0];
      tokens.push({ type: 'open', tag });
    }
    i = gt + 1;
  }
  return tokens;
}

function parseXmlPlist(xml) {
  const tokens = tokenizeXml(xml);
  let idx = 0;

  function readRawText(endTag) {
    let buf = '';
    while (idx < tokens.length) {
      const t = tokens[idx++];
      if (t.type === 'close' && t.tag === endTag) return buf;
      if (t.type === 'text') buf += t.value;
    }
    throw new Error(`XML plist thiếu thẻ đóng </${endTag}>.`);
  }

  function readValue() {
    if (idx >= tokens.length) throw new Error('XML plist kết thúc sớm.');
    const t = tokens[idx++];
    if (t.type === 'self') {
      if (t.tag === 'true') return true;
      if (t.tag === 'false') return false;
      if (t.tag === 'array') return [];
      if (t.tag === 'dict') return {};
      if (t.tag === 'string') return '';
      if (t.tag === 'data') return new Uint8Array(0);
      return null;
    }
    if (t.type !== 'open') {
      throw new Error(`Token XML plist không mong đợi: ${t.type} ${t.tag || ''}`);
    }
    if (t.tag === 'plist') {
      const val = readValue();
      while (idx < tokens.length && !(tokens[idx].type === 'close' && tokens[idx].tag === 'plist')) idx++;
      return val;
    }
    if (t.tag === 'dict') {
      const obj = {};
      while (idx < tokens.length) {
        if (tokens[idx].type === 'close' && tokens[idx].tag === 'dict') {
          idx++;
          return obj;
        }
        const keyTok = tokens[idx++];
        if (keyTok.type !== 'open' || keyTok.tag !== 'key') {
          throw new Error('XML plist dict thiếu thẻ <key>.');
        }
        const k = readRawText('key');
        obj[k] = readValue();
      }
      throw new Error('XML plist thiếu </dict>.');
    }
    if (t.tag === 'array') {
      const arr = [];
      while (idx < tokens.length) {
        if (tokens[idx].type === 'close' && tokens[idx].tag === 'array') {
          idx++;
          return arr;
        }
        arr.push(readValue());
      }
      throw new Error('XML plist thiếu </array>.');
    }
    if (t.tag === 'string') return readRawText('string');
    if (t.tag === 'integer') return Number(readRawText('integer').trim());
    if (t.tag === 'real') return parseFloat(readRawText('real').trim());
    if (t.tag === 'true') {
      readRawText('true');
      return true;
    }
    if (t.tag === 'false') {
      readRawText('false');
      return false;
    }
    if (t.tag === 'date') return new Date(readRawText('date').trim());
    if (t.tag === 'data') return base64ToBytes(readRawText('data'));
    return readRawText(t.tag);
  }

  return readValue();
}

// ---------- Binary Plist (bplist00) Parser ----------

function readSizedUInt(dv, offset, size) {
  if (size === 1) return dv.getUint8(offset);
  if (size === 2) return dv.getUint16(offset, false);
  if (size === 4) return dv.getUint32(offset, false);
  if (size === 8) return Number(dv.getBigUint64(offset, false));
  let val = 0;
  for (let i = 0; i < size; i++) val = val * 256 + dv.getUint8(offset + i);
  return val;
}

function readSizedInt(dv, offset, size) {
  if (size === 1) return dv.getUint8(offset);
  if (size === 2) return dv.getUint16(offset, false);
  if (size === 4) return dv.getUint32(offset, false);
  if (size === 8) return Number(dv.getBigInt64(offset, false));
  if (size === 16) {
    const hi = dv.getBigInt64(offset, false);
    const lo = dv.getBigUint64(offset + 8, false);
    return Number((hi << 64n) | lo);
  }
  return readSizedUInt(dv, offset, size);
}

function parseBinaryPlist(u8) {
  if (u8.byteLength < 40) throw new Error('Tệp bplist00 quá ngắn.');
  const dv = new DataView(u8.buffer, u8.byteOffset, u8.byteLength);
  const tr = u8.byteLength - 32;
  const offsetIntSize = dv.getUint8(tr + 6);
  const objectRefSize = dv.getUint8(tr + 7);
  const numObjects = Number(dv.getBigUint64(tr + 8, false));
  const topObject = Number(dv.getBigUint64(tr + 16, false));
  const offsetTableOffset = Number(dv.getBigUint64(tr + 24, false));

  if (offsetTableOffset + numObjects * offsetIntSize > tr) {
    throw new Error('Bảng offset bplist00 không hợp lệ.');
  }

  const offsets = new Array(numObjects);
  for (let i = 0; i < numObjects; i++) {
    offsets[i] = readSizedUInt(dv, offsetTableOffset + i * offsetIntSize, offsetIntSize);
  }

  const visited = new Set();
  function readLengthAndCursor(cursor, lowNibble) {
    if (lowNibble !== 0x0f) return [lowNibble, cursor];
    const intMarker = dv.getUint8(cursor);
    if ((intMarker & 0xf0) !== 0x10) {
      throw new Error('Độ dài bplist00 không hợp lệ.');
    }
    const byteCount = 1 << (intMarker & 0x0f);
    return [readSizedUInt(dv, cursor + 1, byteCount), cursor + 1 + byteCount];
  }

  function parseObject(index) {
    if (index < 0 || index >= numObjects) throw new Error(`Index bplist00 vượt giới hạn: ${index}`);
    if (visited.has(index)) return null;
    const start = offsets[index];
    const marker = dv.getUint8(start);
    const objType = (marker & 0xf0) >> 4;
    const objInfo = marker & 0x0f;

    if (objType === 0x0) {
      if (objInfo === 0x0) return null;
      if (objInfo === 0x8) return false;
      if (objInfo === 0x9) return true;
      return null;
    }
    if (objType === 0x1) {
      return readSizedInt(dv, start + 1, 1 << objInfo);
    }
    if (objType === 0x2) {
      const size = 1 << objInfo;
      if (size === 4) return dv.getFloat32(start + 1, false);
      if (size === 8) return dv.getFloat64(start + 1, false);
      return 0;
    }
    if (objType === 0x3) {
      const secs = dv.getFloat64(start + 1, false);
      return new Date((secs + 978307200) * 1000);
    }
    if (objType === 0x4) {
      const [len, cur] = readLengthAndCursor(start + 1, objInfo);
      return u8.slice(cur, cur + len);
    }
    if (objType === 0x5) {
      const [len, cur] = readLengthAndCursor(start + 1, objInfo);
      return textDecoder.decode(u8.subarray(cur, cur + len));
    }
    if (objType === 0x6) {
      const [len, cur] = readLengthAndCursor(start + 1, objInfo);
      return utf16beDecoder.decode(u8.subarray(cur, cur + len * 2));
    }
    if (objType === 0x8) {
      return readSizedUInt(dv, start + 1, objInfo + 1);
    }
    if (objType === 0xa || objType === 0xc) {
      visited.add(index);
      const [len, cur] = readLengthAndCursor(start + 1, objInfo);
      const arr = new Array(len);
      for (let i = 0; i < len; i++) {
        const ref = readSizedUInt(dv, cur + i * objectRefSize, objectRefSize);
        arr[i] = parseObject(ref);
      }
      visited.delete(index);
      return arr;
    }
    if (objType === 0xd) {
      visited.add(index);
      const [len, cur] = readLengthAndCursor(start + 1, objInfo);
      const obj = {};
      const valStart = cur + len * objectRefSize;
      for (let i = 0; i < len; i++) {
        const kRef = readSizedUInt(dv, cur + i * objectRefSize, objectRefSize);
        const vRef = readSizedUInt(dv, valStart + i * objectRefSize, objectRefSize);
        const k = String(parseObject(kRef));
        obj[k] = parseObject(vRef);
      }
      visited.delete(index);
      return obj;
    }
    throw new Error(`Loại đối tượng bplist00 không hỗ trợ: 0x${marker.toString(16)}`);
  }

  return parseObject(topObject);
}

export function parsePlist(input) {
  const u8 = input instanceof Uint8Array ? input : new Uint8Array(input);
  if (u8.byteLength >= 8) {
    const head = textDecoder.decode(u8.subarray(0, 8));
    if (head.startsWith('bplist00')) {
      return parseBinaryPlist(u8);
    }
  }
  return parseXmlPlist(textDecoder.decode(u8));
}

function serializeValue(val, indent) {
  const pad = '  '.repeat(indent);
  if (val === true) return `${pad}<true/>`;
  if (val === false) return `${pad}<false/>`;
  if (val instanceof Date) return `${pad}<date>${val.toISOString().replace(/\.\d{3}Z$/, 'Z')}</date>`;
  if (val instanceof Uint8Array) {
    return `${pad}<data>${bytesToBase64(val)}</data>`;
  }
  if (Array.isArray(val)) {
    if (val.length === 0) return `${pad}<array/>`;
    return `${pad}<array>\n${val.map((v) => serializeValue(v, indent + 1)).join('\n')}\n${pad}</array>`;
  }
  if (typeof val === 'number') {
    if (Number.isInteger(val)) return `${pad}<integer>${val}</integer>`;
    return `${pad}<real>${val}</real>`;
  }
  if (val && typeof val === 'object') {
    const keys = Object.keys(val);
    if (keys.length === 0) return `${pad}<dict/>`;
    const lines = [];
    for (const k of keys) {
      if (val[k] === undefined || val[k] === null) continue;
      lines.push(`${pad}  <key>${escapeXml(k)}</key>`);
      lines.push(serializeValue(val[k], indent + 1));
    }
    return `${pad}<dict>\n${lines.join('\n')}\n${pad}</dict>`;
  }
  return `${pad}<string>${escapeXml(val ?? '')}</string>`;
}

export function serializeXmlPlist(obj) {
  const xml =
    `<?xml version="1.0" encoding="UTF-8"?>\n` +
    `<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">\n` +
    `<plist version="1.0">\n` +
    `${serializeValue(obj, 0)}\n` +
    `</plist>\n`;
  return textEncoder.encode(xml);
}

// Synthetic bplist00 writer for tests
export function buildSyntheticBplist(obj) {
  const objects = [];
  const encodeObj = (val) => {
    const id = objects.length;
    if (val === true) {
      objects.push(new Uint8Array([0x09]));
    } else if (val === false) {
      objects.push(new Uint8Array([0x08]));
    } else if (typeof val === 'number' && Number.isInteger(val) && val >= 0 && val < 256) {
      objects.push(new Uint8Array([0x10, val]));
    } else if (typeof val === 'string') {
      const b = textEncoder.encode(val);
      const isAscii = b.every((x) => x < 128);
      if (isAscii && b.length < 15) {
        const out = new Uint8Array(1 + b.length);
        out[0] = 0x50 | b.length;
        out.set(b, 1);
        objects.push(out);
      } else if (isAscii) {
        const out = new Uint8Array(3 + b.length);
        out[0] = 0x5f;
        out[1] = 0x10;
        out[2] = b.length;
        out.set(b, 3);
        objects.push(out);
      } else {
        const u16 = new Uint8Array(val.length * 2);
        const dv = new DataView(u16.buffer);
        for (let i = 0; i < val.length; i++) dv.setUint16(i * 2, val.charCodeAt(i), false);
        const hdr = val.length < 15 ? new Uint8Array([0x60 | val.length]) : new Uint8Array([0x6f, 0x10, val.length]);
        const out = new Uint8Array(hdr.length + u16.length);
        out.set(hdr, 0);
        out.set(u16, hdr.length);
        objects.push(out);
      }
    } else if (Array.isArray(val)) {
      objects.push(null);
      const refs = val.map((v) => encodeObj(v));
      const out = new Uint8Array(1 + refs.length);
      out[0] = 0xa0 | refs.length;
      refs.forEach((r, i) => { out[1 + i] = r; });
      objects[id] = out;
    } else if (val && typeof val === 'object') {
      objects.push(null);
      const keys = Object.keys(val);
      const kRefs = keys.map((k) => encodeObj(k));
      const vRefs = keys.map((k) => encodeObj(val[k]));
      const out = new Uint8Array(1 + keys.length * 2);
      out[0] = 0xd0 | keys.length;
      kRefs.forEach((r, i) => { out[1 + i] = r; });
      vRefs.forEach((r, i) => { out[1 + keys.length + i] = r; });
      objects[id] = out;
    } else {
      objects.push(new Uint8Array([0x00]));
    }
    return id;
  };
  const top = encodeObj(obj);
  const offsets = [];
  let cursor = 8;
  for (const o of objects) {
    offsets.push(cursor);
    cursor += o.length;
  }
  const offsetTableOffset = cursor;
  const offSize = cursor < 256 ? 1 : 2;
  const total = offsetTableOffset + objects.length * offSize + 32;
  const out = new Uint8Array(total);
  out.set(textEncoder.encode('bplist00'), 0);
  let p = 8;
  for (const o of objects) {
    out.set(o, p);
    p += o.length;
  }
  const dv = new DataView(out.buffer);
  for (let i = 0; i < offsets.length; i++) {
    if (offSize === 1) dv.setUint8(p + i, offsets[i]);
    else dv.setUint16(p + i * 2, offsets[i], false);
  }
  const tr = total - 32;
  dv.setUint8(tr + 6, offSize);
  dv.setUint8(tr + 7, 1);
  dv.setBigUint64(tr + 8, BigInt(objects.length), false);
  dv.setBigUint64(tr + 16, BigInt(top), false);
  dv.setBigUint64(tr + 24, BigInt(offsetTableOffset), false);
  return out;
}
