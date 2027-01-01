import { computeInjectionPlan, computeDylibLoadPath, computeRequiredRpath } from './lib/path-plan.js';
import { saveRuntime, loadRuntime, deleteRuntime } from './lib/runtime-store.js';

const worker = new Worker('./worker.js', { type: 'module' });
let reqCounter = 1;
const pending = new Map();

function callWorker(type, payload, onProgress = null, transfers = []) {
  const id = reqCounter++;
  return new Promise((resolve, reject) => {
    pending.set(id, { resolve, reject, onProgress });
    worker.postMessage({ id, type, payload }, transfers);
  });
}

worker.onmessage = (event) => {
  const msg = event.data || {};
  const entry = pending.get(msg.id);
  if (!entry) return;
  if (msg.type === 'progress') {
    if (entry.onProgress) entry.onProgress(msg.stage, msg.percent, msg.message);
    return;
  }
  pending.delete(msg.id);
  if (msg.ok) entry.resolve(msg.result);
  else entry.reject(new Error(msg.error || 'Lỗi không xác định trong Web Worker.'));
};

worker.onerror = (err) => {
  addLog(`Worker error: ${err.message}`, 'err');
  showError(`Lỗi Web Worker: ${err.message}`);
};

const state = {
  ipaName: null,
  ipaBytes: null,
  ipaMeta: null,
  tweaks: [],
  runtimeMode: 'none',
  runtimeCache: { substrate: null, ellekit: null },
  sampleRuntime: null,
  pathMode: 'rpath',
  targetDir: 'Frameworks/',
  weakLoad: true,
  stripCodeSignature: true,
  plistOverrides: {
    displayName: '',
    bundleId: '',
    enableFileSharing: false,
    removeSupportedDevices: false,
  },
  downloadUrl: null,
  busy: false,
  logs: [],
};

const $ = (id) => document.getElementById(id);

function fmtBytes(n) {
  if (!Number.isFinite(n) || n <= 0) return '0 B';
  if (n < 1024) return `${n} B`;
  if (n < 1024 * 1024) return `${(n / 1024).toFixed(1)} KB`;
  return `${(n / (1024 * 1024)).toFixed(2)} MB`;
}

function addLog(text, kind = 'info') {
  const ts = new Date().toLocaleTimeString('vi-VN', { hour12: false });
  state.logs.unshift({ ts, text, kind });
  if (state.logs.length > 80) state.logs.pop();
  renderLogs();
}

function showError(msg) {
  const box = $('errorBox');
  if (!msg) {
    box.hidden = true;
    box.textContent = '';
    return;
  }
  box.textContent = msg;
  box.hidden = false;
}

function el(tag, className, text) {
  const node = document.createElement(tag);
  if (className) node.className = className;
  if (text !== undefined && text !== null) node.textContent = text;
  return node;
}

function activeRuntimeBundle() {
  if (state.runtimeMode === 'none') return null;
  return state.runtimeCache[state.runtimeMode] || null;
}

function renderIpaMeta() {
  const grid = $('ipaMeta');
  const clearBtn = $('btnClearIpa');
  const title = $('ipaDropTitle');

  if (!state.ipaMeta) {
    grid.hidden = true;
    grid.innerHTML = '';
    clearBtn.hidden = true;
    title.textContent = 'Kéo thả hoặc chọn file .ipa';
    return;
  }

  const m = state.ipaMeta;
  const s0 = m.macho.slices[0];
  const archs = m.macho.slices.map((s) => s.arch).join(', ');
  const items = [
    ['Ứng dụng', `${m.displayName} (${m.version})`],
    ['Bundle ID', m.bundleId],
    ['Binary chính', m.executableName, true],
    ['Kiến trúc', `${archs}${m.macho.isFat ? ' (Fat)' : ''}`, true],
    ['Kích thước IPA', fmtBytes(m.fileSize)],
    ['Padding header trống', `${s0.freeHeaderBytes} B`],
  ];

  grid.innerHTML = '';
  for (const [k, v, mono] of items) {
    const wrap = el('div', mono ? 'meta-item mono' : 'meta-item');
    wrap.appendChild(el('dt', null, k));
    wrap.appendChild(el('dd', null, v));
    grid.appendChild(wrap);
  }
  grid.hidden = false;
  clearBtn.hidden = false;
  title.textContent = m.fileName;
}

