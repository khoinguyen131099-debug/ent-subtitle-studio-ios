// Nội dung học (từ vựng, ngữ pháp...) nằm trong content/ dưới dạng JSON chỉ đọc.
// content/manifest.json liệt kê các gói; mỗi gói có cấp độ (A1, A2, sau này B1, B2) và loại.
// Mỗi mục có thể có "level" riêng; không có thì dùng level của gói (manifest).
// Mỗi mục có "id" cố định và không bao giờ đổi, vì tiến độ cá nhân tham chiếu tới id này.
import { sortAlpha } from './alpha.js';

// Trường dùng để xếp A–Z cho từng loại nội dung (từ vựng theo từ, động từ theo nguyên mẫu).
// Động từ có thể khai báo `sort` riêng (s'appeler xếp theo "appeler" để nằm cạnh các từ bắt đầu bằng a).
export const ALPHA_KEY = { vocab: 'fr', verbs: (v) => v.sort || v.inf };

async function getJson(path) {
  const res = await fetch(path);
  if (!res.ok) throw new Error('Không tải được ' + path + ' (' + res.status + ')');
  return res.json();
}

export async function loadContent() {
  const manifest = await getJson('content/manifest.json');
  const packs = [];
  const seen = new Set();
  for (const meta of manifest.packs) {
    const data = await getJson('content/' + meta.file);
    const items = Array.isArray(data.items) ? data.items : [];
    for (const it of items) {
      if (!it.id || seen.has(it.id)) throw new Error('Mã nội dung trống hoặc trùng: ' + (it.id || '(trống)') + ' trong ' + meta.file);
      seen.add(it.id);
    }
    const full = items.map((it) => ({ ...it, level: it.level || meta.level }));
    packs.push({ ...meta, items: ALPHA_KEY[meta.type] ? sortAlpha(full, ALPHA_KEY[meta.type]) : full });
  }
  const base = packs.slice();
  const content = {
    version: manifest.contentVersion,
    packs,
    // Mục người học tự thêm (nhóm level JSON): gộp vào cùng loại, xếp A–Z chung với mục có sẵn.
    setUserItems(userItems = []) {
      content.packs = [...base, ...['vocab', 'verbs'].map((type) => {
        const items = userItems.filter((it) => it.id.startsWith('user.' + type + '.'));
        return { id: 'user-' + type, level: 'JSON', type, file: null, items: sortAlpha(items, ALPHA_KEY[type]) };
      }).filter((p) => p.items.length)];
    },
    items(filter = {}) {
      const list = content.packs
        .filter((p) => (!filter.level || p.level === filter.level) && (!filter.type || p.type === filter.type))
        .flatMap((p) => p.items);
      // Nhiều gói cùng loại (A1, A2…) được gộp rồi xếp lại A–Z chung.
      return filter.type && ALPHA_KEY[filter.type] ? sortAlpha(list, ALPHA_KEY[filter.type]) : list;
    },
  };
  return content;
}
