// Sổ lỗi (Giai đoạn 3, bước 1): lưu câu trả lời sai và câu được nửa điểm để ôn lại ở bước sau.
// Kho IndexedDB `mistakes`, mỗi bản ghi là MỘT câu hỏi + MỘT mức độ: id = "<itemId>|wrong" hoặc "<itemId>|half".
// Lỗi hoàn toàn (wrong) và nửa điểm (half) luôn là hai bản ghi riêng.
import { run, wrap, getAll } from './db.js';

export const SEVERITIES = ['wrong', 'half'];
export const CATEGORIES = ['accent', 'spelling', 'conjugation', 'grammar', 'wrong']; // 'wrong' = sai chưa phân loại được

// Giới hạn độ dài câu trả lời lưu trong sổ lỗi, bằng đúng giới hạn của validateMistake (tính theo đơn vị UTF-16).
export const MAX_GIVEN = 1000;

// Cắt chuỗi tối đa `max` đơn vị UTF-16, không để lại nửa cặp surrogate (emoji, ký tự ngoài BMP bị cắt đôi).
export function clipText(s, max = MAX_GIVEN) {
  const str = String(s);
  if (str.length <= max) return str;
  let cut = max;
  const last = str.charCodeAt(cut - 1);
  if (last >= 0xd800 && last <= 0xdbff) cut--;
  return str.slice(0, cut);
}

export const allMistakes = () => getAll('mistakes');

// Hàm thuần: tạo bản ghi lỗi từ bài tập + kết quả chấm. Trả về null nếu câu đúng hoàn toàn hoặc bỏ trống.
export function buildMistake(ex, res, given, sessionId, now = Date.now()) {
  if (!res || res.status === 'empty' || res.score >= 1) return null;
  const severity = res.score > 0 ? 'half' : 'wrong';
  return {
    id: `${ex.id}|${severity}`, itemId: ex.id, severity,
    category: res.category || 'wrong',
    type: ex.topic || ex.kind || '',
    prompt_vi: ex.prompt_vi || '', text: ex.text || '',
    given: clipText(given), expected: [...ex.answers],
    explain: ex.explain || '', message: res.message || '',
    count: 1, sessionId: sessionId || '', firstAt: now, lastAt: now, updatedAt: now,
  };
}

// Hàm thuần: gộp lỗi mới vào bản ghi cũ (nếu có). Cùng phiên trả lời lại cùng câu: cập nhật, KHÔNG tăng count.
export function applyMistake(cur, next) {
  if (!cur) return next;
  const sameSession = !!next.sessionId && cur.sessionId === next.sessionId;
  return {
    ...next,
    count: cur.count + (sameSession ? 0 : 1),
    firstAt: cur.firstAt,
    updatedAt: Math.max(next.updatedAt, cur.updatedAt + 1),
  };
}

// Ghi lỗi nếu có. Trả về bản ghi đã lưu hoặc null (câu đúng thì không tạo gì).
export async function recordMistake(ex, res, given, sessionId) {
  const m = buildMistake(ex, res, given, sessionId);
  if (!m) return null;
  return run('mistakes', 'readwrite', async (store) => {
    const rec = applyMistake(await wrap(store.get(m.id)), m);
    await wrap(store.put(rec));
    return rec;
  });
}

// Kiểm tra bản ghi lỗi (dùng khi nhập sao lưu). Trả về chuỗi lỗi hoặc null.
export function validateMistake(m, now) {
  if (!m || typeof m !== 'object' || Array.isArray(m)) return 'không phải đối tượng';
  if (typeof m.itemId !== 'string' || !/^[\w.:-]{1,200}$/.test(m.itemId)) return 'itemId không hợp lệ';
  if (!SEVERITIES.includes(m.severity)) return 'severity không hợp lệ';
  if (m.id !== `${m.itemId}|${m.severity}`) return 'id không khớp itemId và severity';
  if (!CATEGORIES.includes(m.category)) return 'category không hợp lệ';
  for (const k of ['type', 'prompt_vi', 'text', 'given', 'explain', 'message', 'sessionId']) {
    if (typeof m[k] !== 'string' || m[k].length > 1000) return `${k} không hợp lệ`;
  }
  if (!Array.isArray(m.expected) || !m.expected.length || m.expected.length > 20 ||
      !m.expected.every((a) => typeof a === 'string' && a.length <= 1000)) return 'expected không hợp lệ';
  if (!Number.isInteger(m.count) || m.count < 1 || m.count > 1e6) return 'count không hợp lệ';
  for (const k of ['firstAt', 'lastAt', 'updatedAt']) if (!(Number.isFinite(m[k]) && m[k] > 0)) return `${k} không hợp lệ`;
  if (m.updatedAt > now + 7 * 86400000) return 'updatedAt ở tương lai quá xa';
  return null;
}

export const cleanMistake = (m) => ({
  id: m.id, itemId: m.itemId, severity: m.severity, category: m.category, type: m.type,
  prompt_vi: m.prompt_vi, text: m.text, given: m.given, expected: m.expected, explain: m.explain,
  message: m.message, count: m.count, sessionId: m.sessionId, firstAt: m.firstAt, lastAt: m.lastAt, updatedAt: m.updatedAt,
});
