import { h } from '../ui/dom.js';
import { allProgress } from '../core/progress.js';
import { getMeta } from '../core/db.js';
import { daysSince } from '../core/env.js';

const BACKUP_REMINDER_DAYS = 7;

export async function renderHome(root, state) {
  const content = state.content;
  const progress = state.dbError ? [] : await allProgress();
  const lastBackupAt = state.dbError ? null : await getMeta('lastBackupAt');

  const needsBackup = progress.length > 0 &&
    (!lastBackupAt || daysSince(lastBackupAt) >= BACKUP_REMINDER_DAYS);

  // Tên tiếng Pháp của từng phần nội dung và trang để mở khi bấm vào. "Exercices" mở trang Học, nơi có các bài luyện tập.
  const PACK = {
    vocab: ['Vocabulaire', '#/flashcards'], grammar: ['Grammaire', '#/grammar'], verbs: ['Verbes', '#/verbs'],
    exercises: ['Exercices', '#/study'], lessons: ['Leçons', '#/lessons'],
  };
  const packTags = content
    ? content.packs.map((p) => {
        const [name, href] = PACK[p.type] || [p.type, null];
        const label = p.level === 'A1' ? name : `${p.level} · ${name}`;
        const inner = [h('span', { class: 'tag-name' }, label), h('span', { class: 'tag-count' }, String(p.items.length))];
        return href
          ? h('a', { class: 'tag tag-' + p.type, href, 'aria-label': `${label}: ${p.items.length} mục` }, inner)
          : h('span', { class: 'tag tag-' + p.type }, inner);
      })
    : [];

  root.replaceChildren(h('div', { class: 'content' },
    h('div', { class: 'brand-bar' }),
    h('h1', {}, 'Français A1–A2'),
    state.dbError && h('div', { class: 'notice bad', role: 'alert' },
      'Không mở được kho lưu dữ liệu: ' + state.dbError.message +
      '. Tiến độ sẽ không được lưu. Hãy thêm app vào màn hình chính và mở lại.'),
    needsBackup && h('div', { class: 'notice warn' },
      lastBackupAt
        ? `Đã ${daysSince(lastBackupAt)} ngày chưa sao lưu. `
        : 'Bạn chưa sao lưu lần nào. ',
      h('a', { href: '#/settings' }, 'Sao lưu ngay')),
    h('section', { class: 'card' },
      h('h2', {}, 'Nội dung học'),
      content
        ? [h('div', { class: 'tags', 'data-testid': 'content-tags' }, packTags), h('p', { class: 'muted tag-ver' }, 'Phiên bản ' + content.version)]
        : h('p', { class: 'muted' }, 'Chưa tải được nội dung' + (state.contentError ? ': ' + state.contentError.message : '.')),
    ),
    h('section', { class: 'card' },
      h('h2', {}, 'Tiến độ'),
      h('p', {}, `${progress.length} mục đã có dữ liệu học.`),
      h('p', { class: 'muted' }, 'Tiến độ được lưu tự động trên máy này sau mỗi câu trả lời.'),
    ),
    h('div', { class: 'row' }, h('a', { class: 'btn primary', href: '#/study' }, 'Vào học')),
  ));
}
