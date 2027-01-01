// 64-bit Thin & Fat/Universal Mach-O parser and load-command patcher (pure JS, zero deps)

const MH_MAGIC_64 = 0xfeedfacf;
const FAT_MAGIC = 0xcafebabe;
const FAT_MAGIC_64 = 0xcafebabf;

const CPU_TYPE_ARM64 = 0x0100000c;
const CPU_TYPE_X86_64 = 0x01000007;
const CPU_TYPE_ARM = 12;
const CPU_TYPE_I386 = 7;

export const LC_LOAD_DYLIB = 0x0c;
export const LC_ID_DYLIB = 0x0d;
export const LC_SEGMENT_64 = 0x19;
export const LC_CODE_SIGNATURE = 0x1d;
export const LC_LAZY_LOAD_DYLIB = 0x20;
export const LC_LOAD_WEAK_DYLIB = 0x80000018;
export const LC_RPATH = 0x8000001c;
export const LC_REEXPORT_DYLIB = 0x8000001f;
export const LC_LOAD_UPWARD_DYLIB = 0x80000023;

const DYLIB_CMD_NAMES = {
  [LC_LOAD_DYLIB]: 'LC_LOAD_DYLIB',
  [LC_ID_DYLIB]: 'LC_ID_DYLIB',
  [LC_LOAD_WEAK_DYLIB]: 'LC_LOAD_WEAK_DYLIB',
  [LC_REEXPORT_DYLIB]: 'LC_REEXPORT_DYLIB',
  [LC_LAZY_LOAD_DYLIB]: 'LC_LAZY_LOAD_DYLIB',
  [LC_LOAD_UPWARD_DYLIB]: 'LC_LOAD_UPWARD_DYLIB',
};

const REWRITE_DYLIB_CMDS = new Set([
  LC_LOAD_DYLIB,
  LC_LOAD_WEAK_DYLIB,
  LC_REEXPORT_DYLIB,
  LC_LAZY_LOAD_DYLIB,
  LC_LOAD_UPWARD_DYLIB,
]);

export const SUBSTRATE_DEP_RE = /CydiaSubstrate|libsubstrate|ellekit|substitute/i;

const textDecoder = new TextDecoder('utf-8');
const textEncoder = new TextEncoder();

function align8(n) {
  return (n + 7) & ~7;
}

function readCString(u8, offset, maxEnd) {
  let end = offset;
  while (end < maxEnd && u8[end] !== 0) end++;
  return textDecoder.decode(u8.subarray(offset, end));
}

function archName(cputype, cpusubtype) {
  const sub = cpusubtype & 0x00ffffff;
  if (cputype === CPU_TYPE_ARM64) return sub === 2 ? 'arm64e' : 'arm64';
  if (cputype === CPU_TYPE_X86_64) return 'x86_64';
  if (cputype === CPU_TYPE_ARM) return 'arm';
  if (cputype === CPU_TYPE_I386) return 'i386';
  return `cpu_0x${(cputype >>> 0).toString(16)}`;
}

function getSlices(u8) {
  if (u8.byteLength < 8) {
    throw new Error('Tệp quá nhỏ, không phải Mach-O hợp lệ.');
  }
  const dv = new DataView(u8.buffer, u8.byteOffset, u8.byteLength);
  const magicBE = dv.getUint32(0, false);
  const magicLE = dv.getUint32(0, true);

  if (magicBE === FAT_MAGIC || magicBE === FAT_MAGIC_64) {
    const isFat64 = magicBE === FAT_MAGIC_64;
    const count = dv.getUint32(4, false);
    if (count === 0 || count > 32) {
      throw new Error(`Header Fat Mach-O không hợp lệ (nfat_arch=${count}).`);
    }
    const stride = isFat64 ? 32 : 20;
    const slices = [];
    for (let i = 0; i < count; i++) {
      const base = 8 + i * stride;
      if (base + stride > u8.byteLength) {
        throw new Error('Header Fat Mach-O bị cắt cụt.');
      }
      const cputype = dv.getUint32(base, false);
      const cpusubtype = dv.getUint32(base + 4, false);
      const offset = isFat64 ? Number(dv.getBigUint64(base + 8, false)) : dv.getUint32(base + 8, false);
      const size = isFat64 ? Number(dv.getBigUint64(base + 16, false)) : dv.getUint32(base + 12, false);
      if (offset + size > u8.byteLength || size < 32) {
        throw new Error(`Slice ${i} trong Fat Mach-O vượt ngoài kích thước tệp.`);
      }
      slices.push({ offset, size, cputype, cpusubtype });
    }
    return { isFat: true, slices };
  }

  if (magicLE === MH_MAGIC_64) {
    const cputype = dv.getUint32(4, true);
    const cpusubtype = dv.getUint32(8, true);
    return { isFat: false, slices: [{ offset: 0, size: u8.byteLength, cputype, cpusubtype }] };
  }

  throw new Error(`Không hỗ trợ định dạng Mach-O (magic=0x${magicLE.toString(16)}). Chỉ hỗ trợ arm64/arm64e 64-bit và Fat binary.`);
}

