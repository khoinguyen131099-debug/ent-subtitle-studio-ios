// Ôn tập đến hạn: đếm và liệt kê các câu luyện tập đến hạn, bắt đầu luyện bằng luồng Luyện lại.
import { h } from '../ui/dom.js';
import { buildExercises } from '../core/exercises.js';
import { allProgress } from '../core/progress.js';
import { reviewStatus, formatDay, INTERVAL_DAYS } from '../core/review.js';

export async function renderReview(root, state) {
  const back = h('a', { href: '#/study' }, '← Học');
  if (state.dbError || !state.content) {
    root.replaceChildren(h('div', { class: 'content' }, back, h('h1', {}, 'Ôn tập đến hạn'),
      h('div', { class: 'notice bad', role: 'alert' }, state.dbError ? 'Không mở được kho lưu dữ liệu: ' + state.dbError.message : 'Chưa tải được nội dung học.')));
    return;
  }
  const ex = buildExercises(state.content);
  const { due, later, fresh } = reviewStatus([...ex.article, ...ex.verb, ...ex.sentence], await allProgress());

  const row = (e, text) => h('li', { class: 'review-row', 'data-id': e.ex.id },
    h('span', {}, e.ex.text || e.ex.prompt_vi), h('span', { class: 'muted' }, text));
  root.replaceChildren(h('div', { class: 'content' }, back,
    h('h1', {}, 'Ôn tập đến hạn'),
    h('section', { class: 'card' },
      h('p', { class: 'big', 'data-testid': 'due-count' }, `${due.length} câu đến hạn`),
      h('p', { class: 'muted', 'data-testid': 'later-count' }, `${later.length} câu chưa đến hạn · ${fresh} câu chưa học`),
      due.length
        ? h('a', { class: 'btn primary', 'data-testid': 'start-due', href: '#/retry/due' }, `Luyện ${due.length} câu đến hạn`)
        : h('p', { 'data-testid': 'due-empty' }, 'Hôm nay không có câu nào đến hạn. Hãy luyện tập thêm ở trang Học.')),
    due.length > 0 && h('section', { class: 'card' }, h('h2', {}, 'Đến hạn'),
      h('ul', { class: 'review-list', 'data-testid': 'due-list' }, due.map((e) =>
        row(e, `bậc ${e.rec.box} · hạn ${formatDay(e.dueDay)}${e.overdueDays ? ` (quá ${e.overdueDays} ngày)` : ' (hôm nay)'}`)))),
    later.length > 0 && h('section', { class: 'card' }, h('h2', {}, 'Chưa đến hạn'),
      h('ul', { class: 'review-list', 'data-testid': 'later-list' }, later.map((e) => row(e, `bậc ${e.rec.box} · hạn ${formatDay(e.dueDay)}`)))),
    h('p', { class: 'muted' }, 'Khoảng cách ôn theo bậc 0 đến 5: ' + INTERVAL_DAYS.map((d, b) => `${b}: ${d ? d + ' ngày' : 'ngay'}`).join(', ') + '. Trả lời đúng tăng bậc, sai giảm bậc.')));
}
