import { h } from '../ui/dom.js';
import { buildExercises } from '../core/exercises.js';
import { askAiBox } from './ask-ai.js';
import { generalPrompt } from '../core/ask-ai.js';

export function tile(href, title, desc) {
  return h('a', { class: 'tile', href }, h('strong', {}, title), h('span', { class: 'muted' }, desc));
}

export function renderStudy(root, state) {
  const c = state.content;
  if (!c) {
    root.replaceChildren(h('div', { class: 'content' }, h('h1', {}, 'Học'),
      h('div', { class: 'notice bad' }, 'Chưa tải được nội dung học.')));
    return;
  }
  const ex = buildExercises(c);
  root.replaceChildren(h('div', { class: 'content' },
    h('h1', {}, 'Học'),
    h('div', { class: 'grid' }, tile('#/today', 'Học hôm nay', 'Ôn câu đến hạn, học tiếp và xem tiến độ trong ngày')),
    h('h2', {}, 'Học và xem lại'),
    h('div', { class: 'grid' },
      tile('#/flashcards', 'Thẻ từ vựng', `${c.items({ type: 'vocab' }).length} từ, có phát âm`),
      tile('#/grammar', 'Ngữ pháp', `${c.items({ type: 'grammar' }).length} chủ đề, giải thích tiếng Việt`),
      tile('#/verbs', 'Bảng chia động từ', `${c.items({ type: 'verbs' }).length} động từ`)),
    h('h2', {}, 'Luyện tập có chấm điểm'),
    h('div', { class: 'grid' },
      tile('#/practice/article', 'Mạo từ và giống', `${ex.article.length} câu hỏi`),
      tile('#/practice/verb', 'Chia động từ', `${ex.verb.length} câu hỏi`),
      tile('#/practice/sentence', 'Dịch câu', `${ex.sentence.length} câu hỏi`)),
    h('h2', {}, 'Ôn lại'),
    h('div', { class: 'grid' }, tile('#/review', 'Ôn tập đến hạn', 'Các câu đã đến lúc ôn lại'), tile('#/mistakes', 'Sổ lỗi sai', 'Các câu sai và câu thiếu dấu đã lưu')),
    askAiBox(generalPrompt, 'Hỏi AI để tìm hiểu thêm')
  ));
}
