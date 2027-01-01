import assert from 'node:assert/strict';
import { gzipSync } from 'node:zlib';
import { unzipSync, zipSync, strToU8, strFromU8 } from '../vendor/codecs.bundle.mjs';
import { inspectMachO, patchMachO, buildSyntheticMachO } from '../lib/macho.js';
import { parsePlist, serializeXmlPlist, buildSyntheticBplist } from '../lib/plist.js';
import { extractDeb } from '../lib/deb.js';
import { computeDylibLoadPath, computeRequiredRpath, computeInjectionPlan } from '../lib/path-plan.js';
import { inspectIpaBytes, inspectTweakFile, inspectRuntimeFile, runInjectPipeline } from '../lib/injector.js';

let passed = 0;
let failed = 0;

async function test(name, fn) {
  try {
    await fn();
    passed++;
    console.log(`PASS  ${name}`);
  } catch (err) {
    failed++;
    console.error(`FAIL  ${name}\n  -> ${err.stack || err.message}`);
  }
}

function buildTar(entries) {
  const blocks = [];
  for (const { path, data } of entries) {
    const hdr = new Uint8Array(512);
    const encPath = strToU8(path);
    if (encPath.length <= 100) {
      hdr.set(encPath, 0);
    } else {
      throw new Error(`Synthetic tar path too long: ${path}`);
    }
    hdr.set(strToU8('0000755\0'), 100);
    hdr.set(strToU8('0000000\0'), 108);
    hdr.set(strToU8('0000000\0'), 116);
    hdr.set(strToU8(`${data.length.toString(8).padStart(11, '0')}\0`), 124);
    hdr.set(strToU8('00000000000\0'), 136);
    hdr.set(strToU8('        '), 148);
    hdr[156] = 0x30; // '0' regular file
    hdr.set(strToU8('ustar\0'), 257);
    hdr.set(strToU8('00'), 263);
    let chksum = 0;
    for (let i = 0; i < 512; i++) chksum += hdr[i];
    hdr.set(strToU8(`${chksum.toString(8).padStart(6, '0')}\0 `), 148);
    blocks.push(hdr);

    const padLen = Math.ceil(data.length / 512) * 512;
    const body = new Uint8Array(padLen);
    body.set(data, 0);
    blocks.push(body);
  }
  blocks.push(new Uint8Array(1024)); // EOF zero blocks
  const total = blocks.reduce((s, b) => s + b.length, 0);
  const out = new Uint8Array(total);
  let off = 0;
  for (const b of blocks) { out.set(b, off); off += b.length; }
  return out;
}

function buildAr(members) {
  const parts = [strToU8('!<arch>\n')];
  for (const { name, data } of members) {
    const hdr = new Uint8Array(60);
    hdr.fill(0x20);
    hdr.set(strToU8(`${name}/`.padEnd(16, ' ').slice(0, 16)), 0);
    hdr.set(strToU8('0'.padEnd(12, ' ')), 16);
    hdr.set(strToU8('0'.padEnd(6, ' ')), 28);
    hdr.set(strToU8('0'.padEnd(6, ' ')), 34);
    hdr.set(strToU8('100644'.padEnd(8, ' ')), 40);
    hdr.set(strToU8(String(data.length).padEnd(10, ' ')), 48);
    hdr.set(strToU8('`\n'), 58);
    parts.push(hdr);
    parts.push(data);
    if (data.length % 2 === 1) parts.push(new Uint8Array([0x0a]));
  }
  const total = parts.reduce((s, b) => s + b.length, 0);
  const out = new Uint8Array(total);
  let off = 0;
  for (const p of parts) { out.set(p, off); off += p.length; }
  return out;
}

function buildSampleIpa(plistBytes, execBytes) {
  return zipSync(
    {
      'Payload/TestApp.app/Info.plist': [plistBytes, { os: 3, attrs: (0o100644 << 16) >>> 0, level: 1 }],
      'Payload/TestApp.app/TestApp': [execBytes, { os: 3, attrs: (0o100755 << 16) >>> 0, level: 1 }],
      'Payload/TestApp.app/img.png': [new Uint8Array([1, 2, 3, 4]), { os: 3, attrs: (0o100644 << 16) >>> 0, level: 0 }],
    },
    { level: 1 }
  );
}

// ---------- Mach-O tests ----------

