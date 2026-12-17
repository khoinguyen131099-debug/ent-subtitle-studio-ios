import { h } from '../ui/dom.js';
import { rich } from '../ui/rich.js';
import { askAiBox } from './ask-ai.js';
import { grammarPrompt, morePracticePrompt } from '../core/ask-ai.js';
import { sentenceExercises } from '../core/exercises.js';
import { startSession } from './practice.js';
import { shuffle } from './flashcards.js';
import { takeFocus, setVocabFocus, foldText, searchGrammar } from '../core/search.js';
import { grammarLessons, lessonFilters, filterByLesson, sortTopicsByLesson, ALL_LESSONS } from '../core/grammar-lessons.js';

// Nhớ Leçon đang lọc để quay lại từ một chủ đề vẫn thấy danh sách như cũ.
const memo = { sel: [], desc: false, q: '' }; // sel: các Leçon đang chọn (rỗng = tất cả); desc: xếp từ lớn đến bé
const tagList = (ls, link) => ls.length ? h('span', { class: 'lesson-tags', 'data-testid': 'lesson-tags' }, ls.map((l) =>
  link ? h('a', { class: 'lesson-tag', href: '#/lessons/' + l.id, 'data-testid': 'lesson-tag' }, l.tag) : h('span', { class: 'lesson-tag', 'data-testid': 'lesson-tag' }, l.tag))) : null;

const SESSION_SIZE = 10;

export function renderSection(s, i, focus) {
  return h('section', { class: 'card' + (focus && focus.section === i ? ' vitem-focus' : ''), 'data-section': i },
    h('h2', {}, s.h),
    (s.p || []).map((t) => h('p', {}, rich(t))),
    s.table && h('div', { class: 'table-wrap' }, h('table', {},
      h('thead', {}, h('tr', {}, s.table.head.map((c) => h('th', {}, rich(c))))),
      h('tbody', {}, s.table.rows.map((r) => h('tr', {}, r.map((c) => h('td', {}, rich(c)))))))),
    s.examples && h('ul', { class: 'examples' }, s.examples.map((e) =>
      h('li', {}, h('strong', {}, e.fr), h('br'), h('span', { class: 'muted' }, rich(e.vi))))));
}

// Dòng nhỏ nhất (đoạn, ô bảng, ví dụ) trong một mục chứa chữ đã tìm; q đã gấp bỏ dấu.
export function findHitLine(sec, q) {
  return [...sec.querySelectorAll('li, td, th, p, h2')].find((el) => foldText(el.textContent).includes(q) && ![...el.children].some((c) => /^(LI|TD|TH|P)$/.test(c.tagName) && foldText(c.textContent).includes(q)));
}

// Mục Luyện tập của một chủ đề: ví dụ mẫu có đáp án và bài tập riêng của chủ đề (exercises.json, trường "grammar").
function practiceSection(root, state, topic) {
  const own = state.content.items({ type: 'exercises' }).filter((e) => e.grammar === topic.id);
  const demos = own.filter((e) => e.demo);
  const pool = sentenceExercises(own);
  if (!own.length) return null;
  const start = () => {
    const go = () => startSession(root, {
      queue: shuffle(pool).slice(0, SESSION_SIZE), title: topic.title_vi,
      back: { href: '#/grammar/' + topic.id, label: '← ' + topic.title_vi, summary: 'Về chủ đề ' + topic.title_vi, onClick: () => renderGrammar(root, state, [topic.id]) }, // đang ở đúng địa chỉ này nên phải vẽ lại trực tiếp
      again: go,
    });
    go();
  };
  return h('section', { class: 'card', 'data-testid': 'grammar-practice' },
    h('h2', {}, 'Luyện tập'),
    demos.length > 0 && h('div', {},
      h('h3', {}, 'Ví dụ mẫu'),
      h('p', { class: 'muted' }, 'Xem cách làm trước khi tự làm bài.'),
      h('ol', { class: 'demos' }, demos.map((d) => h('li', { 'data-testid': 'grammar-demo' },
        h('p', {}, d.prompt_vi),
        h('p', {}, 'Đáp án: ', h('strong', {}, d.answers[0])),
        h('p', { class: 'muted' }, rich(d.explain)))))),
    h('h3', {}, 'Bài tập'),
    h('p', { class: 'muted' }, `${pool.length} câu cho chủ đề này. Mỗi lượt làm tối đa ${SESSION_SIZE} câu, có chấm điểm và giải thích.`),
    h('div', { class: 'row' }, h('button', { class: 'primary', type: 'button', 'data-testid': 'grammar-start', onclick: start }, `Làm bài tập (${pool.length} câu)`)));
}

