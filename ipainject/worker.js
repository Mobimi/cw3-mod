// ES Module Web Worker wrapping ipainject/lib/injector.js so UI stays responsive
import {
  inspectIpaBytes,
  inspectTweakFile,
  inspectRuntimeFile,
  buildSampleWorkspace,
  runInjectPipeline,
} from './lib/injector.js';

function collectTransferables(obj, out = new Set()) {
  if (!obj) return out;
  if (obj instanceof Uint8Array) {
    if (obj.buffer && obj.byteOffset === 0 && obj.byteLength === obj.buffer.byteLength) {
      out.add(obj.buffer);
    }
    return out;
  }
  if (Array.isArray(obj)) {
    for (const v of obj) collectTransferables(v, out);
  } else if (typeof obj === 'object') {
    for (const k of Object.keys(obj)) collectTransferables(obj[k], out);
  }
  return out;
}

self.onmessage = async (event) => {
  const { id, type, payload } = event.data || {};
  try {
    if (type === 'inspect-ipa') {
      const meta = inspectIpaBytes(payload.bytes, payload.fileName);
      self.postMessage({ id, ok: true, result: meta });
      return;
    }

    if (type === 'inspect-tweak') {
      const res = await inspectTweakFile(payload.bytes, payload.fileName);
      const transfers = Array.from(collectTransferables(res));
      self.postMessage({ id, ok: true, result: res }, transfers);
      return;
    }

    if (type === 'inspect-runtime') {
      const res = await inspectRuntimeFile(payload.bytes, payload.fileName, payload.kind);
      const transfers = Array.from(collectTransferables(res));
      self.postMessage({ id, ok: true, result: res }, transfers);
      return;
    }

    if (type === 'build-sample') {
      const sample = buildSampleWorkspace();
      const ipaMeta = inspectIpaBytes(sample.ipaBytes, sample.ipaName);
      const tweakRes = await inspectTweakFile(sample.tweakBytes, sample.tweakName);
      const runtimeRes = await inspectRuntimeFile(sample.sampleEllekitBytes, sample.runtimeHintName, 'ellekit');
      const result = {
        ipaName: sample.ipaName,
        ipaBytes: sample.ipaBytes,
        ipaMeta,
        tweaks: tweakRes.tweaks,
        sampleRuntime: runtimeRes,
      };
      const transfers = Array.from(collectTransferables(result));
      self.postMessage({ id, ok: true, result }, transfers);
      return;
    }

    if (type === 'inject-ipa') {
      const res = runInjectPipeline(payload, (stage, percent, message) => {
        self.postMessage({ id, type: 'progress', stage, percent, message });
      });
      const transfers = Array.from(collectTransferables(res.outBytes));
      self.postMessage({ id, ok: true, result: res }, transfers);
      return;
    }

    throw new Error(`Lệnh worker không hợp lệ: ${type}`);
  } catch (err) {
    self.postMessage({
      id,
      ok: false,
      error: err instanceof Error ? err.message : String(err),
    });
  }
};
