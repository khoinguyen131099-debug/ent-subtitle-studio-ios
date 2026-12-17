// Khung "Hỏi AI": nút "Hỏi ngay trong app" (mở khung chat kiểu Gemini, điền sẵn câu hỏi kèm nội dung đang học),
// nút sao chép câu hỏi và hai liên kết mở Gemini / ChatGPT trong tab mới.
import { h } from '../ui/dom.js';
import { AI_LINKS, copyText } from '../core/ask-ai.js';
import { openAI } from './ai-chat.js';

export function askAiBox(getPrompt, title = 'Hỏi AI để tìm hiểu thêm', intro = 'Hỏi ngay trong ứng dụng (cần API key của bạn, chỉ gửi khi bạn bấm Gửi) hoặc sao chép câu hỏi sang Gemini / ChatGPT.', testid = 'ask-ai') {
  const status = h('p', { class: 'muted', 'aria-live': 'polite', 'data-testid': testid + '-status' });
  const copy = h('button', {
    type: 'button', 'data-testid': testid + '-copy',
    onclick: async () => {
      const ok = await copyText(getPrompt());
      status.textContent = ok ? 'Đã sao chép câu hỏi. Dán vào Gemini hoặc ChatGPT.' : 'Không sao chép được. Hãy tự gõ câu hỏi.';
    },
  }, 'Sao chép câu hỏi');
  return h('section', { class: 'card', 'data-testid': testid },
    h('h2', {}, title),
    h('p', { class: 'muted' }, intro),
    h('div', { class: 'row' },
      h('button', { type: 'button', class: 'primary ask-ai-open', 'data-testid': testid + '-open', onclick: () => openAI({ prompt: getPrompt() }) }, 'Hỏi ngay trong app'),
      copy,
      AI_LINKS.map((l) => h('a', { class: 'btn', href: l.url, target: '_blank', rel: 'noopener noreferrer', 'data-ai': l.id }, 'Mở ' + l.label))),
    status);
}
