// Lịch ôn đơn giản (Giai đoạn 3, bước 4), tính từ dữ liệu tiến độ sẵn có, KHÔNG lưu thêm gì.
// Ý nghĩa dữ liệu hiện có (xem progress.js): mỗi lần trả lời, lastSeen = lúc trả lời; box +1 nếu đạt từ 0,5 điểm, -1 nếu sai (0..5).
// Quy tắc: câu đến hạn khi NGÀY hôm nay (theo giờ địa phương) >= ngày lastSeen + INTERVAL_DAYS[box].
export const INTERVAL_DAYS = [0, 1, 3, 7, 14, 30]; // box 0 (vừa sai) ôn lại ngay trong ngày; box 5 sau 30 ngày

// Số thứ tự ngày theo LỊCH ĐỊA PHƯƠNG của máy (không dùng UTC, nên không lệch ngày quanh nửa đêm hay giờ mùa hè).
export function dayNumber(ms) {
  const d = new Date(ms);
  return Math.floor(Date.UTC(d.getFullYear(), d.getMonth(), d.getDate()) / 86400000);
}

export function formatDay(day) {
  const d = new Date(day * 86400000);
  const p = (n) => String(n).padStart(2, '0');
  return `${p(d.getUTCDate())}/${p(d.getUTCMonth() + 1)}`;
}

const clampBox = (b) => (Number.isInteger(b) ? Math.min(5, Math.max(0, b)) : 0);

// Trả về { state: 'new' | 'due' | 'later', dueDay, overdueDays }.
// 'new' = chưa có tiến độ (chưa học, không tính là đến hạn). lastSeen rỗng (dữ liệu lạ) thì coi là đến hạn.
export function classify(rec, now = Date.now()) {
  if (!rec) return { state: 'new', dueDay: null, overdueDays: 0 };
  const today = dayNumber(now);
  const dueDay = rec.lastSeen ? dayNumber(rec.lastSeen) + INTERVAL_DAYS[clampBox(rec.box)] : today;
  return today >= dueDay
    ? { state: 'due', dueDay, overdueDays: today - dueDay }
    : { state: 'later', dueDay, overdueDays: 0 };
}

// Chia các bài tập thành đến hạn (quá hạn lâu nhất trước) / chưa đến hạn (sắp đến sớm nhất trước) / chưa học.
export function reviewStatus(exercises, progressList, now = Date.now()) {
  const byId = new Map(progressList.map((r) => [r.itemId, r]));
  const due = [], later = [];
  let fresh = 0;
  for (const ex of exercises) {
    const rec = byId.get(ex.id);
    const c = classify(rec, now);
    if (c.state === 'new') fresh++;
    else (c.state === 'due' ? due : later).push({ ex, rec, ...c });
  }
  due.sort((a, b) => a.dueDay - b.dueDay);
  later.sort((a, b) => a.dueDay - b.dueDay);
  return { due, later, fresh };
}

// Thống kê hôm nay từ progress có sẵn: mỗi mục học chỉ có một lastSeen (lần trả lời gần nhất), nên đây là
// SỐ MỤC KHÁC NHAU đã được trả lời trong ngày địa phương, không phải tổng số lượt trả lời.
// exerciseIds: tập mã câu luyện tập; mã còn lại trong progress là thẻ từ vựng.
export function todayStats(progressList, exerciseIds, now = Date.now()) {
  const today = dayNumber(now);
  let exercises = 0, cards = 0;
  for (const r of progressList) {
    if (!r.lastSeen || dayNumber(r.lastSeen) !== today) continue;
    if (exerciseIds.has(r.itemId)) exercises++; else cards++;
  }
  return { exercises, cards, total: exercises + cards };
}
