// Tìm kiếm chung: từ vựng, động từ, ngữ pháp. Hàm thuần, không đụng DOM.
import { normalize, stripAccents } from './grader.js';
import { searchVocab } from './vocab-filter.js';
import { searchVerbs, TENSE_CATALOG, formTexts } from './verb-filter.js';
import { plainRich } from './rich.js';

const fold = (s) => stripAccents(normalize(s));
export const foldText = fold;

// Vị trí [bắt đầu, kết thúc) của từ khóa trong văn bản gốc, không phân biệt hoa thường và dấu. Gấp từng ký tự để giữ được chỉ số gốc.
export function findMatch(text, query) {
  const q = fold(query);
  if (!q) return null;
  let folded = '';
  const at = []; // at[i] = chỉ số ký tự gốc của ký tự thứ i trong chuỗi đã gấp
  [...String(text)].reduce((pos, ch) => {
    const f = /\s/.test(ch) ? ' ' : fold(ch); // normalize cắt khoảng trắng, nên giữ khoảng trắng riêng
    for (let k = 0; k < f.length; k++) at.push(pos);
    folded += f;
    return pos + ch.length;
  }, 0);
  const i = folded.indexOf(q);
  if (i < 0) return null;
  const start = at[i];
  const last = at[i + q.length - 1];
  const end = last + ([...String(text).slice(last)][0] || ' ').length;
  return [start, end];
}

// Dòng trích quanh chỗ khớp: { text, start, end } với [start, end) là chữ cần tô sáng trong text; null nếu không khớp.
export function excerpt(raw, query, before = 28, after = 56) {
  const text = plainRich(raw);
  const m = findMatch(text, query);
  if (!m) return null;
  const from = Math.max(0, m[0] - before);
  const to = Math.min(text.length, m[1] + after);
  const lead = from > 0 ? '…' : '';
  return { text: lead + text.slice(from, to).trim() + (to < text.length ? '…' : ''), start: lead.length + (m[0] - from), end: lead.length + (m[1] - from) };
}

// Một chủ đề ngữ pháp khớp khi tiêu đề, tên mục, đoạn giải thích, bảng hoặc ví dụ có chứa từ khóa.
// Khớp trong nội dung thì kèm số thứ tự mục (section), tên mục (sectionTitle) và dòng trích (excerpt) để mở đúng chỗ đó.
export function searchGrammar(topics, query) {
  const q = fold(query);
  if (!q) return [];
  const out = [];
  for (const t of topics) {
    if ([t.title_vi, t.title_fr].some((x) => x && fold(x).includes(q))) { out.push({ topic: t, hint: '' }); continue; }
    const sections = t.sections || [];
    for (let i = 0; i < sections.length; i++) {
      const sec = sections[i];
      const table = sec.table ? [...(sec.table.head || []), ...(sec.table.rows || []).flat()] : [];
      const texts = [sec.h, ...(sec.p || []), ...table, ...(sec.examples || []).flatMap((e) => [e.fr, e.vi])];
      const hit = texts.find((x) => x && fold(plainRich(x)).includes(q));
      if (hit) { const ex = excerpt(hit, query); out.push({ topic: t, hint: ex ? ex.text : '', excerpt: ex, section: i, sectionTitle: sec.h || '' }); break; }
    }
  }
  return out;
}

// Chỗ khớp trong bảng chia của một động từ: thì, ngôi và dạng chia (kể cả dạng thay thế). Dạng trùng hẳn từ khóa đứng trước.
const PERSON_VI = { je: 'je', tu: 'tu', il: 'il / elle / on', nous: 'nous', vous: 'vous', ils: 'ils / elles' };
export function verbLocation(v, query) {
  const q = fold(query);
  if (!q) return null;
  const hits = [];
  for (const { id: tense, label } of TENSE_CATALOG) {
    const forms = (v.tenses && v.tenses[tense]) || {};
    for (const [person, form] of Object.entries(forms)) {
      const alts = (v.alt && v.alt[tense] && v.alt[tense][person]) || [];
      for (const f of [form, ...alts]) {
        const text = formTexts(person, f).find((x) => fold(x).includes(q)); // dạng chia, hoặc dạng kèm đại từ ("tu seras")
        if (!text) continue;
        hits.push({ tense, person, form: f, text: text === f ? `${SPOKEN[person] || person} ${f}` : text, tenseLabel: label, personLabel: PERSON_VI[person] || person, exact: formTexts(person, f).some((x) => fold(x) === q) });
        break;
      }
    }
  }
  return hits.find((x) => x.exact) || hits[0] || null;
}

// Tìm trong mọi loại nội dung. Từ khóa rỗng thì không trả gì (khác với màn hình danh sách).
export function searchAll(content, query) {
  if (!fold(query)) return { vocab: [], verbs: [], grammar: [], total: 0 };
  const vocab = searchVocab(content.items({ type: 'vocab' }), query);
  const verbs = searchVerbs(content.items({ type: 'verbs' }), query);
  const grammar = searchGrammar(content.items({ type: 'grammar' }), query);
  return { vocab, verbs, grammar, total: vocab.length + verbs.length + grammar.length };
}