await test('macho: inspect & patch thin arm64 (rpath, load, weak, strip sig)', () => {
  const bin = buildSyntheticMachO({
    arch: 'arm64',
    rpaths: ['/usr/lib/swift'],
    dylibs: ['/System/Library/Frameworks/UIKit.framework/UIKit'],
    hasCodeSignature: true,
    headerPadBytes: 1024,
  });
  const before = inspectMachO(bin);
  assert.equal(before.isFat, false);
  assert.equal(before.slices.length, 1);
  assert.equal(before.slices[0].arch, 'arm64');
  assert.equal(before.slices[0].hasCodeSignature, true);
  assert.ok(before.slices[0].freeHeaderBytes >= 1024);

  const patched = patchMachO(bin, {
    ensureRpaths: ['@executable_path/Frameworks'],
    addDylibs: [{ path: '@rpath/CW3.dylib', weak: true }],
    stripCodeSignature: true,
  });
  const after = inspectMachO(patched);
  assert.equal(after.slices[0].hasCodeSignature, false);
  assert.deepEqual(after.slices[0].rpaths, ['/usr/lib/swift', '@executable_path/Frameworks']);
  const added = after.slices[0].dylibs.find((d) => d.path === '@rpath/CW3.dylib');
  assert.ok(added);
  assert.equal(added.weak, true);
  assert.equal(added.cmdName, 'LC_LOAD_WEAK_DYLIB');
});

await test('macho: patch Fat binary (arm64 + arm64e) & rewrite substrate dep', () => {
  const fat = buildSyntheticMachO({
    isFat: true,
    filetype: 6,
    idDylib: '@rpath/Old.dylib',
    dylibs: ['/Library/Frameworks/CydiaSubstrate.framework/CydiaSubstrate'],
    hasCodeSignature: true,
    headerPadBytes: 512,
  });
  const before = inspectMachO(fat);
  assert.equal(before.isFat, true);
  assert.deepEqual(before.slices.map((s) => s.arch), ['arm64', 'arm64e']);
  assert.equal(before.slices[0].needsSubstrate, true);

  const patched = patchMachO(fat, {
    setIdDylib: '@executable_path/Frameworks/New.dylib',
    rewriteDylibs: [{ match: /CydiaSubstrate/i, to: '@executable_path/Frameworks/libellekit.dylib' }],
    stripCodeSignature: true,
  });
  const after = inspectMachO(patched);
  for (const s of after.slices) {
    assert.equal(s.idDylib, '@executable_path/Frameworks/New.dylib');
    assert.equal(s.hasCodeSignature, false);
    assert.equal(s.dylibs[0].path, '@executable_path/Frameworks/libellekit.dylib');
  }
});

await test('macho: throws clear error when header padding is insufficient', () => {
  const tight = buildSyntheticMachO({
    arch: 'arm64',
    hasCodeSignature: false,
    headerPadBytes: 0,
  });
  assert.throws(
    () => patchMachO(tight, { addDylibs: [{ path: '@executable_path/Frameworks/VeryLongTweakName.dylib' }] }),
    /Không đủ vùng trống header/
  );
});

// ---------- Plist tests ----------

await test('plist: XML parse & serialize round-trip with escaping', () => {
  const orig = {
    CFBundleDisplayName: 'Game & Mod <v1>',
    CFBundleIdentifier: 'com.test.app',
    UIFileSharingEnabled: true,
    MinimumOSVersion: '13.0',
    UISupportedDevices: ['iPhone14,2', 'iPhone15,3'],
    BuildNum: 42,
    Ratio: 1.5,
  };
  const xmlBytes = serializeXmlPlist(orig);
  const parsed = parsePlist(xmlBytes);
  assert.deepEqual(parsed, orig);
});

await test('plist: bplist00 binary plist parser', () => {
  const orig = {
    CFBundleDisplayName: 'Ứng dụng Mẫu',
    CFBundleIdentifier: 'com.mobimi.bplist',
    CFBundleExecutable: 'TestApp',
    UIFileSharingEnabled: false,
    UISupportedDevices: ['iPhone15,2'],
    Rank: 7,
  };
  const bplist = buildSyntheticBplist(orig);
  const parsed = parsePlist(bplist);
  assert.deepEqual(parsed, orig);
});

// ---------- DEB tests ----------

