import { h } from '../ui/dom.js';
import { rich } from '../ui/rich.js';
import { buildExercises } from '../core/exercises.js';
import { grade, markDiff } from '../core/grader.js';
import { recordAnswer } from '../core/progress.js';
import { recordMistake } from '../core/mistakes.js';
import { speak, ttsAvailable } from '../core/tts.js';
import { audioButton } from '../ui/audio-btn.js';
import { stopAudio } from '../core/audio.js';
import { shuffle } from './flashcards.js';
import { askAiBox } from './ask-ai.js';
import { exercisePrompt } from '../core/ask-ai.js';
import { levelPicker } from './level-chips.js';
import { filterLevels } from '../core/level-filter.js';
import { TENSE_CATALOG, searchVerbs, exercisesFor, loadFocus, saveFocus, loadTenseFocus, saveTenseFocus } from '../core/verb-filter.js';

const SESSION_SIZE = 10;
const TITLES = { article: 'Mạo từ và giống', verb: 'Chia động từ', sentence: 'Dịch câu' };
const CATEGORY_VI = { accent: 'sai dấu', spelling: 'sai chính tả', conjugation: 'sai chia động từ', grammar: 'sai ngữ pháp', wrong: 'sai' };

export function renderPractice(root, state, params) {
  const kind = params[0];
  const pool = state.content && TITLES[kind] ? buildExercises(state.content)[kind] : [];
  if (!pool.length) {
    root.replaceChildren(h('div', { class: 'content' }, h('a', { href: '#/study' }, '← Học'), h('p', {}, 'Chưa có câu hỏi cho phần này.')));
    return;
  }
  if (kind === 'verb') return renderVerbSetup(root, state, params, pool);
  startSession(root, {
    queue: shuffle(pool).slice(0, SESSION_SIZE), title: TITLES[kind],
    back: { href: '#/study', label: '← Học', summary: 'Về trang Học' },
    again: () => renderPractice(root, state, params),
  });
}

function storage() {
  try { return window.localStorage; } catch { return null; }
}

