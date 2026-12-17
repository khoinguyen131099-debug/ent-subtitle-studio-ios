// Nhập từ vựng và động từ từ file JSON do người học tự soạn (có thể chọn nhiều file một lúc).
// Hàm thuần, không đụng DOM hay IndexedDB. Mỗi mục đi qua cùng bộ kiểm tra như khi thêm bằng tay và vào nhóm JSON.
//   Trường riêng theo loại từ (tùy chọn): plural, feminine (danh từ); forms {ms,fs,mp,fp}, position before|after (tính từ);
//   digit, numKind cardinal|ordinal (số từ); register formal|neutral|informal (cụm từ); note (mọi loại).
//   Dạng file: { "words": [ {fr, vi, pos, article?, example?} ], "verbs": [ {inf, vi, aux, pp, tenses, examples?} ] }
//   hoặc một mảng các mục (mục có "inf" là động từ, còn lại là từ vựng).
import { buildUserVocab, buildUserVerb } from './user-content.js';

export const MAX_FILE_BYTES = 2 * 1024 * 1024;
export const MAX_ITEMS_PER_FILE = 2000;

export const WORD_FILE_TEMPLATE = {
  words: [
    { fr: 'bonbon', vi: 'kẹo', pos: 'n', article: 'le', example: { fr: 'Le bonbon est bon.', vi: 'Cái kẹo ngon.' } },
    { fr: 'beau', vi: 'đẹp', pos: 'adj', forms: { ms: 'beau', fs: 'belle', mp: 'beaux', fp: 'belles' }, position: 'before', note: 'bel trước nguyên âm: un bel homme' },
    { fr: 'cinq', vi: 'năm', pos: 'num', digit: '5', numKind: 'cardinal' },
    { fr: 'à bientôt', vi: 'hẹn gặp lại', pos: 'expr', register: 'neutral' },
  ],
  verbs: [
    {
      inf: 'rêver', vi: 'mơ', aux: 'avoir', pp: 'rêvé',
      tenses: { present: { je: 'rêve', tu: 'rêves', il: 'rêve', nous: 'rêvons', vous: 'rêvez', ils: 'rêvent' } },
      examples: { present: { fr: 'Je rêve de Paris.', vi: 'Tôi mơ về Paris.' } },
    },
  ],
};

const norm = (s) => String(s ?? '').normalize('NFC').replace(/\s+/g, ' ').trim().toLowerCase();

// Khóa nhận ra "cùng một từ": nhập lại file thì cập nhật chứ không tạo bản trùng.
export function itemKey(it) {
  return it.id.startsWith('user.verbs.') ? 'verb|' + norm(it.inf) : `vocab|${it.pos}|${norm(it.fr)}`;
}

function toVocabForm(w) {
  const ex = w.example && typeof w.example === 'object' ? w.example : {};
  return {
    fr: w.fr, vi: w.vi, pos: w.pos || (w.article ? 'n' : undefined), article: w.article || '',
    hMute: Boolean(w.hMute || w.elision), exampleFr: ex.fr ?? w.exampleFr, exampleVi: ex.vi ?? w.exampleVi,
    plural: w.plural, feminine: w.feminine, forms: w.forms && typeof w.forms === 'object' ? w.forms : undefined,
    position: w.position, digit: w.digit === undefined ? undefined : String(w.digit), numKind: w.numKind, register: w.register, note: w.note,
  };
}

