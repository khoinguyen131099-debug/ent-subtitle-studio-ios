// Tìm từ vựng trong chế độ danh sách. Hàm thuần, không đụng DOM.
import { normalize, stripAccents } from './grader.js';

const fold = (s) => stripAccents(normalize(s));

// Tìm theo từ tiếng Pháp (có hoặc không mạo từ), nghĩa tiếng Việt hoặc câu ví dụ; không phân biệt hoa thường và dấu.
export function searchVocab(items, query) {
  const q = fold(query);
  if (!q) return items;
  return items.filter((v) => {
    const parts = [v.fr, v.article ? `${v.article} ${v.fr}` : '', v.elision && v.article ? `l'${v.fr}` : '', v.vi, v.example && v.example.fr, v.example && v.example.vi];
    return parts.some((s) => s && fold(s).includes(q));
  });
}

export const POS_VI = { n: 'danh từ', adj: 'tính từ', adv: 'trạng từ', num: 'số từ', expr: 'cụm từ', interj: 'thán từ' };

// Lọc theo loại từ. pos = 'all' hoặc một mã loại từ (n, adj, adv, num, expr, interj).
export const POS_ORDER = ['n', 'adj', 'adv', 'num', 'expr', 'interj'];
export const ALL_POS = 'all';

const cap = (t) => t.charAt(0).toUpperCase() + t.slice(1);

export function filterPos(items, pos) {
  return !pos || pos === ALL_POS ? items : items.filter((v) => v.pos === pos);
}

// Các nút loại từ kèm số từ: loại có sẵn trong dữ liệu (kể cả loại lạ sau này) đều có nút, loại chưa có từ thì count = 0.
export function posGroups(items) {
  const counts = new Map();
  for (const v of items) counts.set(v.pos, (counts.get(v.pos) || 0) + 1);
  const extra = [...counts.keys()].filter((p) => !POS_ORDER.includes(p)).sort();
  return [ALL_POS, ...POS_ORDER, ...extra].map((pos) => ({
    pos, label: pos === ALL_POS ? 'Tất cả' : cap(POS_VI[pos] || pos), count: pos === ALL_POS ? items.length : counts.get(pos) || 0,
  }));
}

// Loại từ đã lưu có còn dùng được không (còn từ trong phạm vi đang xem); nếu không thì về 'all'.
export function usablePos(items, pos) {
  return pos && pos !== ALL_POS && items.some((v) => v.pos === pos) ? pos : ALL_POS;
}
