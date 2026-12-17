// Học hôm nay: ôn câu đến hạn, lối vào nội dung có sẵn và số mục đã học trong ngày. Chỉ đọc dữ liệu, không lưu gì.
import { h } from '../ui/dom.js';
import { buildExercises } from '../core/exercises.js';
import { allProgress } from '../core/progress.js';
import { reviewStatus, todayStats } from '../core/review.js';
import { tile } from './study.js';

export async function renderToday(root, state) {
  const back = h('a', { href: '#/study' }, '← Học');
  if (state.dbError || !state.content) {
    root.replaceChildren(h('div', { class: 'content' }, back, h('h1', {}, 'Học hôm nay'),
      h('div', { class: 'notice bad', role: 'alert' }, state.dbError ? 'Không mở được kho lưu dữ liệu: ' + state.dbError.message : 'Chưa tải được nội dung học.')));
    return;
  }
  const c = state.content;
  const ex = buildExercises(c);
  const exercises = [...ex.article, ...ex.verb, ...ex.sentence];
  const progress = await allProgress();
  const { due, later } = reviewStatus(exercises, progress);
  const stats = todayStats(progress, new Set([...exercises, ...ex.retired].map((e) => e.id))); // bài đã loại vẫn là câu luyện tập, không phải thẻ từ

  root.replaceChildren(h('div', { class: 'content' }, back,
    h('h1', {}, 'Học hôm nay'),

    h('section', { class: 'card' },
      h('h2', {}, 'Ôn tập đến hạn'),
      h('p', { class: 'big', 'data-testid': 'today-due' }, `${due.length} câu đến hạn`),
      due.length
        ? [h('p', { class: 'muted' }, `${later.length} câu khác chưa đến hạn.`),
          h('a', { class: 'btn primary', 'data-testid': 'today-start', href: '#/retry/due' }, 'Bắt đầu ôn tập')]
        : h('p', { 'data-testid': 'today-done' }, progress.length
          ? 'Không còn câu nào đến hạn. Bạn có thể học nội dung mới bên dưới.'
          : 'Bạn chưa học gì nên chưa có câu nào để ôn. Hãy bắt đầu với nội dung mới bên dưới.'),
      h('a', { href: '#/review' }, 'Xem danh sách ôn tập')),

    h('section', {},
      h('h2', {}, 'Học nội dung mới'),
      h('div', { class: 'grid' },
        tile('#/flashcards', 'Thẻ từ vựng', `${c.items({ type: 'vocab' }).length} từ, có phát âm`),
        tile('#/grammar', 'Ngữ pháp', `${c.items({ type: 'grammar' }).length} chủ đề`),
        tile('#/verbs', 'Bảng chia động từ', `${c.items({ type: 'verbs' }).length} động từ`),
        tile('#/practice/article', 'Mạo từ và giống', `${ex.article.length} câu hỏi`),
        tile('#/practice/verb', 'Chia động từ', `${ex.verb.length} câu hỏi`),
        tile('#/practice/sentence', 'Dịch câu', `${ex.sentence.length} câu hỏi`))),

    h('section', { class: 'card' },
      h('h2', {}, 'Tiến độ hôm nay'),
      h('p', { class: 'big', 'data-testid': 'today-total' }, `${stats.total} mục đã học`),
      h('p', { class: 'muted', 'data-testid': 'today-detail' }, `${stats.exercises} câu luyện tập · ${stats.cards} thẻ từ vựng`),
      h('p', { class: 'muted' }, 'Tính số mục khác nhau có lần trả lời gần nhất trong hôm nay (theo giờ của máy). Một mục trả lời nhiều lần chỉ tính một.'))));
}