// existing: các mục tự thêm hiện có. Trả về { items (cần lưu), added, updated, errors: [{ where, message }], fatal }.
export function parseWordFile(text, existing = [], { now = Date.now() } = {}) {
  const fail = (message) => ({ items: [], added: 0, updated: 0, errors: [], fatal: message });
  if (typeof text !== 'string' || !text.trim()) return fail('File trống.');
  if (text.length > MAX_FILE_BYTES) return fail('File quá lớn (tối đa 2 MB).');
  let data;
  try { data = JSON.parse(text); } catch { return fail('Không phải JSON hợp lệ (có thể thiếu dấu phẩy, dấu ngoặc hoặc dấu nháy).'); }
  let words, verbs;
  if (Array.isArray(data)) {
    words = data.filter((x) => !(x && typeof x === 'object' && 'inf' in x));
    verbs = data.filter((x) => x && typeof x === 'object' && 'inf' in x);
  } else if (data && typeof data === 'object') {
    words = data.words === undefined ? [] : data.words;
    verbs = data.verbs === undefined ? [] : data.verbs;
    if (!Array.isArray(words) || !Array.isArray(verbs)) return fail('"words" và "verbs" phải là danh sách.');
  } else return fail('Nội dung phải là một đối tượng có "words" / "verbs", hoặc một danh sách.');
  if (words.length + verbs.length === 0) return fail('File không có từ nào (cần "words" hoặc "verbs").');
  if (words.length + verbs.length > MAX_ITEMS_PER_FILE) return fail(`Quá nhiều mục (tối đa ${MAX_ITEMS_PER_FILE} mỗi file).`);

  const byKey = new Map(existing.map((it) => [itemKey(it), it]));
  const taken = new Set(existing.map((it) => it.id));
  const out = new Map(); // id -> mục (cùng từ xuất hiện hai lần trong file thì bản sau thắng)
  const errors = [];
  let added = 0, updated = 0;

  const handle = (raw, label, build) => {
    if (!raw || typeof raw !== 'object' || Array.isArray(raw)) { errors.push({ where: label, message: 'không phải đối tượng' }); return; }
    // Dựng thử để lấy khóa, rồi tìm mục cũ cùng từ để giữ mã và ngày tạo.
    const probe = build(raw, {});
    if (!probe.ok) { errors.push({ where: label + (raw.fr || raw.inf ? ` "${raw.fr || raw.inf}"` : ''), message: probe.errors[0] }); return; }
    const old = byKey.get(itemKey(probe.item));
    const r = build(raw, { takenIds: [...taken], ownId: old ? old.id : null, now, createdAt: old ? old.createdAt : null });
    if (!r.ok) { errors.push({ where: label, message: r.errors[0] }); return; }
    r.item.createdAt = r.item.createdAt || now;
    if (!out.has(r.item.id)) old ? updated++ : added++;
    out.set(r.item.id, r.item);
    taken.add(r.item.id); byKey.set(itemKey(r.item), r.item);
  };
  words.forEach((w, i) => handle(w, `Từ #${i + 1}`, (raw, o) => buildUserVocab(toVocabForm(raw), o)));
  verbs.forEach((v, i) => handle(v, `Động từ #${i + 1}`, (raw, o) => buildUserVerb(raw, o)));
  return { items: [...out.values()], added, updated, errors, fatal: null };
}

// ---- Xuất toàn bộ từ vựng và động từ ra đúng dạng file nhập ({ words, verbs }) ----
const pick = (src, keys) => Object.fromEntries(keys.filter((k) => src[k] !== undefined && src[k] !== '').map((k) => [k, src[k]]));

export function wordToFileItem(v) {
  const out = { fr: v.fr, vi: v.vi, pos: v.pos };
  if (v.article) out.article = v.article;
  if (v.elision && /^h/i.test(v.fr)) out.hMute = true; // chỉ h câm mới cần ghi; elision do nguyên âm tự suy ra
  Object.assign(out, pick(v, ['plural', 'feminine', 'forms', 'position', 'digit', 'numKind', 'register', 'note']));
  if (v.example) out.example = { fr: v.example.fr, vi: v.example.vi };
  return out;
}

export function verbToFileItem(v) {
  const out = { inf: v.inf, vi: v.vi, aux: v.aux, pp: v.pp, tenses: v.tenses };
  if (v.examples) out.examples = v.examples;
  return out;
}

// vocab, verbs: danh sách mục (có sẵn và/hoặc tự thêm). Trả về văn bản JSON, có thể nhập lại bằng parseWordFile.
export function buildWordFileText(vocab, verbs) {
  return JSON.stringify({ words: vocab.map(wordToFileItem), verbs: verbs.map(verbToFileItem) }, null, 2);
}