export function renderGrammar(root, state, params) {
  const focus = takeFocus('grammar'); // chủ đề chọn từ ô tìm kiếm chung: mở danh sách, nhấn mạnh và cuộn tới ô đó
  const topics = state.content ? state.content.items({ type: 'grammar' }) : [];
  const topic = params[0] && topics.find((t) => t.id === params[0]);

  const lessonMap = grammarLessons(state.content ? state.content.items({ type: 'lessons' }) : []);

  if (!topic) {
    const filters = lessonFilters(topics, lessonMap);
    memo.sel = memo.sel.filter((id) => filters.some((f) => f.id === id));
    if (focus) { memo.sel = []; memo.q = ''; } // chọn từ ô tìm kiếm chung thì luôn hiện đủ để thấy mục đó
    const grid = h('div', { class: 'grid' });
    const kw = h('input', { type: 'search', class: 'answer-input', placeholder: 'Tìm chủ đề ngữ pháp theo từ khóa (ví dụ: passé composé, du, chez)', 'aria-label': 'Tìm chủ đề ngữ pháp', 'data-testid': 'grammar-search', autocomplete: 'off', value: memo.q });
    kw.addEventListener('input', () => { memo.q = kw.value; draw(); });
    const toggle = h('button', { type: 'button', class: 'chip', 'aria-expanded': 'false', 'aria-controls': 'lesson-filter-list', 'data-testid': 'lesson-filter-toggle' });
    const clear = h('button', { type: 'button', class: 'chip', 'data-testid': 'lesson-filter-clear', onclick: () => { memo.sel = []; draw(); } }, 'Bỏ lọc');
    const sortBtn = h('button', { type: 'button', 'data-testid': 'lesson-sort', style: 'flex:none;white-space:nowrap;opacity:0.5;font-size:0.85em;padding:4px 6px;min-height:0;background:none;border:0;box-shadow:none;color:inherit;cursor:pointer', onclick: () => { memo.desc = !memo.desc; draw(); } }, 'A⇅Z');
    const chips = h('div', { class: 'chips', id: 'lesson-filter-list', role: 'group', 'aria-label': 'Chọn Leçon (chọn được nhiều)', 'data-testid': 'grammar-lesson-filter' });
    const count = h('p', { class: 'muted', 'aria-live': 'polite', 'data-testid': 'grammar-count' });
    let q = '';
    const find = h('input', { type: 'search', class: 'answer-input', placeholder: 'Tìm Leçon (gõ số, ví dụ 10)', 'aria-label': 'Tìm Leçon', 'data-testid': 'lesson-filter-search', autocomplete: 'off' });
    find.addEventListener('input', () => { q = find.value; drawChips(); });
    const none = h('p', { class: 'muted', 'data-testid': 'lesson-filter-nomatch' }, 'Không có Leçon nào khớp.');
    let open = false; // danh sách Leçon thu gọn sẵn; bấm "Leçon" để mở, chọn xong vẫn mở để chọn tiếp
    toggle.addEventListener('click', () => { open = !open; draw(); });
    const drawChips = () => {
      const fq = foldText(q.trim());
      let list = filters.filter((f) => f.id !== ALL_LESSONS && (!fq || foldText(f.label).includes(fq)));
      if (memo.desc) { const numbered = list.filter((f) => f.id !== 'none').reverse(); list = [...numbered, ...list.filter((f) => f.id === 'none')]; }
      chips.replaceChildren(...list.map((f) => { const on = memo.sel.includes(f.id); return h('button', {
        type: 'button', class: 'chip' + (on ? ' on' : ''), 'aria-pressed': String(on), 'data-lesson': f.id,
        onclick: () => { memo.sel = on ? memo.sel.filter((x) => x !== f.id) : [...memo.sel, f.id]; draw(); }, // không đóng danh sách, chọn được nhiều Leçon
      }, `${f.label} · ${f.count}`); }), ...(list.length ? [] : [none]));
    };
    const draw = () => {
      const on = memo.sel.length > 0;
      const labels = memo.sel.map((id) => (filters.find((f) => f.id === id) || {}).label).filter(Boolean).map((l) => l.replace(/^Leçon\s+/, ''));
      toggle.textContent = (on ? `Leçon: ${labels.join(', ')}` : 'Leçon') + (open ? ' ▴' : ' ▾');
      toggle.classList.toggle('on', on);
      toggle.setAttribute('aria-expanded', String(open));
      clear.hidden = !on;
      chips.hidden = !open;
      find.hidden = !open;
      sortBtn.hidden = !open;
      sortBtn.style.opacity = memo.desc ? '0.85' : '0.5'; // mờ, kín đáo; đậm hơn chút khi đang xếp lớn → bé
      sortBtn.setAttribute('aria-pressed', String(memo.desc));
      const sortLabel = memo.desc ? 'Đang xếp Leçon từ lớn đến bé (35 → 1). Bấm để xếp từ bé đến lớn.' : 'Đang xếp Leçon từ bé đến lớn (1 → 35). Bấm để xếp từ lớn đến bé.';
      sortBtn.title = sortLabel; sortBtn.setAttribute('aria-label', sortLabel);
      drawChips();
      let shown = sortTopicsByLesson(filterByLesson(topics, lessonMap, memo.sel), lessonMap, memo.desc);
      const hits = new Map();
      const kq = memo.q.trim();
      if (kq) { for (const r of searchGrammar(shown, kq)) hits.set(r.topic.id, r); shown = shown.filter((t) => hits.has(t.id)); }
      count.textContent = kq && !shown.length ? `Không tìm thấy chủ đề nào có "${kq}".` : `${shown.length} / ${topics.length} chủ đề`;
      grid.replaceChildren(...shown.map((t) => {
        const r = hits.get(t.id);
        const open = r && r.section != null ? () => setVocabFocus({ kind: 'grammar', id: t.id, section: r.section, q: kq }) : null; // mở đúng mục có từ khóa
        return h('a', { class: 'tile' + (focus && focus.id === t.id ? ' vitem-focus' : ''), 'data-grammar-id': t.id, href: '#/grammar/' + t.id, onclick: open },
          h('strong', {}, t.title_vi), h('span', { class: 'muted' }, t.title_fr),
          r && r.hint ? h('span', { class: 'muted', 'data-testid': 'grammar-hit' }, `Mục "${r.sectionTitle}": ${r.hint}`) : null,
          tagList(lessonMap.get(t.id) || [], false));
      }));
    };
    draw();
    root.replaceChildren(h('div', { class: 'content' },
      h('a', { href: '#/study' }, '← Học'),
      h('h1', {}, 'Ngữ pháp'),
      kw,
      filters.length > 2 ? h('div', {}, h('div', { class: 'chips' }, toggle, sortBtn, clear), find, chips) : null,
      count,
      grid));
    const target = focus && root.querySelector(`[data-grammar-id="${CSS.escape(focus.id)}"]`);
    if (target) requestAnimationFrame(() => target.scrollIntoView({ block: 'center' }));
    return;
  }
  root.replaceChildren(h('div', { class: 'content' },
    h('a', { href: '#/grammar' }, '← Ngữ pháp'),
    h('h1', {}, topic.title_vi),
    h('p', { class: 'muted' }, topic.title_fr),
    tagList(lessonMap.get(topic.id) || [], true),
    topic.sections.map((s, i) => renderSection(s, i, focus && focus.id === topic.id ? focus : null)),
    state.content && practiceSection(root, state, topic),
    state.content && askAiBox(() => morePracticePrompt(topic, state.content.items({ type: 'exercises' }).filter((e) => e.grammar === topic.id)), 'Luyện thêm nhiều câu hơn', 'Sao chép mẫu câu hỏi và nội dung ngữ pháp, rồi mở Gemini hoặc ChatGPT (bằng tài khoản của bạn, cần mạng) để nhờ ra thêm bài tập.', 'more-practice'),
    askAiBox(() => grammarPrompt(topic), 'Hỏi AI về chủ đề này')));
  const sec = focus && focus.id === topic.id && focus.section != null && root.querySelector(`[data-section="${focus.section}"]`);
  if (sec) {
    // đưa tới đúng dòng chứa chữ đã tìm (đoạn, ô bảng hoặc ví dụ), không chỉ đầu mục
    const q = focus.q ? foldText(focus.q) : '';
    const line = q && findHitLine(sec, q);
    if (line) line.classList.add('hit');
    requestAnimationFrame(() => (line || sec).scrollIntoView({ block: 'center' }));
  }
}
