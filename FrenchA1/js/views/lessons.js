// Tab Leçon: chọn bài, rồi thầy dẫn từng bước (nói, từ mới, hội thoại, ngữ pháp, luyện tập, tổng kết).
import { h } from '../ui/dom.js';
import { rich } from '../ui/rich.js';
import { speak, ttsAvailable } from '../core/tts.js';
import { loadProgress, doneCount, isDone, nextStep, markDone, resetLesson, stepExercises, lessonPrompt, stepKind, STEP_KINDS } from '../core/lessons.js';
import { sentenceExercises } from '../core/exercises.js';
import { startSession } from './practice.js';
import { shuffle } from './flashcards.js';
import { openAI } from './ai-chat.js';
import { audioButton, audioPlayer } from '../ui/audio-btn.js';
import { lessonAudioPaths, downloadAudio, cachedCount } from '../core/audio.js';
import { sortLessons, searchLessons } from '../core/grammar-lessons.js';
import { foldText } from '../core/search.js';

const SESSION_SIZE = 10;
const storage = () => { try { return window.localStorage; } catch { return null; } };
const prog = () => { const s = storage(); return s ? loadProgress(s) : {}; };

function listen(text) {
  return ttsAvailable() ? h('button', { type: 'button', class: 'small', 'aria-label': 'Nghe ' + text, onclick: () => speak(text) }, 'Nghe') : null;
}

function lessons(state) { return state.content ? sortLessons(state.content.items({ type: 'lessons' })) : []; }

export function renderLessons(root, state, params = []) {
  const list = lessons(state);
  const lesson = params[0] && list.find((l) => l.id === params[0]);
  if (!lesson) return renderList(root, state, list);
  const n = Number.parseInt(params[1], 10);
  const i = Number.isInteger(n) && n >= 1 && n <= lesson.steps.length ? n - 1 : -1;
  return i < 0 ? renderOverview(root, state, lesson) : renderStep(root, state, lesson, i);
}

let listQuery = ''; // chữ đang gõ ở ô tìm Leçon, giữ khi quay lại danh sách

function renderList(root, state, list) {
  const p = prog();
  const grid = h('div', { class: 'grid', 'data-testid': 'lesson-list' });
  const count = h('p', { class: 'muted', 'aria-live': 'polite', 'data-testid': 'lesson-count' });
  const input = h('input', { type: 'search', class: 'answer-input', placeholder: 'Tìm Leçon (gõ số hoặc từ khóa, ví dụ 10 hoặc hỏi đường)', 'aria-label': 'Tìm Leçon', 'data-testid': 'lesson-search', value: listQuery, autocomplete: 'off' });
  const draw = () => {
    const shown = searchLessons(list, listQuery, foldText);
    count.textContent = `${shown.length} / ${list.length} Leçon`;
    grid.replaceChildren(...(shown.length ? shown.map((l) => {
      const d = doneCount(p, l), t = l.steps.length;
      return h('a', { class: 'tile', href: '#/lessons/' + l.id, 'data-testid': 'lesson-tile' },
        h('strong', {}, l.title_vi), h('span', { class: 'muted' }, l.title_fr),
        h('span', { class: 'muted' }, d >= t ? `Đã xong ${t}/${t} bước` : d ? `Đang học: ${d}/${t} bước` : `${t} bước${l.minutes ? ' · khoảng ' + l.minutes + ' phút' : ''}`));
    }) : [h('p', { class: 'muted', 'data-testid': 'lesson-nomatch' }, 'Không có Leçon nào khớp. Thử gõ số bài hoặc từ khóa khác.')]));
  };
  input.addEventListener('input', () => { listQuery = input.value; draw(); });
  draw();
  root.replaceChildren(h('div', { class: 'content' },
    h('h1', {}, 'Leçon'),
    h('p', { class: 'muted' }, 'Chọn một bài, xếp từ bài bé đến bài lớn. Thầy sẽ dẫn bạn từng bước: nghe thầy nói, học từ mới, xem hội thoại, hiểu ngữ pháp rồi luyện tập.'),
    list.length ? h('div', {}, input, count, grid) : h('div', { class: 'card', 'data-testid': 'lesson-empty' }, h('p', {}, 'Chưa có Leçon nào. Hãy gửi tài liệu Leçon cho Claude Code; mỗi Leçon sẽ xuất hiện ở đây.'))));
}

