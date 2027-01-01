// IndexedDB cache for user-supplied CydiaSubstrate / ElleKit runtime bundles
const DB_NAME = 'ipainject_runtimes_v1';
const STORE_NAME = 'runtimes';

function openDb() {
  return new Promise((resolve, reject) => {
    const req = indexedDB.open(DB_NAME, 1);
    req.onupgradeneeded = () => {
      const db = req.result;
      if (!db.objectStoreNames.contains(STORE_NAME)) {
        db.createObjectStore(STORE_NAME, { keyPath: 'key' });
      }
    };
    req.onsuccess = () => resolve(req.result);
    req.onerror = () => reject(req.error || new Error('Không mở được IndexedDB.'));
  });
}

export async function saveRuntime(kind, record) {
  const db = await openDb();
  return new Promise((resolve, reject) => {
    const tx = db.transaction(STORE_NAME, 'readwrite');
    const store = tx.objectStore(STORE_NAME);
    const payload = {
      key: kind,
      kind,
      fileName: record.fileName,
      mainRelPath: record.mainRelPath,
      idDylib: record.idDylib || null,
      files: record.files.map((f) => ({ relPath: f.relPath, data: f.data })),
      size: record.size,
      savedAt: Date.now(),
    };
    store.put(payload);
    tx.oncomplete = () => { db.close(); resolve(payload); };
    tx.onerror = () => { db.close(); reject(tx.error); };
  });
}

export async function loadRuntime(kind) {
  const db = await openDb();
  return new Promise((resolve, reject) => {
    const tx = db.transaction(STORE_NAME, 'readonly');
    const req = tx.objectStore(STORE_NAME).get(kind);
    req.onsuccess = () => { db.close(); resolve(req.result || null); };
    req.onerror = () => { db.close(); reject(req.error); };
  });
}

export async function deleteRuntime(kind) {
  const db = await openDb();
  return new Promise((resolve, reject) => {
    const tx = db.transaction(STORE_NAME, 'readwrite');
    tx.objectStore(STORE_NAME).delete(kind);
    tx.oncomplete = () => { db.close(); resolve(); };
    tx.onerror = () => { db.close(); reject(tx.error); };
  });
}