function renderTweakList() {
  const list = $('tweakList');
  list.innerHTML = '';
  for (const t of state.tweaks) {
    const li = el('li', 'tweak-item');
    const meta = el('div', 'tweak-meta');
    meta.appendChild(el('div', 'tweak-name', t.name));

    const archs = (t.macho?.slices || []).map((s) => s.arch).join(', ');
    const needsSub = t.macho?.slices?.some((s) => s.needsSubstrate);
    const bundleCount = t.bundles?.length || 0;
    const parts = [archs, fmtBytes(t.size)];
    if (bundleCount > 0) parts.push(`${bundleCount} file .bundle`);
    parts.push(needsSub ? 'Cần Substrate/ElleKit' : 'Không cần Substrate');

    const sub = el('div', needsSub && state.runtimeMode === 'none' ? 'tweak-sub is-warn' : 'tweak-sub', parts.join(' · '));
    meta.appendChild(sub);

    const rm = el('button', 'btn-link', 'Xóa');
    rm.type = 'button';
    rm.setAttribute('aria-label', `Xóa ${t.name}`);
    rm.onclick = () => {
      state.tweaks = state.tweaks.filter((x) => x.id !== t.id);
      renderAll();
    };

    li.appendChild(meta);
    li.appendChild(rm);
    list.appendChild(li);
  }
}

function renderRuntimeBar() {
  const bar = $('runtimeBar');
  const note = $('runtimeLegalNote');
  const sampleBtn = $('btnSampleRuntime');
  const clearBtn = $('btnClearRuntime');
  const status = $('runtimeStatus');

  if (state.runtimeMode === 'none') {
    bar.hidden = true;
    note.hidden = true;
    return;
  }

  bar.hidden = false;
  note.hidden = false;
  const label = state.runtimeMode === 'substrate' ? 'CydiaSubstrate' : 'ElleKit';
  const cached = activeRuntimeBundle();
  if (cached) {
    status.textContent = `Đã sẵn sàng (${label}): ${cached.fileName} · ${fmtBytes(cached.size)}`;
    clearBtn.hidden = false;
  } else {
    status.textContent = `Chưa có file ${label} trong cache trình duyệt.`;
    clearBtn.hidden = true;
  }
  sampleBtn.hidden = !(state.runtimeMode === 'ellekit' && state.sampleRuntime && !cached);
}

function renderPathPreview() {
  const preview = $('pathPreview');
  const sampleName = state.tweaks[0]?.name || 'MyTweak.dylib';
  const loadPath = computeDylibLoadPath(sampleName, state.pathMode, state.targetDir);
  const rp = computeRequiredRpath(state.pathMode, state.targetDir);
  const lines = [`Đích tệp: Payload/<App>.app${state.targetDir === 'Frameworks/' ? '/Frameworks/' : '/'}${sampleName}`];
  if (rp) lines.push(`LC_RPATH: ${rp}`);
  lines.push(`Load path: ${loadPath}`);
  preview.textContent = lines.join('\n');
  preview.style.whiteSpace = 'pre-wrap';
}

