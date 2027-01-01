// Load-path planner & live diff generator for @rpath / @executable_path and / / Frameworks/
import { SUBSTRATE_DEP_RE } from './macho.js';

export function computeRequiredRpath(pathMode, targetDir) {
  if (pathMode !== 'rpath') return null;
  return targetDir === 'Frameworks/' ? '@executable_path/Frameworks' : '@executable_path/';
}

export function computeDylibLoadPath(relativeName, pathMode, targetDir) {
  const clean = relativeName.replace(/^\/+/, '');
  if (pathMode === 'rpath') return `@rpath/${clean}`;
  if (targetDir === 'Frameworks/') return `@executable_path/Frameworks/${clean}`;
  return `@executable_path/${clean}`;
}

export function computeBundleEntryPath(appFolder, targetDir, relativeName) {
  const app = appFolder.endsWith('/') ? appFolder : `${appFolder}/`;
  const clean = relativeName.replace(/^\/+/, '');
  return targetDir === 'Frameworks/' ? `${app}Frameworks/${clean}` : `${app}${clean}`;
}

export function defaultRuntimeMainRelPath(runtimeMode, runtimeBundle) {
  if (runtimeBundle && runtimeBundle.mainRelPath) return runtimeBundle.mainRelPath;
  if (runtimeMode === 'substrate') return 'CydiaSubstrate.framework/CydiaSubstrate';
  if (runtimeMode === 'ellekit') return 'libellekit.dylib';
  return null;
}

/**
 * Compute full injection operations and live before/after load-command diff.
 * state: {
 *   ipa: { appFolder, executableName, macho } | null,
 *   tweaks: Array<{ id, name, macho, source }>,
 *   runtimeMode: 'none' | 'substrate' | 'ellekit',
 *   runtimeBundle: { mainRelPath, files, fileName } | null,
 *   pathMode: 'rpath' | 'executable',
 *   targetDir: '/' | 'Frameworks/',
 *   weakLoad: boolean,
 *   stripCodeSignature: boolean,
 * }
 */
