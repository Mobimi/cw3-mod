// Shared pure-JS IPA inspection & injection pipeline (runs identically in Web Worker and Node.js tests)
import { unzipSync, zipSync, strToU8 } from '../vendor/codecs.bundle.mjs';
import { inspectMachO, patchMachO, buildSyntheticMachO, SUBSTRATE_DEP_RE } from './macho.js';
import { parsePlist, serializeXmlPlist } from './plist.js';
import { extractDeb } from './deb.js';
import { computeBundleEntryPath, computeInjectionPlan } from './path-plan.js';

const STORE_EXT_RE = /\.(png|jpe?g|webp|gif|mp3|m4a|aac|ogg|wav|mp4|mov|m4v|zip|car|gz|xz|zst|ipa)$/i;
const EXEC_ATTRS = (0o100755 << 16) >>> 0;
const FILE_ATTRS = (0o100644 << 16) >>> 0;

function baseName(p) {
  const idx = p.lastIndexOf('/');
  return idx >= 0 ? p.slice(idx + 1) : p;
}

function findMainInfoPlistPath(ipaBytes) {
  let candidate = null;
  unzipSync(ipaBytes, {
    filter(file) {
      if (!candidate && /^Payload\/[^/]+\.app\/Info\.plist$/.test(file.name)) {
        candidate = file.name;
        return true;
      }
      return false;
    },
  });
  return candidate;
}

export function inspectIpaBytes(ipaBytes, fileName = 'app.ipa') {
  const u8 = ipaBytes instanceof Uint8Array ? ipaBytes : new Uint8Array(ipaBytes);
  const infoMap = {};
  let infoPath = null;

  const firstPass = unzipSync(u8, {
    filter(file) {
      infoMap[file.name] = file.originalSize;
      if (!infoPath && /^Payload\/[^/]+\.app\/Info\.plist$/.test(file.name)) {
        infoPath = file.name;
        return true;
      }
      return false;
    },
  });

  if (!infoPath || !firstPass[infoPath]) {
    throw new Error('Không tìm thấy Payload/*.app/Info.plist trong tệp .ipa.');
  }

  const appFolder = infoPath.slice(0, infoPath.length - 'Info.plist'.length);
  const plist = parsePlist(firstPass[infoPath]);
  const executableName = plist.CFBundleExecutable;
  if (!executableName || typeof executableName !== 'string') {
    throw new Error('Info.plist thiếu CFBundleExecutable.');
  }

  const execPath = `${appFolder}${executableName}`;
  const execPass = unzipSync(u8, {
    filter(file) {
      return file.name === execPath;
    },
  });

  if (!execPass[execPath]) {
    throw new Error(`Không tìm thấy binary chính: ${execPath}`);
  }

  const macho = inspectMachO(execPass[execPath]);
  const existingFrameworks = Object.keys(infoMap).filter((k) => k.startsWith(`${appFolder}Frameworks/`)).length;

  return {
    fileName,
    fileSize: u8.byteLength,
    entryCount: Object.keys(infoMap).length,
    appFolder,
    infoPlistPath: infoPath,
    executableName,
    executablePath: execPath,
    displayName: plist.CFBundleDisplayName || plist.CFBundleName || executableName,
    bundleId: plist.CFBundleIdentifier || 'unknown',
    version: plist.CFBundleShortVersionString || plist.CFBundleVersion || '?',
    build: plist.CFBundleVersion || '',
    hasFileSharing: !!plist.UIFileSharingEnabled,
    hasSupportedDevices: Array.isArray(plist.UISupportedDevices) && plist.UISupportedDevices.length > 0,
    existingFrameworks,
    macho,
  };
}

export async function inspectTweakFile(bytes, fileName) {
  const u8 = bytes instanceof Uint8Array ? bytes : new Uint8Array(bytes);
  const lower = fileName.toLowerCase();

  if (lower.endsWith('.dylib')) {
    const macho = inspectMachO(u8);
    return {
      source: fileName,
      control: null,
      tweaks: [
        {
          id: `${fileName}-${Date.now()}-${Math.random().toString(36).slice(2, 7)}`,
          name: baseName(fileName),
          source: fileName,
          size: u8.byteLength,
          data: u8,
          macho,
          bundles: [],
        },
      ],
    };
  }

  if (lower.endsWith('.deb')) {
    const extracted = await extractDeb(u8);
    if (extracted.dylibs.length === 0) {
      throw new Error(`Không tìm thấy file .dylib nào trong ${fileName}.`);
    }
    const tweaks = extracted.dylibs.map((d, i) => ({
      id: `${d.name}-${Date.now()}-${i}-${Math.random().toString(36).slice(2, 7)}`,
      name: d.name,
      source: `${fileName} (${extracted.control.Package || 'deb'})`,
      size: d.data.byteLength,
      data: d.data,
      macho: inspectMachO(d.data),
      bundles: i === 0 ? extracted.bundles : [],
    }));
    return { source: fileName, control: extracted.control, tweaks };
  }

  throw new Error(`Định dạng tweak không hỗ trợ: ${fileName} (chỉ nhận .dylib hoặc .deb).`);
}

