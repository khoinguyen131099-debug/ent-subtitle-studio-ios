import { openDb, getDeviceId, setMeta, getMeta } from './core/db.js';
import { loadContent } from './core/content.js';
import { refreshUserContent } from './core/user-items.js';
import { renderHome } from './views/home.js';
import { renderSettings } from './views/settings.js';
import { renderUserWords } from './views/user-words.js';
import { renderStudy } from './views/study.js';
import { renderFlashcards } from './views/flashcards.js';
import { renderGrammar } from './views/grammar.js';
import { renderVerbs } from './views/verbs.js';
import { renderPractice } from './views/practice.js';
import { renderToday } from './views/today.js';
import { renderReview } from './views/review.js';
import { renderRetry } from './views/retry.js';
import { renderMistakes } from './views/mistakes.js';
import { mountSearch } from './views/search.js';
import { renderLessons } from './views/lessons.js';
import { openAI } from './views/ai-chat.js';

// Đường dẫn dạng #/<tên>/<tham số...>. NAV cho biết thẻ điều hướng nào sáng lên.
const routes = {
  '': { view: renderHome, nav: '/' },
  study: { view: renderStudy, nav: '/study' },
  flashcards: { view: renderFlashcards, nav: '/study' },
  grammar: { view: renderGrammar, nav: '/study' },
  verbs: { view: renderVerbs, nav: '/study' },
  lessons: { view: renderLessons, nav: '/lessons' },
  practice: { view: renderPractice, nav: '/study' },
  today: { view: renderToday, nav: '/study' },
  review: { view: renderReview, nav: '/study' },
  retry: { view: renderRetry, nav: '/study' },
  mistakes: { view: renderMistakes, nav: '/study' },
  settings: { view: renderSettings, nav: '/settings' },
  words: { view: renderUserWords, nav: '/settings' },
};
const state = { content: null, contentError: null, dbError: null };
const view = document.getElementById('view');

// Viên thuốc nền trượt tới tab đang chọn (chỉ thấy trên màn hẹp; màn rộng dùng nền của tab). Lần đặt đầu không chạy hiệu ứng.
let navIndReady = false;
function placeNavInd() {
  const ind = document.querySelector('.nav-ind'), on = document.querySelector('.nav a[aria-current="page"]');
  if (!ind || !on) return;
  ind.style.width = on.offsetWidth + 'px';
  ind.style.transform = 'translateX(' + on.offsetLeft + 'px)';
  if (!navIndReady) { navIndReady = true; requestAnimationFrame(() => requestAnimationFrame(() => ind.classList.add('anim'))); }
}
window.addEventListener('resize', placeNavInd);
window.addEventListener('orientationchange', placeNavInd);
if (document.fonts && document.fonts.ready) document.fonts.ready.then(placeNavInd);

async function render() {
  const [name = '', ...params] = location.hash.replace(/^#\/?/, '').split('/').filter(Boolean);
  const route = routes[name] || routes[''];
  for (const a of document.querySelectorAll('.nav a')) {
    if (a.dataset.route === route.nav) a.setAttribute('aria-current', 'page');
    else a.removeAttribute('aria-current');
  }
  placeNavInd();
  try {
    await route.view(view, state, params);
  } catch (err) {
    view.textContent = 'Có lỗi khi hiển thị: ' + err.message;
  }
  window.scrollTo(0, 0);
}

async function init() {
  if ('serviceWorker' in navigator) {
    window.addEventListener('load', () => navigator.serviceWorker.register('sw.js').catch(() => {}));
  }
  try {
    await openDb();
    await getDeviceId();
    if (!(await getMeta('createdAt'))) await setMeta('createdAt', Date.now());
    // Xin lưu bền vững (Safari có thể từ chối; Cài đặt hiển thị kết quả thật).
    if (navigator.storage && navigator.storage.persist) navigator.storage.persist().catch(() => {});
  } catch (err) {
    state.dbError = err;
  }
  try {
    state.content = await loadContent();
    if (!state.dbError) await refreshUserContent(state).catch(() => {}); // từ người học tự thêm; lỗi thì vẫn học bằng nội dung có sẵn
  } catch (err) {
    state.contentError = err;
  }
  window.addEventListener('hashchange', render);
  const searchButton = document.querySelector('.search-btn');
  if (searchButton) mountSearch(state, searchButton);
  const aiButton = document.querySelector('.ai-btn');
  if (aiButton) aiButton.addEventListener('click', () => openAI());
  render();
}

init();
