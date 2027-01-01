// Pure-JS .deb extractor: ar -> control.tar.* / data.tar.{,gz,zst,xz} -> POSIX/USTAR/GNU/PAX tar
import { gunzipSync, zstdDecompress, XzReadableStream, strFromU8 } from '../vendor/codecs.bundle.mjs';

const AR_MAGIC = '!<arch>\n';

function baseName(path) {
  const idx = path.lastIndexOf('/');
  return idx >= 0 ? path.slice(idx + 1) : path;
}

function normalizeTarPath(p) {
  return p.replace(/\\/g, '/').replace(/^(\.\/)+/, '').replace(/^\/+/, '');
}

function parseAr(u8) {
  if (u8.byteLength < 8 || strFromU8(u8.subarray(0, 8)) !== AR_MAGIC) {
    throw new Error('Tệp .deb không hợp lệ (thiếu chữ ký !<arch>).');
  }
  const entries = [];
  let pos = 8;
  while (pos + 60 <= u8.byteLength) {
    let name = strFromU8(u8.subarray(pos, pos + 16)).trim();
    const sizeStr = strFromU8(u8.subarray(pos + 48, pos + 58)).trim();
    const fmag = strFromU8(u8.subarray(pos + 58, pos + 60));
    if (fmag !== '`\n') {
      throw new Error('Header ar trong tệp .deb bị hỏng.');
    }
    const size = parseInt(sizeStr, 10);
    if (!Number.isFinite(size) || size < 0 || pos + 60 + size > u8.byteLength) {
      throw new Error('Kích thước entry ar trong .deb không hợp lệ.');
    }
    let dataStart = pos + 60;
    let dataLen = size;
    // BSD extended filename (#1/<len>)
    if (name.startsWith('#1/')) {
      const extLen = parseInt(name.slice(3), 10);
      if (Number.isFinite(extLen) && extLen > 0 && extLen <= dataLen) {
        name = strFromU8(u8.subarray(dataStart, dataStart + extLen)).replace(/\0+$/, '');
        dataStart += extLen;
        dataLen -= extLen;
      }
    } else if (name.endsWith('/')) {
      name = name.slice(0, -1);
    }
    entries.push({ name, data: u8.subarray(dataStart, dataStart + dataLen) });
    pos += 60 + size + (size % 2);
  }
  return entries;
}

async function decompressXz(u8) {
  const stream = new ReadableStream({
    start(controller) {
      controller.enqueue(u8);
      controller.close();
    },
  });
  const xz = new XzReadableStream(stream);
  const reader = xz.getReader();
  const chunks = [];
  let total = 0;
  while (true) {
    const { done, value } = await reader.read();
    if (done) break;
    chunks.push(value);
    total += value.byteLength;
  }
  const out = new Uint8Array(total);
  let off = 0;
  for (const c of chunks) {
    out.set(c, off);
    off += c.byteLength;
  }
  return out;
}

async function decompressTar(name, data) {
  const lower = name.toLowerCase();
  if (lower.endsWith('.tar')) return data;
  if (lower.endsWith('.gz') || lower.endsWith('.tgz')) return gunzipSync(data);
  if (lower.endsWith('.zst') || lower.endsWith('.zstd')) return zstdDecompress(data);
  if (lower.endsWith('.xz')) return decompressXz(data);
  if (lower.endsWith('.lzma') || lower.endsWith('.bz2')) {
    throw new Error(`Chưa hỗ trợ nén ${baseName(name)} trong trình duyệt (chỉ hỗ trợ .tar/.gz/.zst/.xz).`);
  }
  return data;
}

function readTarStr(u8, start, len) {
  let end = start;
  const max = start + len;
  while (end < max && u8[end] !== 0) end++;
  return strFromU8(u8.subarray(start, end));
}

function parseTarSize(u8, start) {
  const first = u8[start];
  // GNU base-256 size encoding
  if ((first & 0x80) !== 0) {
    let val = first & 0x7f;
    for (let i = 1; i < 12; i++) val = val * 256 + u8[start + i];
    return val;
  }
  const s = readTarStr(u8, start, 12).trim();
  return s ? parseInt(s, 8) : 0;
}

