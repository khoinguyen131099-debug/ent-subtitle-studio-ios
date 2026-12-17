// Lớp truy cập IndexedDB cho DỮ LIỆU CÁ NHÂN (tiến độ, cài đặt, bản chụp trước khi nhập).
// Nội dung học nằm riêng trong thư mục content/ và không bao giờ được ghi vào đây.
const DB_NAME = 'french-a1-user';
const DB_VERSION = 3;
// Các kho: progress (mỗi mục học một bản ghi), meta (khóa/giá trị), snapshots (bản chụp để hoàn tác nhập),
// mistakes (sổ lỗi: câu sai và câu nửa điểm; thêm ở phiên bản 2, không đụng dữ liệu cũ),
// useritems (từ vựng và động từ người học tự thêm; thêm ở phiên bản 3, không đụng dữ liệu cũ).
export const STORES = ['progress', 'meta', 'snapshots', 'mistakes', 'useritems'];

let dbPromise = null;

export function openDb() {
  if (!dbPromise) {
    dbPromise = new Promise((resolve, reject) => {
      if (!('indexedDB' in globalThis)) { reject(new Error('Trình duyệt không hỗ trợ IndexedDB')); return; }
      const req = indexedDB.open(DB_NAME, DB_VERSION);
      req.onupgradeneeded = () => {
        const db = req.result;
        if (!db.objectStoreNames.contains('progress')) db.createObjectStore('progress', { keyPath: 'itemId' });
        if (!db.objectStoreNames.contains('meta')) db.createObjectStore('meta', { keyPath: 'key' });
        if (!db.objectStoreNames.contains('snapshots')) db.createObjectStore('snapshots', { keyPath: 'ts' });
        if (!db.objectStoreNames.contains('mistakes')) db.createObjectStore('mistakes', { keyPath: 'id' });
        if (!db.objectStoreNames.contains('useritems')) db.createObjectStore('useritems', { keyPath: 'id' });
      };
      req.onsuccess = () => {
        const db = req.result;
        db.onversionchange = () => { db.close(); dbPromise = null; };
        resolve(db);
      };
      req.onerror = () => reject(req.error);
      req.onblocked = () => reject(new Error('Kết nối dữ liệu bị chặn bởi tab khác'));
    });
    dbPromise.catch(() => { dbPromise = null; });
  }
  return dbPromise;
}

export function wrap(request) {
  return new Promise((resolve, reject) => {
    request.onsuccess = () => resolve(request.result);
    request.onerror = () => reject(request.error);
  });
}

// Chạy fn trong MỘT giao dịch. Nếu fn lỗi, toàn bộ giao dịch bị hủy (không ghi một nửa).
// Trong fn chỉ được await các request của IndexedDB.
export async function run(storeNames, mode, fn) {
  const db = await openDb();
  const names = [].concat(storeNames);
  const tx = db.transaction(names, mode);
  const done = new Promise((resolve, reject) => {
    tx.oncomplete = () => resolve();
    tx.onerror = () => reject(tx.error);
    tx.onabort = () => reject(tx.error || new Error('Giao dịch bị hủy'));
  });
  done.catch(() => {});
  let out;
  try {
    out = await fn(...names.map((n) => tx.objectStore(n)));
  } catch (err) {
    try { tx.abort(); } catch { /* đã kết thúc */ }
    throw err;
  }
  await done;
  return out;
}

export const get = (store, key) => run(store, 'readonly', (s) => wrap(s.get(key)));
export const getAll = (store) => run(store, 'readonly', (s) => wrap(s.getAll()));
export const put = (store, value) => run(store, 'readwrite', (s) => wrap(s.put(value)));
export const del = (store, key) => run(store, 'readwrite', (s) => wrap(s.delete(key)));

export async function getMeta(key, fallback = null) {
  const row = await get('meta', key);
  return row ? row.value : fallback;
}
export const setMeta = (key, value) => put('meta', { key, value });

// Mã thiết bị: dùng để biết bản sao lưu đến từ máy nào.
export async function getDeviceId() {
  let id = await getMeta('deviceId');
  if (!id) {
    id = (globalThis.crypto && crypto.randomUUID) ? crypto.randomUUID() : 'dev-' + Math.random().toString(36).slice(2) + Date.now().toString(36);
    await setMeta('deviceId', id);
  }
  return id;
}
