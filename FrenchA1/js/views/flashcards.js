import { h } from '../ui/dom.js';
import { vocabDetails } from '../core/user-content.js';
import { recordAnswer } from '../core/progress.js';
import { withArticle } from '../core/exercises.js';
import { speak, ttsAvailable, hasFrenchVoice } from '../core/tts.js';
import { askAiBox } from './ask-ai.js';
import { vocabPrompt } from '../core/ask-ai.js';
import { levelPicker } from './level-chips.js';
import { filterLevels } from '../core/level-filter.js';
import { searchVocab, filterPos, POS_VI } from '../core/vocab-filter.js';
import { posPicker } from './pos-chips.js';
import { takeVocabFocus } from '../core/search.js';

const SESSION_SIZE = 20;

export function shuffle(list) {
  const a = [...list];
  for (let i = a.length - 1; i > 0; i--) {
    const j = Math.floor(Math.random() * (i + 1));
    [a[i], a[j]] = [a[j], a[i]];
  }
  return a;
}

const label = (v) => (v.article ? withArticle(v.elision ? "l'" : v.article, v.fr) : v.fr);
const GENDER = { m: 'giống đực', f: 'giống cái' };

function listenButton(text) {
  return ttsAvailable() ? h('button', { type: 'button', onclick: () => speak(text) }, 'Nghe') : null;
}

// Hai cách xem từ vựng: "cards" (thẻ lật, mặc định) và "list" (danh sách có tìm kiếm). Nhớ lựa chọn trên máy.
const MODE_KEY = 'french-a1-vocab-mode';
const MODES = [['cards', 'Thẻ'], ['list', 'Danh sách']];

function loadMode() {
  try { return window.localStorage.getItem(MODE_KEY) === 'list' ? 'list' : 'cards'; } catch { return 'cards'; }
}

function saveMode(mode) {
  try { window.localStorage.setItem(MODE_KEY, mode); } catch { /* không lưu được thì thôi */ }
}

function modeSwitch(root, state, current) {
  return h('div', { class: 'chips', role: 'group', 'aria-label': 'Cách xem từ vựng', 'data-testid': 'vocab-mode' },
    MODES.map(([id, text]) => h('button', {
      type: 'button', class: 'chip' + (id === current ? ' on' : ''), 'aria-pressed': String(id === current), 'data-mode': id,
      onclick: () => { if (id !== current) { saveMode(id); renderFlashcards(root, state); } },
    }, text)));
}

// focus: { id, query, level } khi người dùng chọn một từ từ ô tìm kiếm chung: lọc theo từ đó và nhấn mạnh nó.
function renderVocabList(root, state, vocab, focus = null) {
  let query = focus ? focus.query : '';
  const picker = levelPicker(vocab, 'vocab', () => { pos.refresh(); draw(); }, { ensure: focus && focus.level });
  const pos = posPicker(() => filterLevels(vocab, picker.state.levels), () => draw(), { showAll: Boolean(focus) });
  const list = h('ul', { class: 'vlist', 'data-testid': 'vocab-list' });
  const count = h('p', { class: 'muted', 'data-testid': 'vocab-count', 'aria-live': 'polite' });
  const input = h('input', {
    type: 'search', class: 'answer-input', placeholder: 'Tìm từ vựng: livre, sách, eau…', 'aria-label': 'Tìm từ vựng',
    autocomplete: 'off', autocapitalize: 'off', spellcheck: 'false', 'data-testid': 'vocab-search',
    oninput: (e) => { query = e.target.value; draw(); },
  });
  input.value = query;
  function draw() {
    const found = searchVocab(filterPos(filterLevels(vocab, picker.state.levels), pos.state.pos), query);
    count.textContent = found.length ? `${found.length} / ${vocab.length} từ` : 'Không tìm thấy từ nào. Thử gõ không dấu hoặc một phần của từ.';
    list.replaceChildren(...found.map((v) => h('li', { class: 'vitem' + (focus && focus.id === v.id ? ' vitem-focus' : ''), 'data-vocab-id': v.id },
      h('p', { class: 'vword' }, h('strong', {}, label(v)), ' ', listenButton(label(v))),
      h('p', {}, v.vi),
      h('p', { class: 'muted' }, [POS_VI[v.pos] || v.pos, v.gender && GENDER[v.gender], v.level + (v.module ? ' · ' + v.module : '')].filter(Boolean).join(' · ')),
      vocabDetails(v).map((t) => h('p', { class: 'muted', 'data-testid': 'vocab-detail' }, t)),
      v.example && h('p', {}, h('em', {}, v.example.fr), ' ', listenButton(v.example.fr), h('br'), h('span', { class: 'muted' }, v.example.vi)))));
  }
  draw();
  root.replaceChildren(h('div', { class: 'content' },
    h('a', { href: '#/study' }, '← Học'),
    h('h1', {}, 'Từ vựng'),
    modeSwitch(root, state, 'list'),
    h('p', { class: 'muted' }, 'Nhóm trình độ:'), picker.node,
    h('p', { class: 'muted' }, 'Loại từ:'), pos.node,
    input, count, list));
}