export async function inspectRuntimeFile(bytes, fileName, kind) {
  const u8 = bytes instanceof Uint8Array ? bytes : new Uint8Array(bytes);
  const lower = fileName.toLowerCase();
  const re = kind === 'ellekit' ? /ellekit/i : /substrate|cydiasubstrate/i;

  if (lower.endsWith('.dylib')) {
    const macho = inspectMachO(u8);
    const name = baseName(fileName);
    return {
      kind,
      fileName,
      mainRelPath: name,
      idDylib: macho.slices[0]?.idDylib || null,
      files: [{ relPath: name, data: u8 }],
      size: u8.byteLength,
    };
  }

  if (lower.endsWith('.deb')) {
    const extracted = await extractDeb(u8);
    const fwMatch = extracted.frameworks.find((f) => {
      const parts = f.relPath.split('/');
      const fwName = parts[0].replace(/\.framework$/i, '');
      return parts.length === 2 && parts[1] === fwName && re.test(f.relPath);
    });
    if (fwMatch) {
      const fwRoot = fwMatch.relPath.split('/')[0];
      const files = extracted.frameworks
        .filter((f) => f.relPath.startsWith(`${fwRoot}/`))
        .map((f) => ({ relPath: f.relPath, data: f.data }));
      const macho = inspectMachO(fwMatch.data);
      const size = files.reduce((s, f) => s + f.data.byteLength, 0);
      return { kind, fileName, mainRelPath: fwMatch.relPath, idDylib: macho.slices[0]?.idDylib || null, files, size };
    }
    const dylibMatch = extracted.dylibs.find((d) => re.test(d.name)) || extracted.dylibs[0];
    if (dylibMatch) {
      const macho = inspectMachO(dylibMatch.data);
      return {
        kind,
        fileName,
        mainRelPath: dylibMatch.name,
        idDylib: macho.slices[0]?.idDylib || null,
        files: [{ relPath: dylibMatch.name, data: dylibMatch.data }],
        size: dylibMatch.data.byteLength,
      };
    }
    throw new Error(`Không tìm thấy binary runtime (${kind}) trong ${fileName}.`);
  }

  if (lower.endsWith('.zip')) {
    const entries = unzipSync(u8);
    const keys = Object.keys(entries).filter((k) => !k.endsWith('/') && !baseName(k).startsWith('._'));
    const fwKeys = keys.filter((k) => /\.framework\//.test(k));
    if (fwKeys.length > 0) {
      const mapped = fwKeys.map((k) => {
        const m = /([^/]+\.framework\/.+)$/.exec(k);
        return { relPath: m[1], data: entries[k] };
      });
      const mainCand = mapped.find((f) => {
        const parts = f.relPath.split('/');
        return parts.length === 2 && parts[1] === parts[0].replace(/\.framework$/i, '');
      });
      if (mainCand) {
        const fwRoot = mainCand.relPath.split('/')[0];
        const files = mapped.filter((f) => f.relPath.startsWith(`${fwRoot}/`));
        const macho = inspectMachO(mainCand.data);
        const size = files.reduce((s, f) => s + f.data.byteLength, 0);
        return { kind, fileName, mainRelPath: mainCand.relPath, idDylib: macho.slices[0]?.idDylib || null, files, size };
      }
    }
    const dyKey = keys.find((k) => k.toLowerCase().endsWith('.dylib') && re.test(k)) || keys.find((k) => k.toLowerCase().endsWith('.dylib'));
    if (dyKey) {
      const data = entries[dyKey];
      const name = baseName(dyKey);
      const macho = inspectMachO(data);
      return { kind, fileName, mainRelPath: name, idDylib: macho.slices[0]?.idDylib || null, files: [{ relPath: name, data }], size: data.byteLength };
    }
    throw new Error(`Không tìm thấy .framework hoặc .dylib hợp lệ trong ${fileName}.`);
  }

  throw new Error(`Định dạng runtime không hỗ trợ: ${fileName} (nhận .dylib, .deb, .zip).`);
}

export function buildSampleWorkspace() {
  const execBytes = buildSyntheticMachO({
    arch: 'arm64',
    filetype: 2,
    rpaths: ['/usr/lib/swift'],
    dylibs: [
      '/System/Library/Frameworks/UIKit.framework/UIKit',
      '/System/Library/Frameworks/Foundation.framework/Foundation',
    ],
    hasCodeSignature: true,
    headerPadBytes: 2048,
  });

  const infoPlist = serializeXmlPlist({
    CFBundleDisplayName: 'DemoApp',
    CFBundleName: 'DemoApp',
    CFBundleIdentifier: 'com.mobimi.demoapp',
    CFBundleExecutable: 'DemoApp',
    CFBundleShortVersionString: '1.0.0',
    CFBundleVersion: '100',
    MinimumOSVersion: '13.0',
    UISupportedDevices: ['iPhone14,2', 'iPhone15,2'],
  });

  const ipaBytes = zipSync(
    {
      'Payload/DemoApp.app/Info.plist': [infoPlist, { os: 3, attrs: FILE_ATTRS, level: 1 }],
      'Payload/DemoApp.app/DemoApp': [execBytes, { os: 3, attrs: EXEC_ATTRS, level: 1 }],
      'Payload/DemoApp.app/Assets/banner.png': [new Uint8Array([137, 80, 78, 71, 13, 10, 26, 10]), { os: 3, attrs: FILE_ATTRS, level: 0 }],
    },
    { level: 1 }
  );

  const tweakBytes = buildSyntheticMachO({
    arch: 'arm64',
    filetype: 6,
    idDylib: '@rpath/SampleTweak.dylib',
    dylibs: [
      '/System/Library/Frameworks/UIKit.framework/UIKit',
      '/Library/Frameworks/CydiaSubstrate.framework/CydiaSubstrate',
    ],
    hasCodeSignature: true,
    headerPadBytes: 512,
  });

  const sampleEllekitBytes = buildSyntheticMachO({
    arch: 'arm64',
    filetype: 6,
    idDylib: '@rpath/libellekit.dylib',
    dylibs: ['/usr/lib/libSystem.B.dylib'],
    hasCodeSignature: true,
    headerPadBytes: 512,
  });

  return {
    ipaName: 'DemoApp.ipa',
    ipaBytes,
    tweakName: 'SampleTweak.dylib',
    tweakBytes,
    runtimeHintName: 'libellekit-sample.dylib',
    sampleEllekitBytes,
  };
}

/**
 * Full 4-stage IPA injection pipeline.
 * params: {
 *   ipaBytes, ipaMeta, tweaks: [{ id, name, data, macho, bundles }],
 *   runtimeMode, runtimeBundle, pathMode, targetDir, weakLoad, stripCodeSignature,
 *   plistOverrides: { displayName, bundleId, enableFileSharing, removeSupportedDevices }
 * }
 */
export function runInjectPipeline(params, onProgress = () => {}) {
  const {
    ipaBytes,
    ipaMeta,
    tweaks = [],
    runtimeMode = 'none',
    runtimeBundle = null,
    pathMode = 'rpath',
    targetDir = 'Frameworks/',
    weakLoad = true,
    stripCodeSignature = true,
    plistOverrides = {},
  } = params;

  const u8 = ipaBytes instanceof Uint8Array ? ipaBytes : new Uint8Array(ipaBytes);
  const plan = computeInjectionPlan({
    ipa: ipaMeta,
    tweaks,
    runtimeMode,
    runtimeBundle,
    pathMode,
    targetDir,
    weakLoad,
    stripCodeSignature,
  });

  if (runtimeMode !== 'none' && !runtimeBundle) {
    throw new Error(`Bạn đang chọn runtime ${runtimeMode === 'substrate' ? 'CydiaSubstrate' : 'ElleKit'} nhưng chưa nạp file runtime.`);
  }

  // Stage 1: Full unzip capturing Unix attrs
  onProgress(1, 15, 'Đang giải nén gói IPA...');
  const origAttrs = new Map();
  const files = unzipSync(u8, {
    filter(file) {
      origAttrs.set(file.name, file.attrs || 0);
      return true;
    },
  });

  // Fallback Info.plist lookup if caller didn't pre-inspect
  let appFolder = ipaMeta?.appFolder || null;
  let infoPlistPath = ipaMeta?.infoPlistPath || null;
  let execPath = ipaMeta?.executablePath || null;
  if (!infoPlistPath) {
    infoPlistPath = Object.keys(files).find((k) => /^Payload\/[^/]+\.app\/Info\.plist$/.test(k)) || null;
    if (!infoPlistPath) throw new Error('Không tìm thấy Info.plist trong IPA.');
    appFolder = infoPlistPath.slice(0, infoPlistPath.length - 'Info.plist'.length);
    const parsed = parsePlist(files[infoPlistPath]);
    execPath = `${appFolder}${parsed.CFBundleExecutable}`;
  }
  if (!files[execPath]) {
    throw new Error(`Không tìm thấy executable chính: ${execPath}`);
  }

  // Stage 2: Patch Mach-O binaries & Info.plist
  onProgress(2, 45, 'Đang vá Load Commands Mach-O...');
  const execFiles = new Set([execPath]);

  files[execPath] = patchMachO(files[execPath], {
    ensureRpaths: plan.mainBinaryOps.ensureRpaths,
    addDylibs: plan.mainBinaryOps.addDylibs,
    stripCodeSignature: plan.mainBinaryOps.stripCodeSignature,
  });

  if (plan.runtimeOps && runtimeBundle) {
    for (const f of runtimeBundle.files) {
      const zipPath = computeBundleEntryPath(appFolder, targetDir, f.relPath);
      if (f.relPath === runtimeBundle.mainRelPath) {
        files[zipPath] = patchMachO(f.data, {
          setIdDylib: plan.runtimeOps.setIdDylib,
          stripCodeSignature: plan.runtimeOps.stripCodeSignature,
        });
        execFiles.add(zipPath);
      } else {
        files[zipPath] = f.data;
        origAttrs.set(zipPath, FILE_ATTRS);
      }
    }
  }

  for (const op of plan.tweakOps) {
    const tObj = tweaks.find((t) => t.id === op.id);
    if (!tObj) continue;
    const rewriteRules = op.rewrites.map((rw) => ({ match: rw.from, to: rw.to }));
    if (plan.runtimeOps) {
      rewriteRules.push({ match: SUBSTRATE_DEP_RE, to: plan.runtimeOps.loadPath });
    }
    const patchedTweak = patchMachO(tObj.data, {
      setIdDylib: op.setIdDylib,
      rewriteDylibs: rewriteRules,
      stripCodeSignature: op.stripCodeSignature,
    });
    files[op.zipPath] = patchedTweak;
    execFiles.add(op.zipPath);

    for (const b of tObj.bundles || []) {
      const bPath = computeBundleEntryPath(appFolder, targetDir, b.relPath);
      files[bPath] = b.data;
      origAttrs.set(bPath, FILE_ATTRS);
    }
  }

  // Patch Info.plist only when at least one override is requested
  const wantDisplayName = !!plistOverrides.displayName?.trim();
  const wantBundleId = !!plistOverrides.bundleId?.trim();
  const wantFileSharing = !!plistOverrides.enableFileSharing;
  const wantRemoveSupported = !!plistOverrides.removeSupportedDevices;
  let plistModified = false;

  if (wantDisplayName || wantBundleId || wantFileSharing || wantRemoveSupported) {
    onProgress(2, 60, 'Đang cập nhật Info.plist...');
    const plist = parsePlist(files[infoPlistPath]);
    if (wantDisplayName) plist.CFBundleDisplayName = plistOverrides.displayName.trim();
    if (wantBundleId) plist.CFBundleIdentifier = plistOverrides.bundleId.trim();
    if (wantFileSharing) {
      plist.UIFileSharingEnabled = true;
      plist.LSSupportsOpeningDocumentsInPlace = true;
    }
    if (wantRemoveSupported) delete plist.UISupportedDevices;
    files[infoPlistPath] = serializeXmlPlist(plist);
    plistModified = true;
  }

  // Stage 3: Re-pack IPA preserving Unix permissions & fast compression
  onProgress(3, 75, 'Đang đóng gói lại IPA...');
  const zipInput = {};
  for (const [name, data] of Object.entries(files)) {
    if (name.endsWith('/')) continue;
    const isExec = execFiles.has(name);
    const saved = origAttrs.get(name) || 0;
    const attrs = isExec ? EXEC_ATTRS : (saved || FILE_ATTRS);
    const level = STORE_EXT_RE.test(name) ? 0 : 1;
    zipInput[name] = [data, { os: 3, attrs, level }];
  }

  const outBytes = zipSync(zipInput, { level: 1 });
  const sizeLabel = outBytes.byteLength < 1024 * 1024
    ? `${(outBytes.byteLength / 1024).toFixed(1)} KB`
    : `${(outBytes.byteLength / (1024 * 1024)).toFixed(2)} MB`;
  onProgress(4, 100, `Hoàn tất (${sizeLabel}).`);

  return {
    outBytes,
    plan,
    plistModified,
    injectedCount: tweaks.length,
    runtimeInjected: !!(plan.runtimeOps && runtimeBundle),
    patchedMainMachO: inspectMachO(files[execPath]),
  };
}