// Màn chọn động từ trước khi luyện chia động từ: tích những động từ đang cần học.
function renderVerbSetup(root, state, params, pool) {
  const verbs = state.content.items({ type: 'verbs' }).filter((v) => pool.some((e) => e.verbId === v.id));
  const saved = storage() ? loadFocus(storage(), verbs) : null;
  const chosen = new Set(saved && saved.length ? saved : verbs.map((v) => v.id));
  const tenses = TENSE_CATALOG.filter((t) => pool.some((e) => e.tense === t.id));
  const savedT = storage() ? loadTenseFocus(storage(), tenses.map((t) => t.id)) : null;
  const chosenT = new Set(savedT && savedT.length ? savedT : tenses.map((t) => t.id));
  const start = h('button', { class: 'primary', type: 'button', 'data-testid': 'verb-start' }, 'Bắt đầu luyện');
  const info = h('p', { class: 'muted', 'data-testid': 'verb-picked', 'aria-live': 'polite' });
  const boxes = verbs.map((v) => {
    const cb = h('input', { type: 'checkbox', value: v.id, checked: chosen.has(v.id), 'data-testid': 'verb-pick',
      onchange: () => { cb.checked ? chosen.add(v.id) : chosen.delete(v.id); update(); } });
    return { v, cb, label: h('label', { class: 'pick' }, cb, ' ', h('strong', {}, v.inf), ' ', h('span', { class: 'muted' }, v.vi)) };
  });
  const tenseBoxes = tenses.map((t) => {
    const cb = h('input', { type: 'checkbox', value: t.id, checked: chosenT.has(t.id), 'data-testid': 'tense-pick',
      onchange: () => { cb.checked ? chosenT.add(t.id) : chosenT.delete(t.id); update(); } });
    return h('label', { class: 'pick' }, cb, ' ', h('strong', {}, t.label));
  });
  function update() {
    const n = exercisesFor(pool, [...chosen], [...chosenT]).length;
    info.textContent = `Đã chọn ${chosen.size} / ${verbs.length} động từ, ${chosenT.size} / ${tenses.length} thì · ${n} câu hỏi`;
    start.disabled = n === 0;
    if (chosen.size === 0) info.textContent += '. Hãy chọn ít nhất 1 động từ.';
    else if (chosenT.size === 0) info.textContent += '. Hãy chọn ít nhất 1 thì.';
  }
  // Ô tìm chỉ ẩn/hiện danh sách; động từ đã tích mà đang bị ẩn vẫn được giữ.
  let query = '';
  const shownNote = h('p', { class: 'muted', 'data-testid': 'verb-shown', 'aria-live': 'polite' });
  const allBtn = h('button', { type: 'button', 'data-testid': 'verb-all' }, 'Chọn tất cả');
  const noneBtn = h('button', { type: 'button', 'data-testid': 'verb-none' }, 'Bỏ chọn tất cả');
  const picker = levelPicker(verbs, 'verbs', () => applyFilter());
  function visible() { return new Set(searchVerbs(filterLevels(verbs, picker.state.levels), query).map((v) => v.id)); }
  function applyFilter() {
    const show = visible();
    for (const b of boxes) b.label.hidden = !show.has(b.v.id);
    const filtering = query.trim() !== '' || picker.state.levels.size < picker.available;
    allBtn.textContent = filtering ? 'Chọn các từ đang hiện' : 'Chọn tất cả';
    noneBtn.textContent = filtering ? 'Bỏ chọn các từ đang hiện' : 'Bỏ chọn tất cả';
    shownNote.textContent = show.size ? (filtering ? `Hiện ${show.size} / ${verbs.length} động từ` : '') : 'Không tìm thấy động từ nào. Thử gõ không dấu hoặc một phần của từ.';
  }
  const search = h('input', {
    type: 'search', class: 'answer-input', placeholder: 'Tìm động từ: être, ăn, vais…', 'aria-label': 'Tìm động từ cần chọn',
    autocomplete: 'off', autocapitalize: 'off', spellcheck: 'false', 'data-testid': 'verb-pick-search',
    oninput: (e) => { query = e.target.value; applyFilter(); },
  });
  function setAll(on) {
    const show = visible();
    for (const b of boxes) {
      if (!show.has(b.v.id)) continue;
      b.cb.checked = on; on ? chosen.add(b.v.id) : chosen.delete(b.v.id);
    }
    update();
  }
  allBtn.addEventListener('click', () => setAll(true));
  noneBtn.addEventListener('click', () => setAll(false));
  function run() {
    const ids = verbs.filter((v) => chosen.has(v.id)).map((v) => v.id);
    const tids = tenses.filter((t) => chosenT.has(t.id)).map((t) => t.id);
    if (storage()) { saveFocus(storage(), ids); saveTenseFocus(storage(), tids); }
    const picked = exercisesFor(pool, ids, tids);
    const go = () => startSession(root, {
      queue: shuffle(picked).slice(0, SESSION_SIZE), title: TITLES.verb,
      back: { href: '#/study', label: '← Học', summary: 'Về trang Học' },
      again: go,
    });
    go();
  }
  start.addEventListener('click', run);
  update();
  applyFilter();
  root.replaceChildren(h('div', { class: 'content' },
    h('a', { href: '#/verbs' }, '← Bảng chia động từ'),
    h('h1', {}, 'Luyện chia động từ'),
    h('p', { class: 'muted' }, 'Tích thì và những động từ bạn đang cần học. App chỉ ra câu hỏi thuộc các thì và động từ này.'),
    h('h2', {}, 'Thì'),
    h('section', { class: 'card pick-grid' }, tenseBoxes),
    h('h2', {}, 'Động từ'),
    h('p', { class: 'muted' }, 'Nhóm trình độ:'), picker.node,
    search,
    h('div', { class: 'row' }, allBtn, noneBtn),
    shownNote,
    h('section', { class: 'card pick-grid' }, boxes.map((b) => b.label)),
    info,
    h('div', { class: 'row' }, start)));
}

