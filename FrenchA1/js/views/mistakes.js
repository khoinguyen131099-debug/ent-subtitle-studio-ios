// Sổ lỗi sai (chỉ đọc): xem các câu sai và câu nửa điểm đã lưu trong kho `mistakes`. Không sửa, không xóa.
import { h } from '../ui/dom.js';
import { allMistakes, CATEGORIES } from '../core/mistakes.js';
import { formatDateTime } from '../core/env.js';
import { buildExercises, isRetiredArticleId } from '../core/exercises.js';
import { askAiBox } from './ask-ai.js';
import { mistakePrompt } from '../core/ask-ai.js';

export const CATEGORY_LABEL = {
  accent: 'Sai dấu', spelling: 'Sai chính tả', conjugation: 'Sai chia động từ', grammar: 'Sai ngữ pháp', wrong: 'Chưa phân loại',
};
export const SEVERITY_LABEL = { wrong: 'Sai hoàn toàn', half: 'Nửa điểm' };

// Hàm thuần: đếm tổng và theo từng nhóm (đủ cả nhóm "wrong" chưa phân loại, không gộp vào nhóm khác).
export function summarize(list) {
  const byCategory = Object.fromEntries(CATEGORIES.map((c) => [c, 0]));
  const bySeverity = { wrong: 0, half: 0 };
  for (const m of list) {
    if (m.category in byCategory) byCategory[m.category]++;
    if (m.severity in bySeverity) bySeverity[m.severity]++;
  }
  return { total: list.length, byCategory, bySeverity };
}

// Hàm thuần: lọc theo nhóm lỗi và mức độ ('all' = không lọc), mới cập nhật nhất lên trước.
export function filterMistakes(list, { category = 'all', severity = 'all' } = {}) {
  return list
    .filter((m) => (category === 'all' || m.category === category) && (severity === 'all' || m.severity === severity))
    .sort((a, b) => b.updatedAt - a.updatedAt);
}

export async function renderMistakes(root, state) {
  const back = h('a', { href: '#/study' }, '← Học');
  if (state.dbError) {
    root.replaceChildren(h('div', { class: 'content' }, back, h('h1', {}, 'Sổ lỗi sai'),
      h('div', { class: 'notice bad', role: 'alert' }, 'Không mở được kho lưu dữ liệu: ' + state.dbError.message)));
    return;
  }
  const list = await allMistakes();
  if (!list.length) {
    root.replaceChildren(h('div', { class: 'content' }, back, h('h1', {}, 'Sổ lỗi sai'),
      h('div', { class: 'card', 'data-testid': 'empty' },
        h('p', {}, 'Chưa có lỗi nào được lưu.'),
        h('p', { class: 'muted' }, 'Khi bạn trả lời sai hoặc thiếu dấu trong phần Luyện tập, câu đó sẽ xuất hiện ở đây.'),
        h('a', { class: 'btn primary', href: '#/study' }, 'Đi luyện tập'))));
    return;
  }
  const sum = summarize(list);
  // Chỉ những câu thực sự luyện lại được mới có nút và được tính vào số lượng (cùng quy tắc với retryQueue).
  const playable = state.content ? (() => { const x = buildExercises(state.content); return new Set([...x.article, ...x.verb, ...x.sentence, ...x.retired].map((e) => e.id)); })() : null;
  const canRetry = (m) => !playable || playable.has(m.itemId) || isRetiredArticleId(m.itemId);
  const retryCount = (shown) => new Set(shown.filter(canRetry).map((m) => m.itemId)).size;
  const filter = { category: 'all', severity: 'all' };
  const results = h('div', { class: 'content', style: 'gap:10px' });

  function chips(kind, options) {
    return h('div', { class: 'row', role: 'group', 'aria-label': kind === 'category' ? 'Lọc theo nhóm lỗi' : 'Lọc theo mức độ' },
      options.map(([value, label, n]) => h('button', {
        type: 'button', 'data-filter': `${kind}:${value}`, 'aria-pressed': String(filter[kind] === value),
        onclick: () => { filter[kind] = value; draw(); },
      }, `${label} (${n})`)));
  }

  function item(m) {
    const when = formatDateTime(m.updatedAt);
    return h('div', { class: 'mistake-item' }, h('details', { class: 'card mistake', 'data-id': m.id },
      h('summary', {},
        h('span', { class: 'big' }, m.text || m.prompt_vi),
        h('span', { class: 'muted' }, 'Bạn trả lời: ', h('strong', {}, m.given)),
        h('span', { class: 'row' },
          h('span', { class: 'badge ' + (m.severity === 'half' ? 'on' : 'off') }, SEVERITY_LABEL[m.severity]),
          h('span', { class: 'badge' }, CATEGORY_LABEL[m.category]),
          h('span', { class: 'muted' }, `${m.count} lần · ${when}`))),
      h('dl', { class: 'kv', style: 'margin-top:12px' },
        h('dt', {}, 'Câu hỏi'), h('dd', {}, m.prompt_vi, m.text ? ' ' + m.text : ''),
        h('dt', {}, 'Bạn trả lời'), h('dd', {}, m.given),
        h('dt', {}, 'Đáp án đúng'), h('dd', {}, m.expected.join(' / ')),
        m.message && h('dt', {}, 'Lỗi'), m.message && h('dd', {}, m.message),
        m.explain && h('dt', {}, 'Giải thích'), m.explain && h('dd', {}, m.explain))),
      askAiBox(() => mistakePrompt(m), 'Hỏi AI về lỗi này'),
      canRetry(m) && h('a', { class: 'btn', href: '#/retry/item/' + encodeURIComponent(m.itemId), 'data-retry': m.itemId }, 'Luyện lại'));
  }

  function draw() {
    const shown = filterMistakes(list, filter);
    results.replaceChildren(
      chips('category', [['all', 'Tất cả', sum.total], ...CATEGORIES.map((c) => [c, CATEGORY_LABEL[c], sum.byCategory[c]])]),
      chips('severity', [['all', 'Mọi mức', sum.total], ...Object.keys(SEVERITY_LABEL).map((s) => [s, SEVERITY_LABEL[s], sum.bySeverity[s]])]),
      h('p', { class: 'muted', 'data-testid': 'shown' }, `Đang hiện ${shown.length}/${sum.total} lỗi`),
      ...(retryCount(shown) ? [h('a', { class: 'btn primary', 'data-testid': 'retry-all', href: `#/retry/${filter.category}/${filter.severity}` }, `Luyện lại ${retryCount(shown)} câu đang hiện`)] : []),
      ...(shown.length ? shown.map(item) : [h('div', { class: 'notice', 'data-testid': 'no-match' }, 'Không có lỗi nào khớp bộ lọc.')]));
  }
  draw();

  root.replaceChildren(h('div', { class: 'content' }, back,
    h('h1', {}, 'Sổ lỗi sai'),
    h('section', { class: 'card' },
      h('p', { class: 'big', 'data-testid': 'total' }, `${sum.total} lỗi đang lưu`),
      h('p', { class: 'muted' }, 'Chỉ để xem lại. Mở từng lỗi để thấy đáp án và giải thích.')),
    results));
}
