// Từ vựng và động từ do người học tự thêm (lưu trên máy, trong IndexedDB; không đụng vào content/).
// Hàm thuần, không đụng DOM hay IndexedDB. Mục tự thêm có cùng dạng với mục trong content/, kèm:
//   level: 'JSON' (nhóm riêng), user: true, updatedAt (để gộp khi nhập sao lưu).
export const USER_LEVEL = 'JSON';

export const TENSE_IDS = ['present', 'passe_compose', 'imparfait', 'futur_simple', 'futur_proche'];
export const PERSONS = ['je', 'tu', 'il', 'nous', 'vous', 'ils'];

// Loại từ để chọn khi thêm. 'verb' đi vào tab động từ, các loại còn lại đi vào tab từ vựng (pos của từ vựng).
export const POS_OPTIONS = [
  ['n', 'Danh từ'], ['verb', 'Động từ'], ['adj', 'Tính từ'], ['adv', 'Trạng từ'],
  ['num', 'Số từ'], ['expr', 'Cụm từ'], ['interj', 'Thán từ'],
];

const MAX_TEXT = 200;
const VOWEL = /^[aeiouyàâäéèêëîïôöùûüœæ]/i;

export function userSlug(text) {
  return String(text ?? '').normalize('NFD').replace(/[̀-ͯ]/g, '').replace(/œ/g, 'oe').replace(/æ/g, 'ae')
    .toLowerCase().replace(/[^a-z0-9]+/g, '');
}

const clean = (s) => String(s ?? '').normalize('NFC').replace(/\s+/g, ' ').trim();
const isText = (s, max = MAX_TEXT) => typeof s === 'string' && s.trim().length > 0 && s.length <= max;

// Mã duy nhất: user.vocab.<từ> hoặc user.verbs.<động từ>, thêm số nếu trùng với mục khác.
export function makeUserId(kind, base, takenIds, ownId) {
  const stem = `user.${kind}.${userSlug(base) || 'muc'}`;
  const taken = new Set(takenIds);
  if (ownId) taken.delete(ownId);
  if (ownId && ownId.startsWith(stem) && /^\d*$/.test(ownId.slice(stem.length))) return ownId; // sửa mục: giữ nguyên mã
  let id = stem; let n = 2;
  while (taken.has(id)) id = stem + n++;
  return id;
}

const ID_RE = /^user\.(vocab|verbs)\.[a-z0-9]{1,80}$/;

// Trường riêng theo loại từ (đều tùy chọn): danh từ có số nhiều / dạng giống cái; tính từ có 4 dạng và vị trí;
// số từ có chữ số và loại; cụm từ có mức độ trang trọng; mọi loại có thể có ghi chú cách dùng.
export const ADJ_FORMS = ['ms', 'fs', 'mp', 'fp'];
export const ADJ_FORM_LABEL = { ms: 'đực, số ít', fs: 'cái, số ít', mp: 'đực, số nhiều', fp: 'cái, số nhiều' };
export const POSITIONS = { before: 'đứng trước danh từ', after: 'đứng sau danh từ' };
export const NUM_KINDS = { cardinal: 'số đếm', ordinal: 'số thứ tự' };
export const REGISTERS = { formal: 'trang trọng', neutral: 'trung tính', informal: 'thân mật' };
const MAX_NOTE = 200;

// Đọc các trường riêng từ form, trả về { fields, errors }.
export function readExtras(pos, form) {
  const fields = {}, errors = [];
  const f = (v) => clean(v);
  if (pos === 'n') {
    if (f(form.plural)) fields.plural = f(form.plural);
    if (f(form.feminine)) fields.feminine = f(form.feminine);
  }
  if (pos === 'adj') {
    const forms = Object.fromEntries(ADJ_FORMS.map((k) => [k, f(form.forms && form.forms[k])]));
    const filled = ADJ_FORMS.filter((k) => forms[k]);
    if (filled.length === ADJ_FORMS.length) fields.forms = forms;
    else if (filled.length) errors.push('Tính từ: hãy nhập đủ 4 dạng (đực/cái, số ít/số nhiều) hoặc để trống cả 4.');
    if (form.position) { if (POSITIONS[form.position]) fields.position = form.position; else errors.push('Vị trí của tính từ không hợp lệ.'); }
  }
  if (pos === 'num') {
    const d = f(form.digit);
    if (d) { if (/^\d{1,12}$/.test(d)) fields.digit = d; else errors.push('Chữ số chỉ gồm các số 0–9 (ví dụ 5).'); }
    if (form.numKind) { if (NUM_KINDS[form.numKind]) fields.numKind = form.numKind; else errors.push('Loại số từ không hợp lệ.'); }
  }
  if (pos === 'expr') {
    if (form.register) { if (REGISTERS[form.register]) fields.register = form.register; else errors.push('Mức độ trang trọng không hợp lệ.'); }
  }
  if (f(form.note)) { if (f(form.note).length > MAX_NOTE) errors.push(`Ghi chú quá dài (tối đa ${MAX_NOTE} ký tự).`); else fields.note = f(form.note); }
  for (const k of ['plural', 'feminine']) if (fields[k] && fields[k].length > 80) errors.push('Dạng số nhiều / giống cái quá dài (tối đa 80 ký tự).');
  if (fields.forms) for (const k of ADJ_FORMS) if (fields.forms[k].length > 80) errors.push('Dạng của tính từ quá dài (tối đa 80 ký tự).');
  return { fields, errors };
}