const stepFilter = new Map(); // id Leçon → các đề mục đang lọc (giữ trong phiên, không lưu)

// "Lộ trình N bước": bấm tiêu đề để mở bảng lọc theo đề mục (làm quen, từ vựng, ngữ pháp, luyện tập, nghe, ôn…). Số thứ tự giữ nguyên số bước thật.
function stepsSection(lesson, p) {
  const t = lesson.steps.length;
  const kindOf = lesson.steps.map(stepKind);
  const counts = new Map();
  for (const k of kindOf) counts.set(k, (counts.get(k) || 0) + 1);
  const kinds = [...STEP_KINDS, 'Khác'].filter((k) => counts.has(k));
  let sel = (stepFilter.get(lesson.id) || []).filter((k) => counts.has(k));
  let open = false;
  const toggle = h('button', { type: 'button', class: 'steps-toggle', 'aria-expanded': 'false', 'aria-controls': 'step-filter-' + lesson.id, 'data-testid': 'step-filter-toggle' });
  const clear = h('button', { type: 'button', class: 'chip', 'data-testid': 'step-filter-clear' }, 'Bỏ lọc');
  const chips = h('div', { class: 'chips', id: 'step-filter-' + lesson.id, role: 'group', 'aria-label': 'Lọc các bước theo đề mục (chọn được nhiều)', 'data-testid': 'step-filter-list' });
  const list = h('ol', { class: 'lesson-steps', 'data-testid': 'lesson-steps' });
  const draw = () => {
    const shown = lesson.steps.map((s, k) => k).filter((k) => !sel.length || sel.includes(kindOf[k]));
    toggle.textContent = (sel.length ? `Lộ trình: ${shown.length}/${t} bước (${sel.join(', ')})` : `Lộ trình ${t} bước`) + (open ? ' ▴' : ' ▾');
    toggle.setAttribute('aria-expanded', String(open));
    chips.hidden = !open;
    clear.hidden = !open || !sel.length;
    chips.replaceChildren(...kinds.map((k) => {
      const on = sel.includes(k);
      return h('button', { type: 'button', class: 'chip' + (on ? ' on' : ''), 'aria-pressed': String(on), 'data-kind': k,
        onclick: () => { sel = on ? sel.filter((x) => x !== k) : [...sel, k]; stepFilter.set(lesson.id, sel); draw(); } }, `${k} · ${counts.get(k)}`);
    }), clear);
    list.replaceChildren(...shown.map((k) => h('li', { value: String(k + 1), 'data-kind': kindOf[k] },
      h('a', { href: `#/lessons/${lesson.id}/${k + 1}` }, lesson.steps[k].title), isDone(p, lesson, lesson.steps[k].id) ? h('span', { class: 'lesson-done' }, ' ✓') : null)));
  };
  toggle.addEventListener('click', () => { open = !open; draw(); });
  clear.addEventListener('click', () => { sel = []; stepFilter.set(lesson.id, sel); draw(); });
  draw();
  return h('section', { class: 'card' }, h('h2', {}, toggle), chips, list);
}

function renderOverview(root, state, lesson) {
  const p = prog(), d = doneCount(p, lesson), t = lesson.steps.length, next = nextStep(p, lesson);
  root.replaceChildren(h('div', { class: 'content' },
    h('a', { href: '#/lessons' }, '← Chọn Leçon'),
    h('h1', {}, lesson.title_vi), h('p', { class: 'muted' }, lesson.title_fr),
    h('section', { class: 'card' },
      lesson.summary && h('p', {}, rich(lesson.summary)),
      lesson.goals && lesson.goals.length && h('div', {}, h('h2', {}, 'Học xong bài này bạn sẽ:'), h('ul', {}, lesson.goals.map((g) => h('li', {}, rich(g)))))),
    audioDownload(lesson, state),
    stepsSection(lesson, p),
    h('div', { class: 'row' },
      h('a', { class: 'btn primary', href: `#/lessons/${lesson.id}/${next + 1}`, 'data-testid': 'lesson-start' }, d >= t ? 'Học lại từ đầu' : d ? `Tiếp tục: bước ${next + 1}` : 'Bắt đầu học'),
      d ? h('button', { type: 'button', 'data-testid': 'lesson-reset', onclick: () => { const s = storage(); if (s) resetLesson(s, lesson); renderOverview(root, state, lesson); } }, 'Xóa tiến độ bài này') : null)));
}