export function computeInjectionPlan(state) {
  const {
    ipa = null,
    tweaks = [],
    runtimeMode = 'none',
    runtimeBundle = null,
    pathMode = 'rpath',
    targetDir = 'Frameworks/',
    weakLoad = true,
    stripCodeSignature = true,
  } = state;

  const warnings = [];
  const mainSlice = ipa?.macho?.slices?.[0] || null;
  const existingRpaths = new Set(mainSlice?.rpaths || []);
  const existingDylibs = new Set((mainSlice?.dylibs || []).map((d) => d.path));

  const requiredRpath = computeRequiredRpath(pathMode, targetDir);
  const ensureRpaths = requiredRpath ? [requiredRpath] : [];
  const addDylibs = [];
  const loadCmdName = weakLoad ? 'LC_LOAD_WEAK_DYLIB' : 'LC_LOAD_DYLIB';

  const runtimeMainRel = runtimeMode !== 'none' ? defaultRuntimeMainRelPath(runtimeMode, runtimeBundle) : null;
  const runtimeLoadPath = runtimeMainRel ? computeDylibLoadPath(runtimeMainRel, pathMode, targetDir) : null;

  if (runtimeMode !== 'none' && !runtimeBundle) {
    const label = runtimeMode === 'substrate' ? 'CydiaSubstrate' : 'ElleKit';
    warnings.push(`Chưa nạp gói runtime ${label}. Kéo thả file .dylib/.deb/.zip của ${label} để nhúng vào IPA.`);
  }

  const anyTweakNeedsSub = tweaks.some((t) => t.macho?.slices?.some((s) => s.needsSubstrate));
  if (anyTweakNeedsSub && runtimeMode === 'none') {
    warnings.push('Có tweak phụ thuộc CydiaSubstrate/ElleKit nhưng đang chọn "Không nhúng" — app có thể crash khi mở.');
  }

  if (runtimeLoadPath && (runtimeBundle || runtimeMode !== 'none')) {
    addDylibs.push({ path: runtimeLoadPath, weak: weakLoad, isRuntime: true });
  }

  const tweakOps = tweaks.map((t) => {
    const loadPath = computeDylibLoadPath(t.name, pathMode, targetDir);
    const rewrites = [];
    const seen = new Set();
    for (const s of t.macho?.slices || []) {
      for (const d of s.dylibs || []) {
        if (runtimeLoadPath && SUBSTRATE_DEP_RE.test(d.path) && d.path !== runtimeLoadPath && !seen.has(d.path)) {
          seen.add(d.path);
          rewrites.push({ from: d.path, to: runtimeLoadPath });
        }
      }
    }
    addDylibs.push({ path: loadPath, weak: weakLoad, isRuntime: false, tweakName: t.name });
    return {
      id: t.id,
      name: t.name,
      zipPath: ipa ? computeBundleEntryPath(ipa.appFolder, targetDir, t.name) : `${targetDir}${t.name}`,
      loadPath,
      setIdDylib: loadPath,
      rewrites,
      stripCodeSignature,
    };
  });

  const runtimeOps = runtimeLoadPath
    ? {
        kind: runtimeMode,
        mainRelPath: runtimeMainRel,
        mainZipPath: ipa ? computeBundleEntryPath(ipa.appFolder, targetDir, runtimeMainRel) : `${targetDir}${runtimeMainRel}`,
        loadPath: runtimeLoadPath,
        setIdDylib: runtimeLoadPath,
        stripCodeSignature,
      }
    : null;

  // Build live diff entries for UI
  const mainDiff = [];
  if (mainSlice) {
    for (const rp of mainSlice.rpaths) {
      mainDiff.push({ kind: 'ctx', cmd: 'LC_RPATH', text: rp });
    }
  }
  for (const rp of ensureRpaths) {
    if (!existingRpaths.has(rp)) {
      mainDiff.push({ kind: 'add', cmd: 'LC_RPATH', text: rp });
    }
  }
  if (mainSlice) {
    for (const d of mainSlice.dylibs) {
      mainDiff.push({ kind: 'ctx', cmd: d.cmdName, text: d.path });
    }
  }
  const seenAdded = new Set();
  for (const d of addDylibs) {
    if (!existingDylibs.has(d.path) && !seenAdded.has(d.path)) {
      seenAdded.add(d.path);
      mainDiff.push({ kind: 'add', cmd: loadCmdName, text: d.path });
    }
  }
  if (stripCodeSignature && mainSlice?.hasCodeSignature) {
    mainDiff.push({ kind: 'del', cmd: 'LC_CODE_SIGNATURE', text: 'Gỡ chữ ký cũ (signer sẽ ký lại)' });
  }

  const tweakDiffs = tweakOps.map((op) => {
    const tObj = tweaks.find((t) => t.id === op.id);
    const oldId = tObj?.macho?.slices?.[0]?.idDylib || null;
    const ops = [];
    if (oldId && oldId !== op.setIdDylib) {
      ops.push({ kind: 'del', cmd: 'LC_ID_DYLIB', text: oldId });
      ops.push({ kind: 'add', cmd: 'LC_ID_DYLIB', text: op.setIdDylib });
    } else if (!oldId) {
      ops.push({ kind: 'add', cmd: 'LC_ID_DYLIB', text: op.setIdDylib });
    }
    for (const rw of op.rewrites) {
      ops.push({ kind: 'del', cmd: 'LC_LOAD_DYLIB', text: rw.from });
      ops.push({ kind: 'add', cmd: 'LC_LOAD_DYLIB', text: rw.to });
    }
    if (stripCodeSignature && tObj?.macho?.slices?.some((s) => s.hasCodeSignature)) {
      ops.push({ kind: 'del', cmd: 'LC_CODE_SIGNATURE', text: 'Gỡ chữ ký cũ' });
    }
    return { name: op.name, zipPath: op.zipPath, loadPath: op.loadPath, ops };
  });

  if (runtimeOps && runtimeBundle) {
    const oldId = runtimeBundle.idDylib || null;
    const ops = [];
    if (oldId && oldId !== runtimeOps.setIdDylib) {
      ops.push({ kind: 'del', cmd: 'LC_ID_DYLIB', text: oldId });
      ops.push({ kind: 'add', cmd: 'LC_ID_DYLIB', text: runtimeOps.setIdDylib });
    }
    if (stripCodeSignature) {
      ops.push({ kind: 'del', cmd: 'LC_CODE_SIGNATURE', text: 'Gỡ chữ ký cũ' });
    }
    tweakDiffs.unshift({
      name: `${runtimeBundle.fileName} (runtime)`,
      zipPath: runtimeOps.mainZipPath,
      loadPath: runtimeOps.loadPath,
      ops,
    });
  }

  return {
    pathMode,
    targetDir,
    requiredRpath,
    mainBinaryOps: {
      ensureRpaths,
      addDylibs: addDylibs.map(({ path, weak }) => ({ path, weak })),
      stripCodeSignature,
    },
    tweakOps,
    runtimeOps,
    warnings,
    diff: {
      main: mainDiff,
      tweaks: tweakDiffs,
    },
  };
}