function renderDiff(plan) {
  const pane = $('paneDiff');
  pane.innerHTML = '';

  if (!state.ipaMeta && state.tweaks.length === 0) {
    pane.appendChild(el('div', 'empty-state', 'Thả file .ipa (hoặc bấm "Nạp IPA mẫu") để xem trước thay đổi Load Commands.'));
    return;
  }

  const mainBlock = el('div', 'diff-block');
  const mHead = el('div', 'diff-title');
  mHead.appendChild(el('h3', null, state.ipaMeta ? state.ipaMeta.executablePath : 'Binary chính (chưa nạp IPA)'));
  mHead.appendChild(el('span', 'diff-sub', `${state.pathMode === 'rpath' ? '@rpath' : '@executable_path'} · ${state.targetDir}`));
  mainBlock.appendChild(mHead);

  const mTable = el('div', 'diff-table');
  if (plan.diff.main.length === 0) {
    mTable.appendChild(el('div', 'diff-row is-ctx', 'Không có thay đổi.'));
  } else {
    for (const row of plan.diff.main) {
      const r = el('div', `diff-row is-${row.kind}`);
      r.appendChild(el('span', 'diff-sign', row.kind === 'add' ? '+' : row.kind === 'del' ? '-' : ' '));
      r.appendChild(el('span', 'diff-cmd', row.cmd));
      r.appendChild(el('span', 'diff-path', row.text));
      mTable.appendChild(r);
    }
  }
  mainBlock.appendChild(mTable);
  pane.appendChild(mainBlock);

  for (const td of plan.diff.tweaks) {
    const block = el('div', 'diff-block');
    const head = el('div', 'diff-title');
    head.appendChild(el('h3', null, td.name));
    head.appendChild(el('span', 'diff-sub', td.zipPath));
    block.appendChild(head);

    const table = el('div', 'diff-table');
    if (td.ops.length === 0) {
      const r = el('div', 'diff-row is-ctx');
      r.appendChild(el('span', 'diff-sign', ' '));
      r.appendChild(el('span', 'diff-cmd', 'OK'));
      r.appendChild(el('span', 'diff-path', 'Không cần sửa đường dẫn phụ thuộc.'));
      table.appendChild(r);
    } else {
      for (const op of td.ops) {
        const r = el('div', `diff-row is-${op.kind}`);
        r.appendChild(el('span', 'diff-sign', op.kind === 'add' ? '+' : '-'));
        r.appendChild(el('span', 'diff-cmd', op.cmd));
        r.appendChild(el('span', 'diff-path', op.text));
        table.appendChild(r);
      }
    }
    block.appendChild(table);
    pane.appendChild(block);
  }
}

function renderXray() {
  const pane = $('paneXray');
  pane.innerHTML = '';

  const targets = [];
  if (state.ipaMeta) targets.push({ label: state.ipaMeta.executablePath, macho: state.ipaMeta.macho });
  for (const t of state.tweaks) targets.push({ label: t.name, macho: t.macho });

  if (targets.length === 0) {
    pane.appendChild(el('div', 'empty-state', 'Chưa có binary Mach-O nào để phân tích.'));
    return;
  }

  for (const target of targets) {
    for (const s of target.macho.slices) {
      const card = el('div', 'slice-card');
      const head = el('div', 'slice-head');
      head.appendChild(el('span', null, `${target.label} (${s.arch})`));
      head.appendChild(
        el(
          'span',
          'slice-stats',
          `ncmds=${s.ncmds} · sizeofcmds=${s.sizeofcmds}B · trống=${s.freeHeaderBytes}B · sig=${s.hasCodeSignature ? 'có' : 'không'}`
        )
      );
      card.appendChild(head);

      if (s.idDylib) {
        card.appendChild(el('div', 'diff-sub', `ID: ${s.idDylib}`));
      }
      if (s.rpaths.length > 0) {
        const rpLabel = el('div', 'diff-sub', `LC_RPATH (${s.rpaths.length}):`);
        rpLabel.style.marginTop = '6px';
        card.appendChild(rpLabel);
        const ul = el('ul', 'xray-list');
        for (const rp of s.rpaths) ul.appendChild(el('li', null, rp));
        card.appendChild(ul);
      }
      const dyLabel = el('div', 'diff-sub', `Dylib (${s.dylibs.length}):`);
      dyLabel.style.marginTop = '6px';
      card.appendChild(dyLabel);
      const ul = el('ul', 'xray-list');
      for (const d of s.dylibs) ul.appendChild(el('li', null, `${d.cmdName}: ${d.path}`));
      card.appendChild(ul);

      pane.appendChild(card);
    }
  }
}

