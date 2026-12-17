// Xem nhanh một kết quả tìm kiếm ngay trong cửa sổ tìm kiếm, không chuyển trang đang đọc.
// buildPreview trả về { node, href }: node là nội dung xem nhanh, href là trang đầy đủ (nút "Mở đầy đủ").
import { h } from '../ui/dom.js';
import { speak, ttsAvailable } from '../core/tts.js';
import { withArticle, withPronoun } from '../core/exercises.js';
import { TENSE_CATALOG } from '../core/verb-filter.js';
import { glossForm } from '../core/verb-gloss.js';
import { POS_VI } from '../core/vocab-filter.js';
import { foldText } from '../core/search.js';
import { renderSection, findHitLine } from './grammar.js';

const PERSON = { je: 'je', tu: 'tu', il: 'il / elle / on', nous: 'nous', vous: 'vous', ils: 'ils / elles' };
const SPOKEN = { je: 'je', tu: 'tu', il: 'il', nous: 'nous', vous: 'vous', ils: 'ils' };
const listen = (text) => (ttsAvailable() ? h('button', { type: 'button', class: 'small', 'aria-label': 'Nghe ' + text, onclick: () => speak(text) }, 'Nghe') : null);

function verbPreview(v, focus) {
  const tense = (focus.tense && v.tenses[focus.tense] && focus.tense) || (v.tenses.present ? 'present' : Object.keys(v.tenses)[0]);
  const meta = TENSE_CATALOG.find((t) => t.id === tense);
  const forms = v.tenses[tense] || {};
  return h('div', { 'data-testid': 'preview-verb' },
    h('h2', {}, `${v.inf} — ${v.vi}`),
    h('p', { class: 'muted' }, meta ? meta.label : tense),
    h('div', { class: 'table-wrap' }, h('table', {}, h('tbody', {}, Object.entries(forms).map(([p, form]) =>
      h('tr', { class: focus.person === p ? 'vitem-focus' : null },
        h('td', {}, PERSON[p]), h('td', {}, h('strong', {}, form)), h('td', { class: 'muted' }, glossForm(v, tense, p)),
        h('td', {}, listen(withPronoun(SPOKEN[p], form)))))))));
}

function vocabPreview(v) {
  const word = v.article ? withArticle(v.elision ? "l'" : v.article, v.fr) : v.fr;
  return h('div', { 'data-testid': 'preview-vocab' },
    h('h2', {}, word, ' ', listen(word)),
    h('p', {}, v.vi, v.pos ? h('span', { class: 'muted' }, ' · ' + (POS_VI[v.pos] || v.pos)) : null),
    v.example ? h('p', {}, h('em', {}, v.example.fr), ' ', listen(v.example.fr), h('br'), h('span', { class: 'muted' }, v.example.vi)) : null);
}

function grammarPreview(topic, focus) {
  const i = focus.section != null ? focus.section : 0;
  const sec = topic.sections[i];
  const node = h('div', { 'data-testid': 'preview-grammar' }, h('h2', {}, topic.title_vi), h('p', { class: 'muted' }, topic.title_fr), sec ? renderSection(sec, i, null) : null);
  const q = focus.q ? foldText(focus.q) : '';
  const line = q && findHitLine(node, q);
  if (line) { line.classList.add('hit'); requestAnimationFrame(() => line.scrollIntoView({ block: 'nearest' })); }
  return node;
}

export function buildPreview(row, content) {
  const find = (type) => content.items({ type }).find((x) => x.id === row.id);
  const focus = row.focus || {};
  const item = find(row.kind === 'verb' ? 'verbs' : row.kind === 'vocab' ? 'vocab' : 'grammar');
  if (!item) return null;
  const node = row.kind === 'verb' ? verbPreview(item, focus) : row.kind === 'vocab' ? vocabPreview(item) : grammarPreview(item, focus);
  return { node, href: row.href };
}