// Một phiên luyện tập với danh sách câu có sẵn: dùng chung cho luyện thường và luyện lại câu sai.
export function startSession(root, { queue, title, back, again }) {
  // Khi đang đứng đúng địa chỉ của trang quay về, bấm liên kết không đổi hash nên phải vẽ lại trực tiếp (back.onClick).
  const goBack = back.onClick ? (e) => { e.preventDefault(); back.onClick(); } : undefined;
  const run = { i: 0, results: [], saveError: false, sessionId: Date.now().toString(36) + Math.random().toString(36).slice(2, 6) };

  function showQuestion() {
    const ex = queue[run.i];
    const isLast = run.i === queue.length - 1;
    let checked = false;

    const input = h('input', {
      id: 'answer', class: 'answer-input', type: 'text', lang: 'fr', enterkeyhint: 'done',
      autocapitalize: 'off', autocomplete: 'off', autocorrect: 'off', spellcheck: 'false', 'aria-label': 'Câu trả lời',
    });
    const feedback = h('div', { role: 'status', 'aria-live': 'polite' });
    const checkBtn = h('button', { class: 'primary', type: 'button' }, 'Kiểm tra');
    const aiSlot = h('div');
    const nextBtn = h('button', { class: 'primary', type: 'button', hidden: true }, isLast ? 'Xem kết quả' : 'Tiếp');

    async function check() {
      if (checked) return;
      const res = grade(ex, input.value);
      if (res.status === 'empty') {
        feedback.replaceChildren(h('div', { class: 'notice warn' }, 'Hãy nhập câu trả lời.'));
        return;
      }
      checked = true;
      input.readOnly = true;
      try { await recordAnswer(ex.id, res.score > 0); } catch { run.saveError = true; }
      try { await recordMistake(ex, res, input.value, run.sessionId); } catch { run.saveError = true; }
      run.results.push({ ex, res, given: input.value });
      feedback.replaceChildren(feedbackBox(ex, res, input.value));
      aiSlot.replaceChildren(askAiBox(() => exercisePrompt(ex, res, input.value), 'Hỏi AI về câu này'));
      checkBtn.hidden = true;
      nextBtn.hidden = false;
      nextBtn.focus();
    }
    function next() {
      run.i++;
      run.i < queue.length ? showQuestion() : showSummary();
    }

    checkBtn.addEventListener('click', check);
    nextBtn.addEventListener('click', next);
    input.addEventListener('keydown', (e) => {
      if (e.key === 'Enter') { e.preventDefault(); checked ? next() : check(); }
    });

    stopAudio(); // sang câu mới thì dừng bản thu của câu trước
    root.replaceChildren(h('div', { class: 'content' },
      h('a', { href: back.href, onclick: goBack }, back.label),
      h('p', { class: 'muted' }, `${title} · câu ${run.i + 1}/${queue.length}`),
      h('section', { class: 'card', 'data-ex-id': ex.id },
        h('p', {}, ex.prompt_vi),
        ex.audio ? h('p', {}, audioButton(ex.audio, 'Nghe câu hỏi')) : null,
        ex.text && h('p', { class: 'big', 'data-testid': 'text' }, ex.text),
        ex.hint_vi && h('p', { class: 'muted' }, 'Nghĩa: ' + ex.hint_vi),
        input),
      feedback,
      h('div', { class: 'row' }, checkBtn, nextBtn),
      aiSlot));
    input.focus();
  }

  // Bài làm của người học, ký tự sai (hoặc thiếu, hiện là "_") được tô đỏ.
  function givenDiff(ex, given) {
    const segs = markDiff(given, ex.answers);
    if (!segs.length) return null;
    return h('p', { 'data-testid': 'given-diff' }, 'Bài của bạn: ',
      segs.map((g) => g.bad ? h('span', { class: 'diff-bad', 'data-bad': '' }, g.t) : g.t));
  }

  function feedbackBox(ex, res, given) {
    const listen = ttsAvailable() ? h('button', { type: 'button', onclick: () => speak(ex.speak) }, 'Nghe') : null;
    if (res.status === 'correct') {
      return h('div', { class: 'notice good' }, h('strong', {}, 'Chính xác! (1 điểm)'), ex.explain && h('p', {}, rich(ex.explain)), listen);
    }
    if (res.status === 'accent') {
      return h('div', { class: 'notice warn' }, h('strong', {}, 'Gần đúng, sai dấu (0,5 điểm)'), h('p', {}, res.message), givenDiff(ex, given), ex.explain && h('p', {}, rich(ex.explain)), listen);
    }
    return h('div', { class: 'notice bad' },
      h('strong', {}, `Chưa đúng (${CATEGORY_VI[res.category] || 'sai'})`),
      res.message && h('p', {}, res.message),
      givenDiff(ex, given),
      h('p', {}, 'Đáp án: ', h('strong', {}, res.expected)),
      ex.explain && h('p', {}, rich(ex.explain)), listen);
  }

  function showSummary() {
    const total = run.results.reduce((s, r) => s + r.res.score, 0);
    const missed = run.results.filter((r) => r.res.score < 1);
    root.replaceChildren(h('div', { class: 'content' },
      h('h1', {}, 'Kết quả'),
      h('section', { class: 'card' },
        h('p', { class: 'big', 'data-testid': 'score' }, `${String(total).replace('.', ',')}/${queue.length} điểm`),
        run.saveError && h('div', { class: 'notice bad' }, 'Có lỗi khi lưu tiến độ. Hãy kiểm tra ở Cài đặt.'),
        missed.length > 0 && h('div', {},
          h('h2', {}, 'Cần xem lại'),
          h('ul', {}, missed.map((r) => h('li', {}, `${r.ex.text || r.ex.prompt_vi} → ${r.res.expected}`))))),
      h('div', { class: 'row' },
        h('button', { class: 'primary', type: 'button', onclick: again }, 'Luyện tiếp'),
        h('a', { class: 'btn', href: back.href, onclick: goBack }, back.summary))));
  }

  showQuestion();
}