function renderLogs() {
  const pane = $('paneLog');
  pane.innerHTML = '';
  if (state.logs.length === 0) {
    pane.appendChild(el('div', 'empty-state', 'Chưa có hoạt động nào.'));
    return;
  }
  const ul = el('ul', 'log-list');
  for (const item of state.logs) {
    const cls = item.kind === 'err' ? 'log-item is-err' : item.kind === 'ok' ? 'log-item is-ok' : 'log-item';
    ul.appendChild(el('li', cls, `[${item.ts}] ${item.text}`));
  }
  pane.appendChild(ul);
}

function renderAll() {
  renderIpaMeta();
  renderTweakList();
  renderRuntimeBar();
  renderPathPreview();

  const plan = computeInjectionPlan({
    ipa: state.ipaMeta,
    tweaks: state.tweaks,
    runtimeMode: state.runtimeMode,
    runtimeBundle: activeRuntimeBundle(),
    pathMode: state.pathMode,
    targetDir: state.targetDir,
    weakLoad: state.weakLoad,
    stripCodeSignature: state.stripCodeSignature,
  });

  const warnBox = $('warningBox');
  if (plan.warnings.length > 0) {
    warnBox.textContent = plan.warnings.join(' ');
    warnBox.hidden = false;
  } else {
    warnBox.hidden = true;
  }

  const canInject =
    !state.busy &&
    !!state.ipaBytes &&
    (state.tweaks.length > 0 || !!activeRuntimeBundle()) &&
    (state.runtimeMode === 'none' || !!activeRuntimeBundle());
  $('btnInject').disabled = !canInject;

  renderDiff(plan);
  renderXray();
  renderLogs();
}

async function handleIpaFile(file) {
  if (!file) return;
  showError('');
  try {
    addLog(`Đang quét ${file.name} (${fmtBytes(file.size)})...`);
    const buf = new Uint8Array(await file.arrayBuffer());
    const meta = await callWorker('inspect-ipa', { bytes: buf, fileName: file.name });
    state.ipaName = file.name;
    state.ipaBytes = buf;
    state.ipaMeta = meta;
    addLog(`Đã nạp ${meta.displayName} (${meta.bundleId}) — ${meta.macho.slices.map((s) => s.arch).join(', ')}`, 'ok');
    renderAll();
  } catch (err) {
    showError(err.message);
    addLog(err.message, 'err');
  }
}

async function handleTweakFiles(fileList) {
  if (!fileList || fileList.length === 0) return;
  showError('');
  for (const file of Array.from(fileList)) {
    try {
      const buf = new Uint8Array(await file.arrayBuffer());
      const res = await callWorker('inspect-tweak', { bytes: buf, fileName: file.name }, null, [buf.buffer]);
      state.tweaks.push(...res.tweaks);
      addLog(`Đã thêm ${res.tweaks.length} dylib từ ${file.name}`, 'ok');
    } catch (err) {
      showError(err.message);
      addLog(err.message, 'err');
    }
  }
  renderAll();
}

async function handleRuntimeFile(file) {
  if (!file || state.runtimeMode === 'none') return;
  showError('');
  try {
    const kind = state.runtimeMode;
    const buf = new Uint8Array(await file.arrayBuffer());
    const record = await callWorker('inspect-runtime', { bytes: buf, fileName: file.name, kind }, null, [buf.buffer]);
    await saveRuntime(kind, record);
    state.runtimeCache[kind] = record;
    addLog(`Đã lưu cache runtime ${kind}: ${record.fileName} (${record.mainRelPath})`, 'ok');
    renderAll();
  } catch (err) {
    showError(err.message);
    addLog(err.message, 'err');
  }
}

function wireDropzone(zoneId, onFiles) {
  const zone = $(zoneId);
  ['dragenter', 'dragover'].forEach((ev) => {
    zone.addEventListener(ev, (e) => {
      e.preventDefault();
      zone.classList.add('is-drag');
    });
  });
  ['dragleave', 'drop'].forEach((ev) => {
    zone.addEventListener(ev, (e) => {
      e.preventDefault();
      zone.classList.remove('is-drag');
    });
  });
  zone.addEventListener('drop', (e) => {
    if (e.dataTransfer?.files?.length) onFiles(e.dataTransfer.files);
  });
}