// Kiểm tra trường riêng của mục đã lưu; trả về lỗi hoặc null.
function checkExtras(it) {
  const r = readExtras(it.pos, { ...it, numKind: it.numKind, forms: it.forms });
  if (r.errors.length) return r.errors[0];
  const stored = Object.keys(it).filter((k) => ['plural', 'feminine', 'forms', 'position', 'digit', 'numKind', 'register', 'note'].includes(k));
  for (const k of stored) if (!(k in r.fields) && it[k] !== undefined) return 'trường ' + k + ' không hợp lệ cho loại từ này';
  return null;
}

export function pickExtras(it) { return readExtras(it.pos, it).fields; }

// Các dòng thông tin riêng của một từ vựng (dùng cho cả từ có sẵn nếu có trường tương ứng).
export function vocabDetails(v) {
  const out = [];
  if (v.forms) out.push(`Các dạng: ${v.forms.ms} · ${v.forms.fs} · ${v.forms.mp} · ${v.forms.fp}`);
  if (v.position) out.push(`Vị trí: ${POSITIONS[v.position]}`);
  if (v.plural) out.push(`Số nhiều: ${v.plural}`);
  if (v.feminine) out.push(`Giống cái: ${v.feminine}`);
  if (v.digit) out.push(`Chữ số: ${v.digit}` + (v.numKind ? ` (${NUM_KINDS[v.numKind]})` : ''));
  else if (v.numKind) out.push(NUM_KINDS[v.numKind]);
  if (v.register) out.push(`Mức độ: ${REGISTERS[v.register]}`);
  if (v.note) out.push(`Ghi chú: ${v.note}`);
  return out;
}

// Kiểm tra một mục tự thêm đã dựng xong (dùng khi lưu và khi nhập sao lưu). Trả về chuỗi lỗi hoặc null.
export function validateUserItem(it) {
  if (!it || typeof it !== 'object' || Array.isArray(it)) return 'không phải đối tượng';
  if (typeof it.id !== 'string' || !ID_RE.test(it.id)) return 'mã không hợp lệ';
  const kind = it.id.split('.')[1];
  if (it.level !== USER_LEVEL) return 'level phải là ' + USER_LEVEL;
  if (!Number.isFinite(it.updatedAt) || it.updatedAt <= 0) return 'updatedAt không hợp lệ';
  if (!isText(it.vi)) return 'thiếu nghĩa tiếng Việt';
  if (it.example !== undefined && !(it.example && isText(it.example.fr) && isText(it.example.vi))) return 'ví dụ cần cả câu tiếng Pháp và bản dịch';
  if (kind === 'vocab') {
    if (!isText(it.fr, 80)) return 'thiếu từ tiếng Pháp';
    if (!POS_OPTIONS.some(([p]) => p === it.pos && p !== 'verb')) return 'loại từ không hợp lệ';
    if (it.pos === 'n') {
      if (!['le', 'la'].includes(it.article) || !['m', 'f'].includes(it.gender)) return 'danh từ cần mạo từ le/la và giống';
      if ((it.article === 'le') !== (it.gender === 'm')) return 'mạo từ và giống không khớp';
    }
    return checkExtras(it);
  }
  if (!isText(it.inf, 80)) return 'thiếu động từ nguyên mẫu';
  if (!['avoir', 'etre'].includes(it.aux)) return 'trợ động từ phải là avoir hoặc etre';
  if (!isText(it.pp, 80)) return 'thiếu participe passé';
  if (!it.tenses || typeof it.tenses !== 'object') return 'thiếu bảng chia';
  const names = Object.keys(it.tenses);
  if (!names.length) return 'cần ít nhất một thì';
  for (const t of names) {
    if (!TENSE_IDS.includes(t)) return 'thì không hợp lệ: ' + t;
    for (const p of PERSONS) if (!isText(it.tenses[t] && it.tenses[t][p], 80)) return `thì ${t}: thiếu dạng chia của ${p}`;
  }
  if (it.examples !== undefined) {
    for (const [t, ex] of Object.entries(it.examples)) {
      if (!TENSE_IDS.includes(t) || !(ex && isText(ex.fr) && isText(ex.vi))) return 'ví dụ của thì ' + t + ' cần cả câu tiếng Pháp và bản dịch';
    }
  }
  return null;
}