await test('deb: extract control, dylib (rootless), and .bundle from data.tar.gz', async () => {
  const dylib = buildSyntheticMachO({
    arch: 'arm64',
    filetype: 6,
    idDylib: '@rpath/Mod.dylib',
    dylibs: ['/Library/Frameworks/CydiaSubstrate.framework/CydiaSubstrate'],
  });
  const controlText = strToU8('Package: com.mobimi.mod\nName: MyMod\nVersion: 1.2.3\nArchitecture: iphoneos-arm64\n');
  const controlGz = new Uint8Array(gzipSync(buildTar([{ path: './control', data: controlText }])));
  const dataGz = new Uint8Array(gzipSync(buildTar([
    { path: './var/jb/Library/MobileSubstrate/DynamicLibraries/Mod.dylib', data: dylib },
    { path: './var/jb/Library/Application Support/ModAssets.bundle/icon.txt', data: strToU8('hi') },
  ])));
  const deb = buildAr([
    { name: 'debian-binary', data: strToU8('2.0\n') },
    { name: 'control.tar.gz', data: controlGz },
    { name: 'data.tar.gz', data: dataGz },
  ]);

  const res = await extractDeb(deb);
  assert.equal(res.control.Package, 'com.mobimi.mod');
  assert.equal(res.control.Version, '1.2.3');
  assert.equal(res.dylibs.length, 1);
  assert.equal(res.dylibs[0].name, 'Mod.dylib');
  assert.equal(res.bundles.length, 1);
  assert.equal(res.bundles[0].relPath, 'ModAssets.bundle/icon.txt');
});

// ---------- Path plan & full IPA round-trip across all 4 combos + 3 runtimes ----------

await test('path-plan: exact load path and LC_RPATH matrix', () => {
  assert.equal(computeDylibLoadPath('A.dylib', 'rpath', 'Frameworks/'), '@rpath/A.dylib');
  assert.equal(computeRequiredRpath('rpath', 'Frameworks/'), '@executable_path/Frameworks');
  assert.equal(computeDylibLoadPath('A.dylib', 'rpath', '/'), '@rpath/A.dylib');
  assert.equal(computeRequiredRpath('rpath', '/'), '@executable_path/');
  assert.equal(computeDylibLoadPath('A.dylib', 'executable', 'Frameworks/'), '@executable_path/Frameworks/A.dylib');
  assert.equal(computeRequiredRpath('executable', 'Frameworks/'), null);
  assert.equal(computeDylibLoadPath('A.dylib', 'executable', '/'), '@executable_path/A.dylib');
  assert.equal(computeRequiredRpath('executable', '/'), null);
});

const combos = [
  { pathMode: 'rpath', targetDir: 'Frameworks/', runtimeMode: 'none' },
  { pathMode: 'rpath', targetDir: '/', runtimeMode: 'ellekit' },
  { pathMode: 'executable', targetDir: 'Frameworks/', runtimeMode: 'substrate' },
  { pathMode: 'executable', targetDir: '/', runtimeMode: 'ellekit' },
];