function initTabs() {
  const tabs = [
    ['tabDiff', 'paneDiff'],
    ['tabXray', 'paneXray'],
    ['tabLog', 'paneLog'],
  ];
  const activate = (activeIdx) => {
    tabs.forEach(([tId, pId], idx) => {
      const btn = $(tId);
      const pane = $(pId);
      const on = idx === activeIdx;
      btn.setAttribute('aria-selected', on ? 'true' : 'false');
      btn.tabIndex = on ? 0 : -1;
      pane.hidden = !on;
    });
  };
  tabs.forEach(([tId], idx) => {
    const btn = $(tId);
    btn.addEventListener('click', () => activate(idx));
    btn.addEventListener('keydown', (e) => {
      if (e.key === 'ArrowRight') { e.preventDefault(); activate((idx + 1) % tabs.length); $(tabs[(idx + 1) % tabs.length][0]).focus(); }
      if (e.key === 'ArrowLeft') { e.preventDefault(); activate((idx - 1 + tabs.length) % tabs.length); $(tabs[(idx - 1 + tabs.length) % tabs.length][0]).focus(); }
    });
  });
}

function initTheme() {
  const saved = localStorage.getItem('ipainject-theme') || 'light';
  const apply = (theme) => {
    document.documentElement.setAttribute('data-theme', theme);
    const btn = $('btnTheme');
    btn.textContent = theme === 'dark' ? 'Giao diện sáng' : 'Giao diện tối';
    btn.setAttribute('aria-pressed', theme === 'dark' ? 'true' : 'false');
  };
  apply(saved);
  $('btnTheme').addEventListener('click', () => {
    const next = document.documentElement.getAttribute('data-theme') === 'dark' ? 'light' : 'dark';
    localStorage.setItem('ipainject-theme', next);
    apply(next);
  });
}