function buildDylibCommand(cmd, path, timestamp = 2, currentVersion = 0x10000, compatVersion = 0x10000) {
  const pathBytes = textEncoder.encode(path);
  const cmdsize = align8(24 + pathBytes.length + 1);
  const buf = new Uint8Array(cmdsize);
  const dv = new DataView(buf.buffer);
  dv.setUint32(0, cmd >>> 0, true);
  dv.setUint32(4, cmdsize, true);
  dv.setUint32(8, 24, true);
  dv.setUint32(12, timestamp >>> 0, true);
  dv.setUint32(16, currentVersion >>> 0, true);
  dv.setUint32(20, compatVersion >>> 0, true);
  buf.set(pathBytes, 24);
  return buf;
}

function buildRpathCommand(path) {
  const pathBytes = textEncoder.encode(path);
  const cmdsize = align8(12 + pathBytes.length + 1);
  const buf = new Uint8Array(cmdsize);
  const dv = new DataView(buf.buffer);
  dv.setUint32(0, LC_RPATH >>> 0, true);
  dv.setUint32(4, cmdsize, true);
  dv.setUint32(8, 12, true);
  buf.set(pathBytes, 12);
  return buf;
}

function parseSlice(sliceU8, sliceMeta) {
  const dv = new DataView(sliceU8.buffer, sliceU8.byteOffset, sliceU8.byteLength);
  if (sliceU8.byteLength < 32 || dv.getUint32(0, true) !== MH_MAGIC_64) {
    return null; // Skip non-64-bit slices inside fat binaries safely
  }
  const cputype = dv.getUint32(4, true);
  const cpusubtype = dv.getUint32(8, true);
  const filetype = dv.getUint32(12, true);
  const ncmds = dv.getUint32(16, true);
  const sizeofcmds = dv.getUint32(20, true);
  if (32 + sizeofcmds > sliceU8.byteLength) {
    throw new Error('sizeofcmds vượt ngoài kích thước slice Mach-O.');
  }

  const commands = [];
  const dylibs = [];
  const rpaths = [];
  let idDylib = null;
  let hasCodeSignature = false;
  let minSectionOffset = 0;

  let pos = 32;
  const cmdsEnd = 32 + sizeofcmds;
  for (let i = 0; i < ncmds; i++) {
    if (pos + 8 > cmdsEnd) {
      throw new Error('Load command trong Mach-O bị cắt cụt.');
    }
    const cmd = dv.getUint32(pos, true);
    const cmdsize = dv.getUint32(pos + 4, true);
    if (cmdsize < 8 || pos + cmdsize > cmdsEnd) {
      throw new Error(`cmdsize không hợp lệ tại lệnh ${i} (${cmdsize}).`);
    }
    const raw = sliceU8.slice(pos, pos + cmdsize);
    commands.push({ cmd, cmdsize, bytes: raw });

    if (cmd === LC_SEGMENT_64 && cmdsize >= 72) {
      const nsects = dv.getUint32(pos + 64, true);
      let secPos = pos + 72;
      for (let s = 0; s < nsects && secPos + 80 <= pos + cmdsize; s++) {
        const secOffset = dv.getUint32(secPos + 48, true);
        if (secOffset > 0 && (minSectionOffset === 0 || secOffset < minSectionOffset)) {
          minSectionOffset = secOffset;
        }
        secPos += 80;
      }
    } else if (cmd === LC_CODE_SIGNATURE) {
      hasCodeSignature = true;
    } else if (cmd === LC_RPATH && cmdsize >= 12) {
      const nameOff = dv.getUint32(pos + 8, true);
      if (nameOff >= 12 && nameOff < cmdsize) {
        rpaths.push(readCString(sliceU8, pos + nameOff, pos + cmdsize));
      }
    } else if (DYLIB_CMD_NAMES[cmd] && cmdsize >= 24) {
      const nameOff = dv.getUint32(pos + 8, true);
      if (nameOff >= 24 && nameOff < cmdsize) {
        const path = readCString(sliceU8, pos + nameOff, pos + cmdsize);
        if (cmd === LC_ID_DYLIB) {
          idDylib = path;
        } else {
          dylibs.push({
            cmd,
            cmdName: DYLIB_CMD_NAMES[cmd],
            path,
            weak: cmd === LC_LOAD_WEAK_DYLIB,
          });
        }
      }
    }

    pos += cmdsize;
  }

  const substrateRefs = dylibs.filter((d) => SUBSTRATE_DEP_RE.test(d.path)).map((d) => d.path);
  const freeHeaderBytes = minSectionOffset > 0 ? Math.max(0, minSectionOffset - (32 + sizeofcmds)) : 0;

  return {
    arch: archName(cputype, cpusubtype),
    cputype,
    cpusubtype,
    offset: sliceMeta.offset,
    size: sliceMeta.size,
    filetype,
    ncmds,
    sizeofcmds,
    minSectionOffset,
    freeHeaderBytes,
    idDylib,
    rpaths,
    dylibs,
    hasCodeSignature,
    needsSubstrate: substrateRefs.length > 0,
    substrateRefs,
    commands,
  };
}