for (const c of combos) {
  await test(`injector round-trip: ${c.pathMode} + ${c.targetDir} + ${c.runtimeMode}`, async () => {
    const exec = buildSyntheticMachO({ arch: 'arm64', filetype: 2, rpaths: [], hasCodeSignature: true, headerPadBytes: 2048 });
    const plist = serializeXmlPlist({
      CFBundleDisplayName: 'TestApp',
      CFBundleIdentifier: 'com.orig.app',
      CFBundleExecutable: 'TestApp',
      CFBundleShortVersionString: '2.0',
      UISupportedDevices: ['iPhone14,2'],
    });
    const ipaBytes = buildSampleIpa(plist, exec);
    const ipaMeta = inspectIpaBytes(ipaBytes, 'TestApp.ipa');

    const tweakRaw = buildSyntheticMachO({
      arch: 'arm64',
      filetype: 6,
      idDylib: '@rpath/MyTweak.dylib',
      dylibs: ['/Library/Frameworks/CydiaSubstrate.framework/CydiaSubstrate'],
      hasCodeSignature: true,
    });
    const dataGz = new Uint8Array(gzipSync(buildTar([
      { path: './Library/MobileSubstrate/DynamicLibraries/MyTweak.dylib', data: tweakRaw },
      { path: './Library/Application Support/MyTweak.bundle/cfg.txt', data: strToU8('ok') },
    ])));
    const debBytes = buildAr([
      { name: 'debian-binary', data: strToU8('2.0\n') },
      { name: 'data.tar.gz', data: dataGz },
    ]);
    const tweakRes = await inspectTweakFile(debBytes, 'mytweak.deb');

    let runtimeBundle = null;
    if (c.runtimeMode === 'ellekit') {
      const ek = buildSyntheticMachO({ arch: 'arm64', filetype: 6, idDylib: '@rpath/libellekit.dylib', hasCodeSignature: true });
      runtimeBundle = await inspectRuntimeFile(ek, 'libellekit.dylib', 'ellekit');
    } else if (c.runtimeMode === 'substrate') {
      const subBin = buildSyntheticMachO({ arch: 'arm64', filetype: 6, idDylib: '@rpath/CydiaSubstrate.framework/CydiaSubstrate', hasCodeSignature: true });
      const subZip = zipSync({
        'CydiaSubstrate.framework/CydiaSubstrate': subBin,
        'CydiaSubstrate.framework/Info.plist': serializeXmlPlist({ CFBundleIdentifier: 'com.saurik.substrate' }),
      });
      runtimeBundle = await inspectRuntimeFile(subZip, 'CydiaSubstrate.zip', 'substrate');
    }

    // Sanity check warning emission on none + substrate-dependent tweak
    const plan = computeInjectionPlan({
      ipa: ipaMeta,
      tweaks: tweakRes.tweaks,
      runtimeMode: c.runtimeMode,
      runtimeBundle,
      pathMode: c.pathMode,
      targetDir: c.targetDir,
      weakLoad: true,
      stripCodeSignature: true,
    });
    if (c.runtimeMode === 'none') {
      assert.ok(plan.warnings.some((w) => w.includes('CydiaSubstrate/ElleKit')));
    } else {
      assert.equal(plan.warnings.length, 0);
    }

    const res = runInjectPipeline({
      ipaBytes,
      ipaMeta,
      tweaks: tweakRes.tweaks,
      runtimeMode: c.runtimeMode,
      runtimeBundle,
      pathMode: c.pathMode,
      targetDir: c.targetDir,
      weakLoad: true,
      stripCodeSignature: true,
      plistOverrides: {
        displayName: 'TestApp Mod',
        bundleId: 'com.mod.clone',
        enableFileSharing: true,
        removeSupportedDevices: true,
      },
    });

    const attrsMap = new Map();
    const outFiles = unzipSync(res.outBytes, {
      filter(f) { attrsMap.set(f.name, f.attrs); return true; },
    });

    const dirPrefix = c.targetDir === 'Frameworks/' ? 'Payload/TestApp.app/Frameworks/' : 'Payload/TestApp.app/';
    const expectedTweakZip = `${dirPrefix}MyTweak.dylib`;
    const expectedBundleZip = `${dirPrefix}MyTweak.bundle/cfg.txt`;
    const expectedTweakLoad = computeDylibLoadPath('MyTweak.dylib', c.pathMode, c.targetDir);

    assert.ok(outFiles[expectedTweakZip], `Missing ${expectedTweakZip}`);
    assert.ok(outFiles[expectedBundleZip], `Missing ${expectedBundleZip}`);
    assert.equal(strFromU8(outFiles[expectedBundleZip]), 'ok');

    // Verify Unix executable permission bit (0o755)
    assert.equal(((attrsMap.get('Payload/TestApp.app/TestApp') >>> 16) & 0o777), 0o755);
    assert.equal(((attrsMap.get(expectedTweakZip) >>> 16) & 0o777), 0o755);

    // Verify main executable Mach-O
    const outMain = inspectMachO(outFiles['Payload/TestApp.app/TestApp']).slices[0];
    assert.equal(outMain.hasCodeSignature, false);
    const reqRp = computeRequiredRpath(c.pathMode, c.targetDir);
    if (reqRp) assert.ok(outMain.rpaths.includes(reqRp), `Missing rpath ${reqRp}`);
    assert.ok(outMain.dylibs.some((d) => d.path === expectedTweakLoad && d.weak));

    // Verify runtime binary & rewritten tweak dependency
    const outTweak = inspectMachO(outFiles[expectedTweakZip]).slices[0];
    assert.equal(outTweak.idDylib, expectedTweakLoad);
    if (c.runtimeMode !== 'none') {
      const rtRel = c.runtimeMode === 'ellekit' ? 'libellekit.dylib' : 'CydiaSubstrate.framework/CydiaSubstrate';
      const rtZip = `${dirPrefix}${rtRel}`;
      const rtLoad = computeDylibLoadPath(rtRel, c.pathMode, c.targetDir);
      assert.ok(outFiles[rtZip], `Missing runtime ${rtZip}`);
      assert.equal(((attrsMap.get(rtZip) >>> 16) & 0o777), 0o755);
      assert.ok(outMain.dylibs.some((d) => d.path === rtLoad && d.weak));
      assert.ok(outTweak.dylibs.some((d) => d.path === rtLoad));
      assert.equal(inspectMachO(outFiles[rtZip]).slices[0].idDylib, rtLoad);
    }

    // Verify Info.plist edits
    const outPlist = parsePlist(outFiles['Payload/TestApp.app/Info.plist']);
    assert.equal(outPlist.CFBundleDisplayName, 'TestApp Mod');
    assert.equal(outPlist.CFBundleIdentifier, 'com.mod.clone');
    assert.equal(outPlist.UIFileSharingEnabled, true);
    assert.equal(outPlist.LSSupportsOpeningDocumentsInPlace, true);
    assert.equal(outPlist.UISupportedDevices, undefined);
  });
}

console.log(`\n${passed}/${passed + failed} checks passed`);
if (failed > 0) process.exit(1);