// Chỉ giữ các trường đã biết (dùng khi nhập sao lưu).
export function cleanUserItem(it) {
  const kind = it.id.split('.')[1];
  const base = { id: it.id, level: USER_LEVEL, user: true, vi: clean(it.vi), updatedAt: it.updatedAt };
  if (it.createdAt) base.createdAt = it.createdAt;
  if (it.example) base.example = { fr: clean(it.example.fr), vi: clean(it.example.vi) };
  if (kind === 'vocab') {
    const out = { ...base, fr: clean(it.fr), pos: it.pos };
    if (it.pos === 'n') { out.article = it.article; out.gender = it.gender; if (it.elision) out.elision = true; }
    return { ...out, ...pickExtras(it) };
  }
  const tenses = {};
  for (const t of Object.keys(it.tenses)) tenses[t] = Object.fromEntries(PERSONS.map((p) => [p, clean(it.tenses[t][p])]));
  const out = { ...base, inf: clean(it.inf), aux: it.aux, pp: clean(it.pp), tenses };
  if (it.reflexive) { out.reflexive = true; if (it.sort) out.sort = clean(it.sort); }
  if (it.examples) out.examples = Object.fromEntries(Object.entries(it.examples).map(([t, e]) => [t, { fr: clean(e.fr), vi: clean(e.vi) }]));
  return out;
}

// form: { fr, vi, pos, article, hMute, exampleFr, exampleVi }. Trả về { ok, item } hoặc { ok: false, errors }.
export function buildUserVocab(form, { takenIds = [], ownId = null, now = Date.now(), createdAt = null } = {}) {
  const errors = [];
  const fr = clean(form.fr), vi = clean(form.vi), pos = form.pos;
  if (!fr) errors.push('Hãy nhập từ tiếng Pháp.');
  else if (fr.length > 80) errors.push('Từ tiếng Pháp quá dài (tối đa 80 ký tự).');
  if (!vi) errors.push('Hãy nhập nghĩa tiếng Việt.');
  if (!POS_OPTIONS.some(([p]) => p === pos && p !== 'verb')) errors.push('Hãy chọn loại từ.');
  if (pos === 'n' && !['le', 'la'].includes(form.article)) errors.push('Danh từ cần chọn mạo từ le hoặc la.');
  const efr = clean(form.exampleFr), evi = clean(form.exampleVi);
  if (Boolean(efr) !== Boolean(evi)) errors.push('Ví dụ cần cả câu tiếng Pháp và bản dịch (hoặc để trống cả hai).');
  const extras = readExtras(pos, form);
  errors.push(...extras.errors);
  if (errors.length) return { ok: false, errors };
  const item = { id: makeUserId('vocab', fr, takenIds, ownId), fr, pos, vi, level: USER_LEVEL, user: true, updatedAt: now };
  if (createdAt) item.createdAt = createdAt;
  if (pos === 'n') {
    item.article = form.article; item.gender = form.article === 'le' ? 'm' : 'f';
    if (VOWEL.test(fr) || (/^h/i.test(fr) && form.hMute)) item.elision = true;
  }
  if (efr) item.example = { fr: efr, vi: evi };
  Object.assign(item, extras.fields);
  const bad = validateUserItem(item);
  return bad ? { ok: false, errors: [bad] } : { ok: true, item };
}

const PRONOUN_REFLEXIVE = { je: 'me', tu: 'te', il: 'se', nous: 'nous', vous: 'vous', ils: 'se' };
const elide = (pr, next) => (['me', 'te', 'se'].includes(pr) && VOWEL.test(next || '') || (['me', 'te', 'se'].includes(pr) && /^h/i.test(next || '')) ? pr[0] + "'" : pr + ' ');