// Nút "Tải âm thanh của bài này" ở trang tổng quan: chỉ hiện khi Leçon có audio.
function audioDownload(lesson, state) {
  const paths = lessonAudioPaths(lesson, state.content.items({ type: 'exercises' }));
  if (!paths.length) return null;
  const msg = h('span', { class: 'muted', 'aria-live': 'polite', 'data-testid': 'audio-dl-msg' }, `${paths.length} file âm thanh. Mỗi file được lưu khi nghe lần đầu; bấm tải để nghe được cả khi không có mạng.`);
  const btn = h('button', { type: 'button', 'data-testid': 'audio-dl', onclick: async () => {
    btn.disabled = true;
    try {
      const r = await downloadAudio(paths, (d, n, f) => { msg.textContent = `Đang tải ${d}/${n}${f ? ` (lỗi ${f})` : ''}…`; });
      msg.textContent = r.failed ? `Đã tải ${r.total - r.failed}/${r.total}. Còn ${r.failed} file chưa tải được, thử lại khi có mạng.` : `Đã tải xong ${r.total} file, nghe được khi không có mạng.`;
    } catch (e) { msg.textContent = e.message; }
    btn.disabled = false;
  } }, 'Tải âm thanh của bài này');
  cachedCount(paths).then((n) => { if (n) msg.textContent = `${paths.length} file âm thanh, đã tải ${n}/${paths.length}.`; });
  return h('section', { class: 'card' }, h('h2', {}, 'Âm thanh'), h('p', {}, btn), h('p', {}, msg));
}

function table(t) {
  return h('div', { class: 'table-wrap' }, h('table', {},
    h('thead', {}, h('tr', {}, t.head.map((c) => h('th', {}, rich(c))))),
    h('tbody', {}, t.rows.map((r) => h('tr', {}, r.map((c) => h('td', {}, rich(c))))))));
}

