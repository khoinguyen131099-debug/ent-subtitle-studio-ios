// Nút phát bản thu thật (khác nút "Nghe" đọc bằng giọng máy). Hiện biểu tượng loa; đang phát thì thành nút dừng.
import { h } from './dom.js';
import { toggleAudio, seekAudio, skipAudio } from '../core/audio.js';

const NS = 'http://www.w3.org/2000/svg';
function icon(kind) {
  const svg = document.createElementNS(NS, 'svg');
  for (const [k, v] of Object.entries({ viewBox: '0 0 24 24', width: '18', height: '18', fill: 'currentColor', 'aria-hidden': 'true' })) svg.setAttribute(k, v);
  const p = document.createElementNS(NS, 'path');
  p.setAttribute('d', kind === 'stop' ? 'M6 6h12v12H6z' : kind === 'pause' ? 'M6 5h4v14H6zm8 0h4v14h-4z' : kind === 'wait' ? 'M12 4a8 8 0 1 0 8 8h-2.4A5.6 5.6 0 1 1 12 6.4z' : 'M8 5v14l11-7z');
  svg.append(p);
  return svg;
}

const LABEL = { idle: 'Nghe bản thu', loading: 'Đang tải…', playing: 'Dừng', error: 'Chưa tải được (cần mạng lần đầu)' };

export function audioButton(path, label = 'Nghe bản thu') {
  const btn = h('button', { type: 'button', class: 'small audio-btn', 'data-testid': 'audio-btn', 'data-audio': path, 'aria-label': label, title: label });
  let timer = 0;
  const set = (state) => {
    clearTimeout(timer);
    btn.replaceChildren(icon(state === 'playing' ? 'stop' : state === 'loading' ? 'wait' : 'play'), h('span', {}, state === 'idle' ? 'Bản thu' : LABEL[state]));
    btn.dataset.state = state;
    btn.setAttribute('aria-label', state === 'idle' ? label : LABEL[state]);
    if (state === 'error') timer = setTimeout(() => set('idle'), 3500);
  };
  set('idle');
  btn.addEventListener('click', () => toggleAudio(path, set));
  return btn;
}

// Bộ phát có thanh tiến trình: nút phát/tạm dừng, thanh kéo để tua, thời gian đã nghe / tổng. Dùng cho các track dài của sách.
const PLABEL = { idle: 'Nghe', loading: 'Đang tải…', playing: 'Tạm dừng', paused: 'Nghe tiếp', error: 'Chưa tải được (cần mạng lần đầu)' };
const mmss = (t) => { const x = Math.max(0, Math.floor(t || 0)); return Math.floor(x / 60) + ':' + String(x % 60).padStart(2, '0'); };

export function audioPlayer(path, label = 'Nghe bản thu') {
  const btn = h('button', { type: 'button', class: 'small audio-btn', 'data-testid': 'audio-btn', 'data-audio': path, 'aria-label': label, title: label });
  const bar = h('input', { type: 'range', class: 'audio-seek', 'data-testid': 'audio-seek', min: '0', max: '1000', step: '1', value: '0', 'aria-label': 'Tua audio: ' + label });
  const time = h('span', { class: 'audio-time', 'data-testid': 'audio-time' }, '0:00');
  const back = h('button', { type: 'button', class: 'small audio-skip', 'data-testid': 'audio-back', 'aria-label': 'Lùi 3 giây', title: 'Lùi 3 giây' }, '↺ 3s');
  const fwd = h('button', { type: 'button', class: 'small audio-skip', 'data-testid': 'audio-fwd', 'aria-label': 'Tiến 3 giây', title: 'Tiến 3 giây' }, '3s ↻');
  const wrap = h('div', { class: 'audio-player' }, h('div', { class: 'audio-ctrl' }, btn, back, fwd), h('div', { class: 'audio-track' }, bar, time));
  let timer = 0, dragging = false, dur = 0;
  const onTime = (t, d) => {
    dur = d || dur;
    if (dragging) return;
    bar.value = d > 0 ? String(Math.round((t / d) * 1000)) : '0';
    time.textContent = d > 0 ? mmss(t) + ' / ' + mmss(d) : mmss(t);
  };
  const set = (state) => {
    clearTimeout(timer);
    btn.replaceChildren(icon(state === 'playing' ? 'pause' : state === 'loading' ? 'wait' : 'play'), h('span', {}, PLABEL[state]));
    btn.dataset.state = state;
    wrap.dataset.state = state;
    btn.setAttribute('aria-label', state === 'idle' ? label : PLABEL[state]);
    back.disabled = fwd.disabled = state === 'idle' || state === 'error' || state === 'loading';
    if (state === 'idle') { dragging = false; bar.value = '0'; time.textContent = '0:00'; }
    if (state === 'error') timer = setTimeout(() => set('idle'), 3500);
  };
  set('idle');
  const opts = { onTime, pause: true };
  btn.addEventListener('click', () => toggleAudio(path, set, opts));
  back.addEventListener('click', () => skipAudio(path, -3));
  fwd.addEventListener('click', () => skipAudio(path, 3));
  bar.addEventListener('input', () => { dragging = true; if (dur > 0) time.textContent = mmss((bar.value / 1000) * dur) + ' / ' + mmss(dur); });
  bar.addEventListener('change', () => { dragging = false; seekAudio(path, bar.value / 1000, set, opts); });
  return wrap;
}