export function reflexiveBase(inf) {
  const t = clean(inf);
  if (/^s'/i.test(t)) return t.slice(2);
  if (/^se\s+/i.test(t)) return t.replace(/^se\s+/i, '');
  return null;
}

// Gợi ý futur proche và passé composé từ nguyên mẫu, trợ động từ và participe passé (cả động từ phản thân).
export function suggestCompound(inf, aux, pp) {
  const base = reflexiveBase(inf);
  const verb = base || clean(inf);
  const aller = { je: 'vais', tu: 'vas', il: 'va', nous: 'allons', vous: 'allez', ils: 'vont' };
  const avoir = { je: 'ai', tu: 'as', il: 'a', nous: 'avons', vous: 'avez', ils: 'ont' };
  const etre = { je: 'suis', tu: 'es', il: 'est', nous: 'sommes', vous: 'êtes', ils: 'sont' };
  const futur = {}, passe = {};
  for (const p of PERSONS) {
    if (base) {
      const pr = PRONOUN_REFLEXIVE[p];
      futur[p] = `${aller[p]} ${elide(pr, verb)}${verb}`;
      // passé composé phản thân: me suis / t'es / s'est / nous sommes / vous êtes / se sont (luôn với être)
      const pc = { je: 'me suis', tu: "t'es", il: "s'est", nous: 'nous sommes', vous: 'vous êtes', ils: 'se sont' }[p];
      passe[p] = `${pc} ${clean(pp)}`;
    } else {
      futur[p] = `${aller[p]} ${verb}`;
      passe[p] = `${(aux === 'etre' ? etre : avoir)[p]} ${clean(pp)}`;
    }
  }
  return { futur_proche: futur, passe_compose: passe };
}

// form: { inf, vi, aux, pp, tenses: { tense: { je.. ils } }, examples: { tense: { fr, vi } } }.
// Mỗi thì: điền đủ 6 ngôi hoặc để trống cả thì. Cần ít nhất một thì.
export function buildUserVerb(form, { takenIds = [], ownId = null, now = Date.now(), createdAt = null } = {}) {
  const errors = [];
  const inf = clean(form.inf), vi = clean(form.vi), pp = clean(form.pp);
  if (!inf) errors.push('Hãy nhập động từ nguyên mẫu.');
  else if (inf.length > 80) errors.push('Động từ quá dài (tối đa 80 ký tự).');
  if (!vi) errors.push('Hãy nhập nghĩa tiếng Việt.');
  if (!['avoir', 'etre'].includes(form.aux)) errors.push('Hãy chọn trợ động từ avoir hoặc être.');
  if (!pp) errors.push('Hãy nhập participe passé.');
  const tenses = {}, examples = {};
  for (const t of TENSE_IDS) {
    const row = (form.tenses && form.tenses[t]) || {};
    const filled = PERSONS.filter((p) => clean(row[p]));
    if (filled.length && filled.length < PERSONS.length) errors.push(`Thì ${t}: cần điền đủ 6 ngôi hoặc để trống cả thì.`);
    else if (filled.length) tenses[t] = Object.fromEntries(PERSONS.map((p) => [p, clean(row[p])]));
    const ex = (form.examples && form.examples[t]) || {};
    const efr = clean(ex.fr), evi = clean(ex.vi);
    if (Boolean(efr) !== Boolean(evi)) errors.push(`Ví dụ của thì ${t} cần cả câu tiếng Pháp và bản dịch (hoặc để trống cả hai).`);
    else if (efr) examples[t] = { fr: efr, vi: evi };
  }
  if (!Object.keys(tenses).length && !errors.some((e) => e.startsWith('Thì'))) errors.push('Cần điền bảng chia của ít nhất một thì.');
  if (errors.length) return { ok: false, errors };
  const base = reflexiveBase(inf);
  const item = { id: makeUserId('verbs', base || inf, takenIds, ownId), inf, vi, aux: form.aux, pp, tenses, level: USER_LEVEL, user: true, updatedAt: now };
  if (createdAt) item.createdAt = createdAt;
  if (base) { item.reflexive = true; item.sort = base; }
  if (Object.keys(examples).length) item.examples = examples;
  const bad = validateUserItem(item);
  return bad ? { ok: false, errors: [bad] } : { ok: true, item };
}

// Chuyển mục đã lưu về dạng điền form (để sửa).
export function itemToForm(it) {
  if (it.id.split('.')[1] === 'vocab') {
    return { kind: 'vocab', fr: it.fr, vi: it.vi, pos: it.pos, article: it.article || '', hMute: Boolean(it.elision && /^h/i.test(it.fr)), exampleFr: it.example ? it.example.fr : '', exampleVi: it.example ? it.example.vi : '',
      plural: it.plural || '', feminine: it.feminine || '', forms: it.forms || { ms: '', fs: '', mp: '', fp: '' }, position: it.position || '',
      digit: it.digit || '', numKind: it.numKind || '', register: it.register || '', note: it.note || '' };
  }
  return { kind: 'verb', inf: it.inf, vi: it.vi, aux: it.aux, pp: it.pp, tenses: it.tenses, examples: it.examples || {} };
}