export function renderFlashcards(root, state) {
  const vocab = state.content ? state.content.items({ type: 'vocab' }) : [];
  if (!vocab.length) {
    root.replaceChildren(h('div', { class: 'content' }, h('h1', {}, 'Thẻ từ vựng'), h('p', {}, 'Chưa có từ vựng.')));
    return;
  }
  const focus = takeVocabFocus(); // từ chọn từ ô tìm kiếm chung: mở danh sách (không đổi chế độ đã lưu) và nhấn mạnh từ đó
  if (focus || loadMode() === 'list') {
    renderVocabList(root, state, vocab, focus);
    const target = focus && root.querySelector(`[data-vocab-id="${CSS.escape(focus.id)}"]`);
    if (target) requestAnimationFrame(() => target.scrollIntoView({ block: 'center' }));
    return;
  }
  // Nhóm trình độ cần học (A1, A2…): bấm đổi nhóm thì bốc lại thẻ từ các nhóm đã chọn.
  const restart = () => { queue = deal(); run = { i: 0, known: [], unknown: [] }; showCard(); };
  const picker = levelPicker(vocab, 'vocab', () => { pos.refresh(); restart(); });
  const pos = posPicker(() => filterLevels(vocab, picker.state.levels), restart);
  const deal = () => shuffle(filterPos(filterLevels(vocab, picker.state.levels), pos.state.pos)).slice(0, SESSION_SIZE);
  const pickerBox = h('div', {}, h('p', { class: 'muted' }, 'Nhóm trình độ cần học:'), picker.node, h('p', { class: 'muted' }, 'Loại từ:'), pos.node);
  let queue = deal();
  let run = { i: 0, known: [], unknown: [] };
  let saveError = false;

  async function answer(card, knew) {
    try { await recordAnswer(card.id, knew); } catch { saveError = true; }
    (knew ? run.known : run.unknown).push(card);
    run.i++;
    run.i < queue.length ? showCard() : showSummary();
  }

  function showCard() {
    const card = queue[run.i];
    let flipped = false;
    const back = h('div', { class: 'fc-back', hidden: true },
      h('p', { class: 'big' }, card.vi),
      card.gender && h('p', { class: 'muted' }, GENDER[card.gender]),
      vocabDetails(card).map((t) => h('p', { class: 'muted', 'data-testid': 'vocab-detail' }, t)),
      card.example && h('p', {}, h('em', {}, card.example.fr), h('br'), h('span', { class: 'muted' }, card.example.vi)),
      card.example && listenButton(card.example.fr),
      askAiBox(() => vocabPrompt(card, label(card)), 'Hỏi AI về từ này'));
    const flipBtn = h('button', { class: 'primary', type: 'button' }, 'Lật thẻ');
    const choices = h('div', { class: 'row', hidden: true },
      h('button', { type: 'button', onclick: () => answer(card, false) }, 'Chưa biết'),
      h('button', { class: 'primary', type: 'button', onclick: () => answer(card, true) }, 'Đã biết'));
    flipBtn.addEventListener('click', () => {
      flipped = !flipped;
      back.hidden = !flipped; choices.hidden = !flipped; flipBtn.hidden = flipped;
    });
    root.replaceChildren(h('div', { class: 'content' },
      h('a', { href: '#/study' }, '← Học'),
      modeSwitch(root, state, 'cards'),
      pickerBox,
      h('p', { class: 'muted' }, `Thẻ ${run.i + 1}/${queue.length}`),
      h('section', { class: 'card fc', 'data-card-id': card.id },
        h('p', { class: 'fc-front' }, label(card)),
        listenButton(label(card)),
        back),
      !hasFrenchVoice() && ttsAvailable() && h('p', { class: 'muted' }, 'Máy chưa có giọng tiếng Pháp. Vào Cài đặt > Trợ năng > Nội dung được đọc > Giọng nói để tải.'),
      flipBtn, choices));
  }

  function showSummary() {
    root.replaceChildren(h('div', { class: 'content' },
      h('h1', {}, 'Xong rồi'),
      h('section', { class: 'card' },
        h('p', { class: 'big' }, `Đã biết ${run.known.length}/${queue.length} từ`),
        saveError && h('div', { class: 'notice bad' }, 'Có lỗi khi lưu tiến độ. Hãy kiểm tra ở Cài đặt.'),
        run.unknown.length > 0 && h('div', {},
          h('h2', {}, 'Cần ôn thêm'),
          h('ul', {}, run.unknown.map((c) => h('li', {}, `${label(c)}: ${c.vi}`))))),
      h('div', { class: 'row' },
        h('button', { class: 'primary', type: 'button', onclick: () => { queue = deal(); run = { i: 0, known: [], unknown: [] }; showCard(); } }, 'Học tiếp'),
        h('a', { class: 'btn', href: '#/study' }, 'Về trang Học'))));
  }

  showCard();
}