function parsePaxPath(data) {
  const text = strFromU8(data);
  let i = 0;
  while (i < text.length) {
    const sp = text.indexOf(' ', i);
    if (sp === -1) break;
    const len = parseInt(text.slice(i, sp), 10);
    if (!Number.isFinite(len) || len <= 0) break;
    const rec = text.slice(sp + 1, i + len - 1);
    if (rec.startsWith('path=')) return rec.slice(5);
    i += len;
  }
  return null;
}

function parseTar(tarU8) {
  const files = [];
  let pos = 0;
  let longName = null;
  let paxPath = null;

  while (pos + 512 <= tarU8.byteLength) {
    // Check zero block
    let allZero = true;
    for (let i = 0; i < 512; i++) {
      if (tarU8[pos + i] !== 0) { allZero = false; break; }
    }
    if (allZero) break;

    const rawName = readTarStr(tarU8, pos, 100);
    const size = parseTarSize(tarU8, pos + 124);
    const typeFlag = String.fromCharCode(tarU8[pos + 156] || 48);
    const prefix = readTarStr(tarU8, pos + 345, 155);
    const dataStart = pos + 512;
    const dataEnd = dataStart + size;
    if (dataEnd > tarU8.byteLength) {
      throw new Error('Nội dung tar trong .deb bị cắt cụt.');
    }

    if (typeFlag === 'L') {
      longName = strFromU8(tarU8.subarray(dataStart, dataEnd)).replace(/\0+$/, '');
    } else if (typeFlag === 'x') {
      paxPath = parsePaxPath(tarU8.subarray(dataStart, dataEnd));
    } else if (typeFlag === '0' || typeFlag === '\0') {
      const fullName = paxPath || longName || (prefix ? `${prefix}/${rawName}` : rawName);
      longName = null;
      paxPath = null;
      files.push({
        path: normalizeTarPath(fullName),
        data: tarU8.slice(dataStart, dataEnd),
      });
    } else {
      longName = null;
      paxPath = null;
    }

    pos = dataStart + Math.ceil(size / 512) * 512;
  }
  return files;
}

function parseControlText(text) {
  const info = {};
  for (const line of text.split(/\r?\n/)) {
    const m = /^([A-Za-z0-9-]+):\s*(.*)$/.exec(line);
    if (m) info[m[1]] = m[2].trim();
  }
  return info;
}

export async function extractDeb(input) {
  const u8 = input instanceof Uint8Array ? input : new Uint8Array(input);
  const arEntries = parseAr(u8);

  const dataEntry = arEntries.find((e) => e.name.startsWith('data.tar'));
  if (!dataEntry) {
    throw new Error('Không tìm thấy data.tar.* trong tệp .deb.');
  }

  let control = {};
  const controlEntry = arEntries.find((e) => e.name.startsWith('control.tar'));
  if (controlEntry) {
    try {
      const controlTar = await decompressTar(controlEntry.name, controlEntry.data);
      const controlFiles = parseTar(controlTar);
      const ctl = controlFiles.find((f) => baseName(f.path) === 'control');
      if (ctl) control = parseControlText(strFromU8(ctl.data));
    } catch {
      // Optional metadata; never fail extraction because of control parsing
    }
  }

  const dataTar = await decompressTar(dataEntry.name, dataEntry.data);
  const files = parseTar(dataTar);

  const dylibs = [];
  const frameworks = [];
  const bundles = [];

  for (const f of files) {
    const p = f.path;
    const lower = p.toLowerCase();
    // Skip macOS AppleDouble files
    if (baseName(p).startsWith('._')) continue;

    // Detect *.framework/... (e.g., CydiaSubstrate.framework/CydiaSubstrate)
    const fwMatch = /(?:^|\/)([^/]+\.framework\/.+)$/.exec(p);
    if (fwMatch) {
      frameworks.push({ relPath: fwMatch[1], path: p, data: f.data });
      continue;
    }

    // Detect *.bundle/...
    const bundleMatch = /(?:^|\/)([^/]+\.bundle\/.+)$/.exec(p);
    if (bundleMatch) {
      const rel = bundleMatch[1];
      bundles.push({ bundleName: rel.split('/')[0], relPath: rel, data: f.data });
      continue;
    }

    if (lower.endsWith('.dylib')) {
      dylibs.push({ name: baseName(p), path: p, data: f.data });
    }
  }

  return {
    control,
    dylibs,
    frameworks,
    bundles,
    allEntriesCount: files.length,
  };
}