async function init() {
  initTheme();
  initTabs();

  // Restore cached runtimes from IndexedDB (ignore failures in private browsing)
  try {
    state.runtimeCache.substrate = await loadRuntime('substrate');
    state.runtimeCache.ellekit = await loadRuntime('ellekit');
  } catch {
    // No IndexedDB available
  }

  wireDropzone('ipaDrop', (files) => handleIpaFile(files[0]));
  wireDropzone('tweakDrop', (files) => handleTweakFiles(files));
  $('ipaInput').addEventListener('change', (e) => { handleIpaFile(e.target.files[0]); e.target.value = ''; });
  $('tweakInput').addEventListener('change', (e) => { handleTweakFiles(e.target.files); e.target.value = ''; });
  $('runtimeInput').addEventListener('change', (e) => { handleRuntimeFile(e.target.files[0]); e.target.value = ''; });

  $('btnClearIpa').addEventListener('click', () => {
    state.ipaName = null;
    state.ipaBytes = null;
    state.ipaMeta = null;
    $('resultCard').hidden = true;
    $('progressWrap').hidden = true;
    showError('');
    renderAll();
  });

  document.querySelectorAll('input[name="runtimeMode"]').forEach((r) => {
    r.addEventListener('change', () => { state.runtimeMode = r.value; renderAll(); });
  });
  document.querySelectorAll('input[name="pathMode"]').forEach((r) => {
    r.addEventListener('change', () => { state.pathMode = r.value; renderAll(); });
  });
  document.querySelectorAll('input[name="targetDir"]').forEach((r) => {
    r.addEventListener('change', () => { state.targetDir = r.value; renderAll(); });
  });

  $('optWeakLoad').addEventListener('change', (e) => { state.weakLoad = e.target.checked; renderAll(); });
  $('optStripSig').addEventListener('change', (e) => { state.stripCodeSignature = e.target.checked; renderAll(); });
  $('plistDisplayName').addEventListener('input', (e) => { state.plistOverrides.displayName = e.target.value; });
  $('plistBundleId').addEventListener('input', (e) => { state.plistOverrides.bundleId = e.target.value; });
  $('optFileSharing').addEventListener('change', (e) => { state.plistOverrides.enableFileSharing = e.target.checked; });
  $('optRemoveDevices').addEventListener('change', (e) => { state.plistOverrides.removeSupportedDevices = e.target.checked; });

  $('btnSampleRuntime').addEventListener('click', async () => {
    if (!state.sampleRuntime) return;
    state.runtimeCache.ellekit = state.sampleRuntime;
    addLog('Đã nạp stub ElleKit mẫu (chỉ để thử Diff & đóng gói, không dùng cho app thật).', 'ok');
    renderAll();
  });

  $('btnClearRuntime').addEventListener('click', async () => {
    if (state.runtimeMode === 'none') return;
    const kind = state.runtimeMode;
    state.runtimeCache[kind] = null;
    try { await deleteRuntime(kind); } catch {}
    addLog(`Đã xóa cache runtime ${kind}.`);
    renderAll();
  });

  $('btnSample').addEventListener('click', async () => {
    showError('');
    try {
      const sample = await callWorker('build-sample', {});
      state.ipaName = sample.ipaName;
      state.ipaBytes = sample.ipaBytes;
      state.ipaMeta = sample.ipaMeta;
      state.tweaks = sample.tweaks;
      state.sampleRuntime = sample.sampleRuntime;
      addLog('Đã nạp IPA mẫu (DemoApp.ipa) và SampleTweak.dylib phụ thuộc CydiaSubstrate.', 'ok');
      renderAll();
    } catch (err) {
      showError(err.message);
      addLog(err.message, 'err');
    }
  });

  $('btnInject').addEventListener('click', async () => {
    if (state.busy || !state.ipaBytes) return;
    showError('');
    state.busy = true;
    $('resultCard').hidden = true;
    $('progressWrap').hidden = false;
    $('progressFill').style.width = '5%';
    $('progressBar').setAttribute('aria-valuenow', '5');
    $('progressText').textContent = 'Đang khởi chạy Web Worker...';
    renderAll();

    try {
      // Do NOT transfer ipaBytes so user can change options and re-export without re-uploading
      const res = await callWorker(
        'inject-ipa',
        {
          ipaBytes: state.ipaBytes,
          ipaMeta: state.ipaMeta,
          tweaks: state.tweaks,
          runtimeMode: state.runtimeMode,
          runtimeBundle: activeRuntimeBundle(),
          pathMode: state.pathMode,
          targetDir: state.targetDir,
          weakLoad: state.weakLoad,
          stripCodeSignature: state.stripCodeSignature,
          plistOverrides: state.plistOverrides,
        },
        (stage, percent, message) => {
          $('progressFill').style.width = `${percent}%`;
          $('progressBar').setAttribute('aria-valuenow', String(percent));
          $('progressText').textContent = `[Bước ${stage}/4] ${message}`;
          addLog(message);
        }
      );

      if (state.downloadUrl) URL.revokeObjectURL(state.downloadUrl);
      const blob = new Blob([res.outBytes], { type: 'application/octet-stream' });
      state.downloadUrl = URL.createObjectURL(blob);

      const base = (state.ipaName || 'app.ipa').replace(/\.ipa$/i, '');
      const outName = `${base}-injected.ipa`;
      const link = $('downloadLink');
      link.href = state.downloadUrl;
      link.download = outName;
      $('resultTitle').textContent = `Đã xuất ${outName}`;
      $('resultDetail').textContent = `${fmtBytes(res.outBytes.byteLength)} · ${res.injectedCount} dylib${res.runtimeInjected ? ' + runtime' : ''}${res.plistModified ? ' · đã sửa Info.plist' : ''}`;
      $('resultCard').hidden = false;
      addLog(`Hoàn tất xuất ${outName} (${fmtBytes(res.outBytes.byteLength)}).`, 'ok');
    } catch (err) {
      showError(err.message);
      addLog(err.message, 'err');
      $('progressText').textContent = `Lỗi: ${err.message}`;
    } finally {
      state.busy = false;
      renderAll();
    }
  });

  renderAll();
}

init();