export function inspectMachO(input) {
  const u8 = input instanceof Uint8Array ? input : new Uint8Array(input);
  const { isFat, slices } = getSlices(u8);
  const parsed = [];
  for (const s of slices) {
    const info = parseSlice(u8.subarray(s.offset, s.offset + s.size), s);
    if (!info) continue;
    const { commands, ...publicInfo } = info;
    parsed.push(publicInfo);
  }
  if (parsed.length === 0) {
    throw new Error('Không tìm thấy slice 64-bit (arm64/arm64e) nào trong Mach-O.');
  }
  return { isFat, slices: parsed };
}

/**
 * Patch all 64-bit slices in a Thin or Fat Mach-O binary.
 * options:
 *  - addDylibs: Array<{ path: string, weak?: boolean }>
 *  - ensureRpaths: string[]
 *  - rewriteDylibs: (oldPath: string) => string | null  OR  Array<{ match: RegExp|string, to: string }>
 *  - setIdDylib: string | null
 *  - stripCodeSignature: boolean
 */
export function patchMachO(input, options = {}) {
  const src = input instanceof Uint8Array ? input : new Uint8Array(input);
  const out = new Uint8Array(src.length);
  out.set(src);

  const {
    addDylibs = [],
    ensureRpaths = [],
    rewriteDylibs = null,
    setIdDylib = null,
    stripCodeSignature = false,
  } = options;

  const resolveRewrite = (oldPath) => {
    if (!rewriteDylibs) return null;
    if (typeof rewriteDylibs === 'function') {
      const next = rewriteDylibs(oldPath);
      return next && next !== oldPath ? next : null;
    }
    for (const rule of rewriteDylibs) {
      if (typeof rule.match === 'string' ? oldPath === rule.match : rule.match.test(oldPath)) {
        return rule.to !== oldPath ? rule.to : null;
      }
    }
    return null;
  };

  const { slices } = getSlices(out);
  let patchedSlices = 0;

  for (const s of slices) {
    const sliceU8 = out.subarray(s.offset, s.offset + s.size);
    const parsed = parseSlice(sliceU8, s);
    if (!parsed) continue;
    patchedSlices++;

    const nextCmds = [];
    const existingDylibs = new Set();
    const existingRpaths = new Set();
    let hasIdDylib = false;

    for (const entry of parsed.commands) {
      if (stripCodeSignature && entry.cmd === LC_CODE_SIGNATURE) {
        continue;
      }

      if (entry.cmd === LC_ID_DYLIB && entry.cmdsize >= 24) {
        hasIdDylib = true;
        if (setIdDylib) {
          const dv = new DataView(entry.bytes.buffer, entry.bytes.byteOffset, entry.bytes.byteLength);
          nextCmds.push(buildDylibCommand(LC_ID_DYLIB, setIdDylib, dv.getUint32(12, true), dv.getUint32(16, true), dv.getUint32(20, true)));
          continue;
        }
      }

      if (REWRITE_DYLIB_CMDS.has(entry.cmd) && entry.cmdsize >= 24) {
        const dv = new DataView(entry.bytes.buffer, entry.bytes.byteOffset, entry.bytes.byteLength);
        const nameOff = dv.getUint32(8, true);
        if (nameOff >= 24 && nameOff < entry.cmdsize) {
          const oldPath = readCString(entry.bytes, nameOff, entry.cmdsize);
          const rewritten = resolveRewrite(oldPath);
          if (rewritten) {
            existingDylibs.add(rewritten);
            nextCmds.push(buildDylibCommand(entry.cmd, rewritten, dv.getUint32(12, true), dv.getUint32(16, true), dv.getUint32(20, true)));
            continue;
          }
          existingDylibs.add(oldPath);
        }
      }

      if (entry.cmd === LC_RPATH && entry.cmdsize >= 12) {
        const dv = new DataView(entry.bytes.buffer, entry.bytes.byteOffset, entry.bytes.byteLength);
        const nameOff = dv.getUint32(8, true);
        if (nameOff >= 12 && nameOff < entry.cmdsize) {
          existingRpaths.add(readCString(entry.bytes, nameOff, entry.cmdsize));
        }
      }

      nextCmds.push(entry.bytes);
    }

    if (setIdDylib && !hasIdDylib && parsed.filetype === 6) {
      nextCmds.unshift(buildDylibCommand(LC_ID_DYLIB, setIdDylib));
    }

    for (const rp of ensureRpaths) {
      if (rp && !existingRpaths.has(rp)) {
        existingRpaths.add(rp);
        nextCmds.push(buildRpathCommand(rp));
      }
    }

    for (const d of addDylibs) {
      const path = typeof d === 'string' ? d : d.path;
      const weak = typeof d === 'object' && !!d.weak;
      if (path && !existingDylibs.has(path)) {
        existingDylibs.add(path);
        nextCmds.push(buildDylibCommand(weak ? LC_LOAD_WEAK_DYLIB : LC_LOAD_DYLIB, path));
      }
    }

    const newSizeOfCmds = nextCmds.reduce((sum, b) => sum + b.length, 0);
    if (parsed.minSectionOffset > 0 && 32 + newSizeOfCmds > parsed.minSectionOffset) {
      const need = 32 + newSizeOfCmds - parsed.minSectionOffset;
      throw new Error(
        `Không đủ vùng trống header Mach-O (${parsed.arch}): thiếu ${need} byte (trống ${parsed.freeHeaderBytes}B). Thử bật "Gỡ LC_CODE_SIGNATURE cũ" hoặc dùng tiền tố ngắn hơn.`
      );
    }
    if (32 + newSizeOfCmds > sliceU8.byteLength) {
      throw new Error(`Header Mach-O mới vượt kích thước tệp (${parsed.arch}).`);
    }

    // Zero old + new region before writing so removed commands leave clean padding
    const clearEnd = Math.min(sliceU8.byteLength, 32 + Math.max(parsed.sizeofcmds, newSizeOfCmds));
    sliceU8.fill(0, 32, clearEnd);

    let writePos = 32;
    for (const b of nextCmds) {
      sliceU8.set(b, writePos);
      writePos += b.length;
    }
    const hdr = new DataView(sliceU8.buffer, sliceU8.byteOffset, 32);
    hdr.setUint32(16, nextCmds.length, true);
    hdr.setUint32(20, newSizeOfCmds, true);
  }

  if (patchedSlices === 0) {
    throw new Error('Không có slice 64-bit nào để vá.');
  }

  return out;
}