// ---- Gợi ý khi gõ (ô tìm kiếm thả xuống) ----
const SUGGEST_MAX = 10;
const SPOKEN = { je: 'je', tu: 'tu', il: 'il', nous: 'nous', vous: 'vous', ils: 'ils' };
const lineOf = (text, query) => { const m = findMatch(text, query); return m ? { text, start: m[0], end: m[1] } : { text, start: 0, end: 0 }; };
const withArt = (v) => (v.article ? `${v.elision ? "l'" : v.article + ' '}${v.fr}` : v.fr);

// Độ khớp: 0 = trùng hoàn toàn với tên, 1 = bắt đầu bằng từ khóa, 2 = chỉ chứa từ khóa.
function rank(names, q) {
  const f = names.filter(Boolean).map(fold);
  if (f.some((n) => n === q)) return 0;
  if (f.some((n) => n.startsWith(q))) return 1;
  return 2;
}

// Danh sách phẳng, đã xếp thứ tự: mục đứng đầu là nơi nhấn Enter sẽ đến. Mỗi mục có href để chuyển tới;
// động từ và ngữ pháp mở thẳng trang chi tiết rồi cuộn tới đúng thì/ngôi hoặc đúng mục; từ vựng chưa có trang riêng nên mở danh sách và nhấn mạnh từ đó.
export function suggest(content, query, max = SUGGEST_MAX) {
  const q = fold(query);
  if (!q) return [];
  const r = searchAll(content, query);
  const rows = [
    ...r.verbs.map((v) => {
      // Khớp theo tên hoặc nghĩa thì mở đầu trang động từ; khớp theo dạng chia thì mở đúng thì và ngôi đó.
      const byName = [v.inf, v.sort, v.vi].some((x) => x && fold(x).includes(q));
      const loc = byName ? null : verbLocation(v, query);
      return {
        kind: 'verb', id: v.id, title: v.inf, href: '#/verbs/' + v.id, score: rank([v.inf, v.sort, loc && loc.exact ? loc.form : null], q),
        sub: v.vi,
        // dòng chứa chữ đã gõ: thì + ngôi + dạng chia (ví dụ "Tương lai đơn: il fera")
        where: loc ? loc.tenseLabel : '', line: loc ? lineOf(loc.text, query) : null,
        focus: { kind: 'verb', id: v.id, query: v.inf, level: v.level, ...(loc ? { tense: loc.tense, person: loc.person } : {}) },
      };
    }),
    ...r.vocab.map((v) => ({ kind: 'vocab', id: v.id, title: withArt(v),
      // chỉ khớp ở câu ví dụ thì cho thấy câu đó, để biết vì sao từ này hiện ra
      sub: v.vi,
      // câu ví dụ có chứa chữ đã gõ (nếu có) để biết đúng thứ cần tìm
      where: 'Ví dụ', line: v.example ? (excerpt(v.example.fr || '', query) || excerpt(v.example.vi || '', query)) : null, href: '#/flashcards', focus: { kind: 'vocab', id: v.id, query: v.fr, level: v.level }, score: rank([v.fr, withArt(v), v.vi], q) })),
    ...r.grammar.map(({ topic, excerpt: excerpt0, section, sectionTitle }) => ({ kind: 'grammar', id: topic.id, title: topic.title_vi,
      sub: '', where: section == null ? '' : `Mục "${sectionTitle}"`, line: excerpt0, href: '#/grammar/' + topic.id,
      focus: { kind: 'grammar', id: topic.id, ...(section == null ? {} : { section, q: query }) }, score: rank([topic.title_vi, topic.title_fr], q) })),
  ];
  // sort ổn định: cùng độ khớp thì giữ thứ tự động từ, từ vựng, ngữ pháp như đã xếp ở trên
  return rows.map((row, i) => [row, i]).sort((a, b) => a[0].score - b[0].score || a[1] - b[1]).map(([row]) => row).slice(0, max);
}

// Từ vựng được chọn từ gợi ý: nhớ một lần cho màn Thẻ từ vựng đọc (qua sessionStorage), đọc xong thì xóa.
const FOCUS_KEY = 'french-a1-vocab-focus';
export function setVocabFocus(focus) { try { window.sessionStorage.setItem(FOCUS_KEY, JSON.stringify(focus)); } catch { /* bỏ qua */ } }
// Mục chọn từ ô tìm kiếm (từ vựng, động từ, ngữ pháp): màn danh sách tương ứng đọc đúng loại của mình rồi xóa.
export function takeFocus(kind) {
  try {
    const raw = window.sessionStorage.getItem(FOCUS_KEY);
    const f = raw ? JSON.parse(raw) : null;
    if (!f || typeof f.id !== 'string' || (f.kind || 'vocab') !== kind) return null;
    window.sessionStorage.removeItem(FOCUS_KEY);
    return kind === 'grammar' || typeof f.query === 'string' ? f : null;
  } catch { return null; }
}
export const takeVocabFocus = () => takeFocus('vocab');

// Chữ người học tô đen để tra: gộp khoảng trắng, bỏ dấu câu ở hai đầu; bỏ qua nếu rỗng, không có chữ cái hoặc quá dài.
export const SELECTION_MAX = 60;
export function selectionQuery(raw) {
  const t = String(raw || '').replace(/\s+/g, ' ').trim().replace(/^[^\p{L}\p{N}]+|[^\p{L}\p{N}]+$/gu, '');
  return t && t.length <= SELECTION_MAX && /\p{L}/u.test(t) ? t : '';
}
