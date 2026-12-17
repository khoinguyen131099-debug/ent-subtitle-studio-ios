// Chia từ vựng và động từ theo nhóm trình độ (A1, A2…) để người học chọn nhóm cần học. Hàm thuần, không đụng DOM.

// Các trình độ có sẵn theo lộ trình. Nhóm chưa có mục nào vẫn hiện (báo "sắp có"); khi một từ hoặc động từ
// khai báo level thuộc nhóm đó thì tự được xếp vào, không cần sửa code.
export const LEVELS = ['A1', 'A2', 'B1', 'B2'];
// Nhóm riêng cho từ do người học tự thêm (xem user-content.js); luôn hiện sau B2.
export const USER_LEVEL = 'JSON';

// Các nhóm trình độ kèm số mục (có thể là 0), theo thứ tự lộ trình, rồi nhóm JSON; level lạ ngoài danh sách xếp cuối theo A–Z.
export function levelGroups(items) {
  const count = new Map([...LEVELS, USER_LEVEL].map((l) => [l, 0]));
  for (const it of items) if (it.level) count.set(it.level, (count.get(it.level) || 0) + 1);
  const order = [...LEVELS, USER_LEVEL];
  const rank = (l) => (order.includes(l) ? order.indexOf(l) : order.length);
  return [...count].map(([level, n]) => ({ level, count: n }))
    .sort((a, b) => rank(a.level) - rank(b.level) || a.level.localeCompare(b.level));
}

// levels: Set hoặc mảng; rỗng/null = không lọc.
export function filterLevels(items, levels) {
  const set = new Set(levels || []);
  return set.size ? items.filter((it) => set.has(it.level)) : items;
}

// Bật/tắt một nhóm; luôn giữ lại ít nhất một nhóm đang chọn.
export function toggleLevel(selected, level) {
  const next = new Set(selected);
  if (next.has(level)) { if (next.size > 1) next.delete(level); } else next.add(level);
  return next;
}

// Nhớ nhóm đã chọn riêng cho từng loại ('vocab', 'verbs'). Lưu kèm các nhóm đã có lúc chọn (known):
// nhóm mới xuất hiện sau đó (ví dụ JSON khi vừa thêm từ đầu tiên) được chọn sẵn để người học thấy ngay.
const key = (kind) => 'french-a1-level-' + kind;

export function loadLevels(storage, kind, available) {
  try {
    const raw = JSON.parse(storage.getItem(key(kind)));
    const saved = Array.isArray(raw) ? raw : raw && Array.isArray(raw.levels) ? raw.levels : null;
    if (!saved) return null;
    // Bản lưu cũ chỉ có danh sách đã chọn: coi mọi nhóm trừ JSON là đã biết lúc đó.
    const known = raw && Array.isArray(raw.known) ? raw.known : available.filter((l) => l !== USER_LEVEL);
    const ok = [...saved.filter((l) => available.includes(l)), ...available.filter((l) => !known.includes(l))];
    return ok.length ? [...new Set(ok)] : null;
  } catch { return null; }
}

export function saveLevels(storage, kind, levels, available = []) {
  try { storage.setItem(key(kind), JSON.stringify({ levels: [...levels], known: [...available] })); return true; } catch { return false; }
}