function buildTextSegmentCmd(sectionOffset, sectionSize) {
  // segment_command_64 (72 bytes) + 1 section_64 (__text, 80 bytes) = 152 bytes
  const buf = new Uint8Array(152);
  const dv = new DataView(buf.buffer);
  dv.setUint32(0, LC_SEGMENT_64, true);
  dv.setUint32(4, 152, true);
  buf.set(textEncoder.encode('__TEXT'), 8);
  dv.setBigUint64(24, 0x100000000n, true); // vmaddr
  dv.setBigUint64(32, BigInt(sectionOffset + sectionSize), true); // vmsize
  dv.setBigUint64(40, 0n, true); // fileoff
  dv.setBigUint64(48, BigInt(sectionOffset + sectionSize), true); // filesize
  dv.setUint32(56, 5, true); // maxprot
  dv.setUint32(60, 5, true); // initprot
  dv.setUint32(64, 1, true); // nsects
  // section_64 at +72
  buf.set(textEncoder.encode('__text'), 72);
  buf.set(textEncoder.encode('__TEXT'), 88);
  dv.setBigUint64(104, 0x100000000n + BigInt(sectionOffset), true); // addr
  dv.setBigUint64(112, BigInt(sectionSize), true); // size
  dv.setUint32(120, sectionOffset, true); // offset
  return buf;
}

