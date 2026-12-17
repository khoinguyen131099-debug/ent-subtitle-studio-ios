// Lưu cài đặt Hỏi AI (nhà cung cấp, API key, mô hình) trên máy, trong kho "meta" của IndexedDB.
// Kho "meta" không nằm trong bản sao lưu, nên API key không bị xuất ra file.
import { getMeta, setMeta } from './db.js';
import { applySaved, savedFields } from './ai-chat.js';

const KEY = 'ai-settings';
export async function loadAiSettings(a) {
  try { applySaved(a, await getMeta(KEY)); } catch { /* chưa có IndexedDB: dùng tạm trong phiên */ }
  return a;
}
export async function saveAiSettings(a) {
  try { await setMeta(KEY, savedFields(a)); return true; } catch { return false; }
}

// Nhớ trên máy các tổ hợp (key, mô hình) đã hết hạn mức THEO NGÀY, để mở lại app vẫn không thử lại cho tới khi Google làm mới hạn mức.
// Chỉ lưu mã băm một chiều rút gọn của key (không lưu key), tên mô hình và giờ hết hạn. Nằm trong kho "meta", không vào bản sao lưu.
const HET = 'ai-het';
export const hetStore = {
  async load() {
    try { const o = (await getMeta(HET)) || {}, n = Date.now(); Object.keys(o).forEach((k) => { if (!(o[k] > n)) delete o[k]; }); return o; } catch { return {}; }
  },
  async save(o) { await setMeta(HET, o); },
  async clear() { try { await setMeta(HET, {}); } catch { /* bỏ qua */ } },
};
