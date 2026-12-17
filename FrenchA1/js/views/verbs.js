import { h } from '../ui/dom.js';
import { speak, ttsAvailable } from '../core/tts.js';
import { TENSE_VI, withPronoun } from '../core/exercises.js';
import { askAiBox } from './ask-ai.js';
import { verbPrompt } from '../core/ask-ai.js';
import { renderVerbDetail } from './verb-detail.js';
import { levelPicker } from './level-chips.js';
import { filterLevels } from '../core/level-filter.js';
import { TENSE_CATALOG, tensesAvailable, searchVerbs } from '../core/verb-filter.js';
import { takeFocus } from '../core/search.js';

const PERSON = { je: 'je', tu: 'tu', il: 'il / elle / on', nous: 'nous', vous: 'vous', ils: 'ils / elles' };
const SPOKEN = { je: 'je', tu: 'tu', il: 'il', nous: 'nous', vous: 'vous', ils: 'ils' };
const shown = (p, form) => (p === 'je' ? withPronoun('je', form).replace(form, '').trim() || 'je' : PERSON[p]);

function verbCard(v, tense, focused = false) {
  return h('section', { class: 'card' + (focused ? ' vitem-focus' : ''), 'data-verb-id': v.id },
    h('h2', {}, h('a', { href: '#/verbs/' + v.id, 'data-testid': 'verb-open', onclick: () => { memo.back = true; } }, `${v.inf} — ${v.vi}`)),
    h('p', {}, h('a', { class: 'btn', href: '#/verbs/' + v.id, onclick: () => { memo.back = true; } }, 'Xem tất cả các thì và ví dụ')),
    v.reflexive ? h('p', { class: 'muted' }, 'Động từ phản thân: luôn đi kèm đại từ me/te/se/nous/vous (je m\'appelle, nous nous appelons).') : null,
    Object.entries(v.tenses).filter(([t]) => t === tense).map(([t, forms]) =>
      h('div', {},
        h('p', { class: 'muted' }, 'Thì ' + (TENSE_VI[t] || t)),
        t === 'passe_compose' ? h('p', { class: 'muted' }, v.aux === 'etre' ? `Chia với être: ${v.pp} hợp giống và số với chủ ngữ (${v.pp}e, ${v.pp}s, ${v.pp}es).` : 'Chia với avoir: participe passé không đổi theo chủ ngữ.') : null,
        h('div', { class: 'table-wrap' }, h('table', {}, h('tbody', {},
          Object.entries(forms).map(([p, form]) => h('tr', {},
            h('td', {}, shown(p, form)),
            h('td', {}, h('strong', {}, form), ((v.alt && v.alt[t] && v.alt[t][p]) || []).map((x) => h('span', { class: 'muted' }, ' / ' + x))),
            h('td', {}, ttsAvailable() ? h('button', { type: 'button', onclick: () => speak(withPronoun(SPOKEN[p], form)) }, 'Nghe') : null))))))))
  );
}

// Nhớ thì và từ khóa đang chọn để quay lại từ trang chi tiết thì vẫn thấy danh sách như cũ.
const memo = { back: false, tense: null, query: '' };

export function renderVerbs(root, state, params = []) {
  if (params[0]) return renderVerbDetail(root, state, params[0]);
  const focus = takeFocus('verb'); // động từ chọn từ ô tìm kiếm chung: mở danh sách, nhấn mạnh và cuộn tới thẻ đó
  const verbs = state.content ? state.content.items({ type: 'verbs' }) : [];
  const have = tensesAvailable(verbs);
  let tense = have.has('present') ? 'present' : (TENSE_CATALOG.find((t) => have.has(t.id)) || {}).id;
  let query = '';
  if (focus) query = focus.query;
  else if (memo.back) { query = memo.query; if (have.has(memo.tense)) tense = memo.tense; }
  memo.back = false;
  const picker = levelPicker(verbs, 'verbs', () => draw(), { ensure: focus && focus.level });
  const list = h('div', { 'data-testid': 'verb-list' });
  const count = h('p', { class: 'muted', 'data-testid': 'verb-count', 'aria-live': 'polite' });
  const chips = h('div', { class: 'chips', role: 'group', 'aria-label': 'Chọn thì' });
  const input = h('input', {
    type: 'search', class: 'answer-input', placeholder: 'Tìm động từ: être, ăn, vais…', 'aria-label': 'Tìm động từ',
    autocomplete: 'off', autocapitalize: 'off', spellcheck: 'false', 'data-testid': 'verb-search',
    oninput: (e) => { query = e.target.value; draw(); },
    // Enter mở trang chi tiết của động từ đầu tiên trong kết quả tìm.
    onkeydown: (e) => {
      if (e.key !== 'Enter' || !found.length) return;
      e.preventDefault();
      memo.back = true;
      location.hash = '#/verbs/' + found[0].id;
    },
  });
  input.value = query;

  let found = [];
  function draw() {
    chips.replaceChildren(...TENSE_CATALOG.map((t) => h('button', {
      type: 'button', class: 'chip' + (t.id === tense ? ' on' : ''), 'aria-pressed': String(t.id === tense), 'data-tense': t.id,
      disabled: !have.has(t.id),
      onclick: () => { tense = t.id; draw(); },
    }, t.label + (have.has(t.id) ? '' : ' · sắp có'))));
    memo.tense = tense; memo.query = query;
    found = tense ? searchVerbs(filterLevels(verbs, picker.state.levels), query, tense) : [];
    count.textContent = found.length ? `${found.length} / ${verbs.length} động từ` : 'Không tìm thấy động từ nào. Thử gõ không dấu hoặc một phần của từ.';
    list.replaceChildren(...found.flatMap((v) => [verbCard(v, tense, focus && focus.id === v.id), askAiBox(() => verbPrompt(v), `Hỏi AI về động từ ${v.inf}`)]));
  }
  draw();

  root.replaceChildren(h('div', { class: 'content' },
    h('a', { href: '#/study' }, '← Học'),
    h('h1', {}, 'Bảng chia động từ'),
    h('div', { class: 'row' }, h('a', { class: 'btn primary', href: '#/practice/verb', 'data-testid': 'verb-practice-link' }, 'Luyện chia động từ')),
    h('p', { class: 'muted' }, 'Chọn thì cần học, rồi tìm động từ theo nguyên mẫu, nghĩa tiếng Việt hoặc dạng chia.'),
    h('p', { class: 'muted' }, 'Nhóm trình độ:'), picker.node,
    chips, input, count, list));
  const target = focus && root.querySelector(`[data-verb-id="${CSS.escape(focus.id)}"]`);
  if (target) requestAnimationFrame(() => target.scrollIntoView({ block: 'center' }));
}
