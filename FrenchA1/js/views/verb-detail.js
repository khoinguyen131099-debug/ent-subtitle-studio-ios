// Trang riêng của một động từ: mọi thì có dữ liệu, mỗi dạng chia kèm nghĩa tạm dịch, và câu ví dụ có dịch.
import { h } from '../ui/dom.js';
import { speak, ttsAvailable } from '../core/tts.js';
import { TENSE_VI, withPronoun } from '../core/exercises.js';
import { TENSE_CATALOG } from '../core/verb-filter.js';
import { glossForm } from '../core/verb-gloss.js';
import { askAiBox } from './ask-ai.js';
import { verbPrompt } from '../core/ask-ai.js';
import { takeFocus } from '../core/search.js';

const PERSON = { je: 'je', tu: 'tu', il: 'il / elle / on', nous: 'nous', vous: 'vous', ils: 'ils / elles' };
const SPOKEN = { je: 'je', tu: 'tu', il: 'il', nous: 'nous', vous: 'vous', ils: 'ils' };
const TENSE_NOTE = {
  futur_proche: 'Cấu trúc: aller (chia ở hiện tại) + nguyên mẫu. Dùng cho việc sắp xảy ra.',
  imparfait: 'Dùng để tả thói quen hoặc cảnh trong quá khứ. Nghĩa tạm dịch chỉ để làm quen, cách dùng nằm ở bài ngữ pháp.',
  futur_simple: 'Dùng cho việc sẽ xảy ra, kế hoạch hoặc lời hứa.',
};

function listen(text) {
  return ttsAvailable() ? h('button', { type: 'button', onclick: () => speak(text) }, 'Nghe') : null;
}

function tenseSection(v, tense, focus) {
  const forms = v.tenses[tense];
  const note = tense === 'passe_compose'
    ? (v.aux === 'etre' ? `Chia với être: ${v.pp} hợp giống và số với chủ ngữ (${v.pp}e, ${v.pp}s, ${v.pp}es).` : 'Chia với avoir: participe passé không đổi theo chủ ngữ.')
    : TENSE_NOTE[tense];
  const ex = v.examples && v.examples[tense];
  const meta = TENSE_CATALOG.find((t) => t.id === tense);
  return h('section', { class: 'card' + (focus && focus.tense === tense && !focus.person ? ' vitem-focus' : ''), 'data-testid': 'verb-tense', 'data-tense': tense },
    h('h2', {}, meta ? meta.label : TENSE_VI[tense] || tense),
    note && h('p', { class: 'muted' }, note),
    h('div', { class: 'table-wrap' }, h('table', {},
      h('thead', {}, h('tr', {}, ['Ngôi', 'Dạng chia', 'Nghĩa tạm dịch', ''].map((c) => h('th', {}, c)))),
      h('tbody', {}, Object.entries(forms).map(([p, form]) => h('tr', { 'data-person': p, class: focus && focus.tense === tense && focus.person === p ? 'vitem-focus' : null },
        h('td', {}, PERSON[p]),
        h('td', {}, h('strong', {}, form), ((v.alt && v.alt[tense] && v.alt[tense][p]) || []).map((x) => h('span', { class: 'muted' }, ' / ' + x))),
        h('td', { class: 'muted' }, glossForm(v, tense, p)),
        h('td', {}, listen(withPronoun(SPOKEN[p], form)))))))),
    ex && h('div', { 'data-testid': 'verb-example' },
      h('h3', {}, 'Ví dụ'),
      h('p', {}, h('em', {}, ex.fr), ' ', listen(ex.fr)),
      h('p', { class: 'muted' }, ex.vi)));
}

export function renderVerbDetail(root, state, id) {
  const focus = takeFocus('verb'); // chọn từ ô tìm kiếm chung: nhấn mạnh và cuộn tới đúng thì/ngôi có dạng chia đã tìm
  const here = focus && focus.id === id ? focus : null;
  const verbs = state.content ? state.content.items({ type: 'verbs' }) : [];
  const v = verbs.find((x) => x.id === id);
  const back = h('a', { href: '#/verbs', 'data-testid': 'verb-back' }, '← Bảng chia động từ');
  if (!v) {
    root.replaceChildren(h('div', { class: 'content' }, back, h('h1', {}, 'Không tìm thấy động từ'), h('p', {}, 'Mã động từ không tồn tại. Hãy chọn lại trong bảng chia động từ.')));
    return;
  }
  const have = TENSE_CATALOG.map((t) => t.id).filter((t) => v.tenses[t]);
  root.replaceChildren(h('div', { class: 'content' },
    back,
    h('h1', {}, `${v.inf} — ${v.vi}`),
    h('p', { class: 'muted' },
      `Trình độ ${v.level}${v.module ? ' (' + v.module + ')' : ''} · trợ động từ ở quá khứ kép: ${v.aux === 'etre' ? 'être' : 'avoir'} · participe passé: ${v.pp}`),
    v.reflexive ? h('p', { class: 'muted' }, "Động từ phản thân: luôn đi kèm đại từ me/te/se/nous/vous (je m'appelle, nous nous appelons).") : null,
    h('p', { class: 'muted' }, `Có ${have.length} thì. Bấm "Nghe" để nghe từng dạng.`),
    have.map((t) => tenseSection(v, t, here)),
    askAiBox(() => verbPrompt(v), `Hỏi AI về động từ ${v.inf}`)));
  const target = here && here.tense && root.querySelector(`[data-tense="${CSS.escape(here.tense)}"] ${here.person ? `tr[data-person="${CSS.escape(here.person)}"]` : ''}`.trim());
  if (target) requestAnimationFrame(() => target.scrollIntoView({ block: 'center' }));
}