function buildCodeSigCmd(dataoff, datasize) {
  const buf = new Uint8Array(16);
  const dv = new DataView(buf.buffer);
  dv.setUint32(0, LC_CODE_SIGNATURE, true);
  dv.setUint32(4, 16, true);
  dv.setUint32(8, dataoff, true);
  dv.setUint32(12, datasize, true);
  return buf;
}

function buildThinSynthetic({
  arch = 'arm64',
  filetype = 2,
  idDylib = null,
  rpaths = [],
  dylibs = ['/System/Library/Frameworks/UIKit.framework/UIKit'],
  hasCodeSignature = true,
  headerPadBytes = 2048,
}) {
  const cpusubtype = arch === 'arm64e' ? 2 : 0;
  const cmds = [];
  if (idDylib) cmds.push(buildDylibCommand(LC_ID_DYLIB, idDylib));
  for (const rp of rpaths) cmds.push(buildRpathCommand(rp));
  for (const d of dylibs) {
    if (typeof d === 'string') {
      cmds.push(buildDylibCommand(LC_LOAD_DYLIB, d));
    } else {
      cmds.push(buildDylibCommand(d.weak ? LC_LOAD_WEAK_DYLIB : LC_LOAD_DYLIB, d.path));
    }
  }
  const cmdsWithoutSeg = cmds.reduce((sum, b) => sum + b.length, 0);
  const segSize = 152;
  const sigCmdSize = hasCodeSignature ? 16 : 0;
  const sectionOffset = align8(32 + segSize + cmdsWithoutSeg + sigCmdSize + headerPadBytes);
  const sectionSize = 256;
  const sigSize = hasCodeSignature ? 64 : 0;
  const totalSize = sectionOffset + sectionSize + sigSize;

  const allCmds = [buildTextSegmentCmd(sectionOffset, sectionSize), ...cmds];
  if (hasCodeSignature) allCmds.push(buildCodeSigCmd(sectionOffset + sectionSize, sigSize));
  const sizeofcmds = allCmds.reduce((sum, b) => sum + b.length, 0);

  const out = new Uint8Array(totalSize);
  const dv = new DataView(out.buffer);
  dv.setUint32(0, MH_MAGIC_64, true);
  dv.setUint32(4, CPU_TYPE_ARM64, true);
  dv.setUint32(8, cpusubtype, true);
  dv.setUint32(12, filetype, true);
  dv.setUint32(16, allCmds.length, true);
  dv.setUint32(20, sizeofcmds, true);
  dv.setUint32(24, 0x200085, true);

  let pos = 32;
  for (const c of allCmds) {
    out.set(c, pos);
    pos += c.length;
  }
  // Fill fake __text bytes (ARM64 RET = 0xd65f03c0)
  for (let i = 0; i < sectionSize; i += 4) {
    dv.setUint32(sectionOffset + i, 0xd65f03c0, true);
  }
  return out;
}

export function buildSyntheticMachO(options = {}) {
  if (!options.isFat) return buildThinSynthetic(options);

  const sliceA = buildThinSynthetic({ ...options, arch: 'arm64' });
  const sliceB = buildThinSynthetic({ ...options, arch: 'arm64e' });
  const offA = 0x1000;
  const offB = align8(offA + sliceA.length + 0x1000) & ~0xfff;
  const out = new Uint8Array(offB + sliceB.length);
  const dv = new DataView(out.buffer);
  dv.setUint32(0, FAT_MAGIC, false);
  dv.setUint32(4, 2, false);
  // arch 0: arm64
  dv.setUint32(8, CPU_TYPE_ARM64, false);
  dv.setUint32(12, 0, false);
  dv.setUint32(16, offA, false);
  dv.setUint32(20, sliceA.length, false);
  dv.setUint32(24, 12, false);
  // arch 1: arm64e
  dv.setUint32(28, CPU_TYPE_ARM64, false);
  dv.setUint32(32, 2, false);
  dv.setUint32(36, offB, false);
  dv.setUint32(40, sliceB.length, false);
  dv.setUint32(44, 12, false);

  out.set(sliceA, offA);
  out.set(sliceB, offB);
  return out;
}
