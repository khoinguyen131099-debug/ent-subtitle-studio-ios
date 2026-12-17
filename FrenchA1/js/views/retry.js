// Luyện lại câu sai: chỉ dùng các câu đã có trong sổ lỗi, chấm bằng grader và ghi tiến độ/lỗi như luyện tập thường.
// Đường dẫn: #/retry/item/<itemId> (một câu) hoặc #/retry/<nhóm lỗi|all>/<wrong|half|all> (theo bộ lọc của Sổ lỗi).
import { h } from '../ui/dom.js';
import { buildExercises, exerciseFromMistake, isRetiredArticleId } from '../core/exercises.js';
import { allMistakes } from '../core/mistakes.js';
import { allProgress } from '../core/progress.js';
import { reviewStatus } from '../core/review.js';
import { filterMistakes } from './mistakes.js';
import { startSession } from './practice.js';

// Hàm thuần: từ danh sách lỗi và bộ lọc, trả về các bài tập tương ứng (không trùng itemId, bỏ qua câu không còn trong nội dung).
// retired: bài của các từ đã loại khỏi bài mới; lỗi cũ vẫn luyện lại được (dựng từ vocab, hoặc từ bản ghi lỗi nếu thiếu vocab).
export function retryQueue(mistakes, exercises, params, retired = []) {
  const byId = new Map([...retired, ...exercises].map((e) => [e.id, e]));
  const chosen = params[0] === 'item'
    ? mistakes.filter((m) => m.itemId === decodeURIComponent(params[1] || ''))
    : filterMistakes(mistakes, { category: params[0] || 'all', severity: params[1] || 'all' });
  const seen = new Set();
  const queue = [];
  for (const m of chosen) {
    if (seen.has(m.itemId)) continue;
    const e = byId.get(m.itemId) || (isRetiredArticleId(m.itemId) ? exerciseFromMistake(m) : null);
    if (!e) continue;
    seen.add(m.itemId);
    queue.push(e);
  }
  return queue;
}

// Hàm thuần: các câu đến hạn ôn (xem core/review.js), quá hạn lâu nhất trước.
export const dueQueue = (exercises, progress, now) => reviewStatus(exercises, progress, now).due.map((d) => d.ex);

export async function renderRetry(root, state, params) {
  const isDue = params[0] === 'due';
  const back = isDue ? { href: '#/review', label: '← Ôn tập đến hạn', summary: 'Về Ôn tập đến hạn' }
    : { href: '#/mistakes', label: '← Sổ lỗi sai', summary: 'Về Sổ lỗi sai' };
  const empty = (msg) => root.replaceChildren(h('div', { class: 'content' }, h('a', { href: back.href }, back.label),
    h('h1', {}, isDue ? 'Ôn tập đến hạn' : 'Luyện lại câu sai'),
    h('div', { class: 'card', 'data-testid': 'retry-empty' }, h('p', {}, msg), h('a', { class: 'btn primary', href: back.href }, back.summary))));
  if (state.dbError) return empty('Không mở được kho lưu dữ liệu: ' + state.dbError.message);
  if (!state.content) return empty('Chưa tải được nội dung học.');
  const ex = buildExercises(state.content);
  const all = [...ex.article, ...ex.verb, ...ex.sentence];
  const queue = isDue ? dueQueue(all, await allProgress(), Date.now()) : retryQueue(await allMistakes(), all, params, ex.retired);
  if (!queue.length) return empty('Không còn câu nào để luyện lại.');
  startSession(root, { queue, title: isDue ? 'Ôn tập' : 'Luyện lại', back, again: () => renderRetry(root, state, params) });
}