function renderStep(root, state, lesson, i) {
  const s = lesson.steps[i], t = lesson.steps.length, p = prog();
  const go = (k) => { location.hash = `#/lessons/${lesson.id}/${k}`; };
  const next = () => { const st = storage(); if (st) markDone(st, lesson, s.id); if (i + 1 < t) go(i + 2); else location.hash = '#/lessons/' + lesson.id; };
  const topic = s.grammar && state.content.items({ type: 'grammar' }).find((g) => g.id === s.grammar);
  const own = s.practice ? stepExercises(state.content.items({ type: 'exercises' }), s.practice) : [];
  const demos = own.filter((e) => e.demo), pool = sentenceExercises(own);
  const startPractice = () => {
    const run = () => startSession(root, {
      queue: shuffle(pool).slice(0, SESSION_SIZE), title: s.title,
      back: { href: `#/lessons/${lesson.id}/${i + 1}`, label: '← ' + lesson.title_vi, summary: 'Về bước ' + (i + 1) + ' của Leçon', onClick: () => renderStep(root, state, lesson, i) },
      again: run,
    });
    run();
  };
  root.replaceChildren(h('div', { class: 'content', 'data-testid': 'lesson-step' },
    h('a', { href: '#/lessons/' + lesson.id }, '← ' + lesson.title_vi),
    h('p', { class: 'muted', 'data-testid': 'lesson-progress' }, `Bước ${i + 1}/${t}`),
    h('div', { class: 'lesson-bar', role: 'progressbar', 'aria-valuemin': '0', 'aria-valuemax': String(t), 'aria-valuenow': String(i + 1) }, h('span', { style: `width:${Math.round(((i + 1) / t) * 100)}%` })),
    h('h1', {}, s.title),
    s.say && s.say.length ? h('section', { class: 'card lesson-say', 'data-testid': 'lesson-say' }, h('p', { class: 'lesson-who' }, 'Thầy nói'), s.say.map((x) => h('p', {}, rich(x)))) : null,
    s.words && s.words.length ? h('section', { class: 'card', 'data-testid': 'lesson-words' }, h('h2', {}, 'Từ mới'),
      h('ul', { class: 'vlist' }, s.words.map((w) => h('li', { class: 'vitem' },
        h('p', { class: 'vword' }, h('strong', {}, w.fr), ' ', listen(w.fr), w.audio ? [' ', audioButton(w.audio)] : null), h('p', {}, rich(w.vi)), w.note ? h('p', { class: 'muted' }, rich(w.note)) : null)))) : null,
    s.audios && s.audios.length ? h('section', { class: 'card', 'data-testid': 'lesson-audios' }, h('h2', {}, 'Nghe bản thu của sách'),
      s.audios.map((a) => h('div', { class: 'audio-row' }, h('strong', {}, a.label), audioPlayer(a.audio, a.label)))) : null,
    s.lines && s.lines.length ? h('section', { class: 'card', 'data-testid': 'lesson-dialogue' }, h('h2', {}, 'Hội thoại'),
      s.lines.map((l) => h('p', {}, h('strong', {}, l.who + ': '), l.fr, ' ', listen(l.fr), l.audio ? [' ', audioButton(l.audio)] : null, h('br'), h('span', { class: 'muted' }, rich(l.vi))))) : null,
    s.audio ? h('section', { class: 'card' }, h('h2', {}, 'Nghe'), h('div', { class: 'audio-row' }, audioPlayer(s.audio, 'Nghe cả đoạn'))) : null,
    s.table ? h('section', { class: 'card' }, table(s.table)) : null,
    s.examples && s.examples.length ? h('section', { class: 'card' }, h('h2', {}, 'Ví dụ'),
      h('ul', { class: 'examples' }, s.examples.map((e) => h('li', {}, h('strong', {}, e.fr), ' ', listen(e.fr), e.audio ? [' ', audioButton(e.audio)] : null, h('br'), h('span', { class: 'muted' }, rich(e.vi)))))) : null,
    s.checklist && s.checklist.length ? h('section', { class: 'card', 'data-testid': 'lesson-checklist' }, h('h2', {}, 'Tự kiểm tra'), h('ul', {}, s.checklist.map((c) => h('li', {}, rich(c))))) : null,
    topic ? h('p', {}, h('a', { class: 'btn', href: '#/grammar/' + topic.id, 'data-testid': 'lesson-grammar-link' }, 'Đọc đầy đủ: ' + topic.title_vi)) : null,
    demos.length ? h('section', { class: 'card' }, h('h2', {}, 'Ví dụ mẫu'),
      h('ol', { class: 'demos' }, demos.map((d) => h('li', {}, h('p', {}, rich(d.prompt_vi)), h('p', {}, 'Đáp án: ', h('strong', {}, d.answers[0])), h('p', { class: 'muted' }, rich(d.explain)))))) : null,
    pool.length ? h('div', { class: 'row' }, h('button', { class: 'primary', type: 'button', 'data-testid': 'lesson-practice', onclick: startPractice }, `Làm bài tập (${pool.length} câu)`)) : null,
    h('div', { class: 'row lesson-nav' },
      i > 0 ? h('button', { type: 'button', 'data-testid': 'lesson-prev', onclick: () => go(i) }, '← Bước trước') : null,
      h('button', { class: 'primary', type: 'button', 'data-testid': 'lesson-next', onclick: next }, i + 1 < t ? 'Đã hiểu, bước tiếp →' : 'Hoàn thành Leçon'),
      h('button', { type: 'button', 'data-testid': 'lesson-ask', onclick: () => openAI({ prompt: lessonPrompt(lesson, i) }) }, 'Hỏi thầy'))));
}
