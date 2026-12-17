// Tiến độ học: mỗi mục học (itemId) có một bản ghi, lưu NGAY sau mỗi câu trả lời (tự động lưu).
// itemId trỏ tới mã cố định trong content/ (ví dụ "a1.vocab.bonjour"), nên thêm nội dung mới không ảnh hưởng dữ liệu cũ.
import { run, wrap, getAll, get } from './db.js';

export const getProgress = (itemId) => get('progress', itemId);
export const allProgress = () => getAll('progress');

// Ghi một lượt trả lời. Đọc và ghi trong cùng một giao dịch để hai lượt liên tiếp không ghi đè nhau.
export function recordAnswer(itemId, correct) {
  return run('progress', 'readwrite', async (store) => {
    const cur = (await wrap(store.get(itemId))) ||
      { itemId, box: 0, correct: 0, wrong: 0, lastSeen: null, updatedAt: 0 };
    const now = Date.now();
    const rec = {
      ...cur,
      correct: cur.correct + (correct ? 1 : 0),
      wrong: cur.wrong + (correct ? 0 : 1),
      box: correct ? Math.min(5, cur.box + 1) : Math.max(0, cur.box - 1),
      lastSeen: now,
      // Luôn tăng để bản mới nhất thắng khi gộp sao lưu, kể cả khi đồng hồ máy chạy chậm.
      updatedAt: Math.max(now, cur.updatedAt + 1),
    };
    await wrap(store.put(rec));
    return rec;
  });
}
