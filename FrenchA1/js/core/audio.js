// Phát audio thật (bản thu) của Leçon: một bộ phát dùng chung, bấm clip khác thì clip cũ dừng, đổi trang thì dừng.
// Clip nằm trong app/audio/; trường "audio" trong nội dung là đường dẫn tương đối trong thư mục đó (ví dụ "a1/l05/t03-02.mp3").
// Service worker lưu clip khi nghe lần đầu; "Tải âm thanh" lưu trước cả bài để nghe khi không có mạng.
import { stepExercises } from './lessons.js';

export const AUDIO_CACHE = 'fa1-audio'; // phải trùng AUDIO_CACHE trong sw.js

export function audioUrl(path) {
  const base = typeof document !== 'undefined' ? document.baseURI : location.href;
  return new URL('audio/' + String(path).replace(/^\/+/, ''), base).href;
}

// Mọi đường dẫn audio của một Leçon: từ mới, hội thoại, ví dụ của các bước, và bài tập của các bước luyện tập. Không trùng.
export function lessonAudioPaths(lesson, exercises = []) {
  const out = new Set();
  for (const s of lesson.steps || []) {
    for (const k of ['words', 'lines', 'examples']) for (const it of s[k] || []) if (it.audio) out.add(it.audio);
    if (s.audio) out.add(s.audio);
    for (const a of s.audios || []) if (a.audio) out.add(a.audio);
    for (const e of stepExercises(exercises, s.practice)) if (e.audio) out.add(e.audio);
  }
  return [...out];
}

let el = null;
let current = null; // { path, onState, onTime }

function finish(state) {
  const c = current;
  current = null;
  if (c) { c.onState(state); if (c.onTime) c.onTime(0, 0); }
}

export function stopAudio() {
  if (el) el.pause();
  finish('idle');
}

function timeNow() {
  if (current && current.onTime && el) current.onTime(el.currentTime || 0, Number.isFinite(el.duration) ? el.duration : 0);
}

// Bấm lần đầu: phát. Bấm lại đúng clip đang phát: dừng (hoặc, với opts.pause, tạm dừng rồi bấm tiếp để nghe tiếp).
// onState nhận 'loading' | 'playing' | 'paused' | 'idle' | 'error'. opts.onTime(giây, tổng) được gọi khi đang phát để vẽ thanh tiến trình.
// opts.startAt (0..1) là vị trí bắt đầu theo tỉ lệ clip, dùng khi người nghe kéo thanh trước khi bấm phát.
export function toggleAudio(path, onState = () => {}, opts = {}) {
  const { onTime = null, pause = false, startAt = 0 } = opts;
  if (current && current.path === path) {
    if (pause) {
      if (el.paused) { el.play().catch(() => {}); current.onState('playing'); } else { el.pause(); current.onState('paused'); }
      return;
    }
    stopAudio();
    return;
  }
  stopAudio();
  if (!el) {
    el = new Audio();
    el.preload = 'auto';
    el.addEventListener('ended', () => finish('idle'));
    el.addEventListener('error', () => finish('error'));
    el.addEventListener('timeupdate', timeNow);
    el.addEventListener('durationchange', timeNow);
  }
  const me = { path, onState, onTime };
  current = me;
  onState('loading');
  el.src = audioUrl(path);
  if (startAt > 0) {
    el.addEventListener('loadedmetadata', () => {
      if (current === me && Number.isFinite(el.duration)) el.currentTime = Math.min(startAt, 0.999) * el.duration;
    }, { once: true });
  }
  el.play().then(() => { if (current === me) onState('playing'); }).catch(() => { if (current === me) finish('error'); });
}

// Tua đến vị trí frac (0..1) của clip. Clip đang phát hoặc tạm dừng thì nhảy tại chỗ; chưa phát thì bắt đầu phát từ vị trí đó.
export function seekAudio(path, frac, onState = () => {}, opts = {}) {
  const f = Math.max(0, Math.min(1, Number(frac) || 0));
  if (current && current.path === path) {
    if (Number.isFinite(el.duration) && el.duration > 0) { el.currentTime = f * el.duration; timeNow(); }
    return;
  }
  toggleAudio(path, onState, { ...opts, startAt: f });
}

// Nhảy tới hoặc lui delta giây trong clip đang phát hoặc tạm dừng (không vượt đầu và cuối clip). Trả về true nếu nhảy được.
export function skipAudio(path, delta) {
  if (!current || current.path !== path || !el) return false;
  const d = Number.isFinite(el.duration) ? el.duration : Infinity;
  el.currentTime = Math.max(0, Math.min(d - 0.05, (el.currentTime || 0) + delta));
  timeNow();
  return true;
}

if (typeof window !== 'undefined') window.addEventListener('hashchange', stopAudio);

// Tải sẵn các clip (bỏ qua clip đã có). onProgress(đã xong, tổng, số lỗi). Trả về { total, failed }.
export async function downloadAudio(paths, onProgress = () => {}) {
  const list = [...new Set(paths)];
  if (typeof caches === 'undefined') throw new Error('Trình duyệt này không hỗ trợ lưu để nghe offline.');
  const cache = await caches.open(AUDIO_CACHE);
  let done = 0, failed = 0;
  for (const p of list) {
    const url = audioUrl(p);
    try {
      if (!(await cache.match(url))) {
        const res = await fetch(url);
        if (res.status === 200) await cache.put(url, res); else failed++;
      }
    } catch { failed++; }
    onProgress(++done, list.length, failed);
  }
  return { total: list.length, failed };
}

// Số clip đã được lưu (để hiện "đã tải 5/12").
export async function cachedCount(paths) {
  if (typeof caches === 'undefined') return 0;
  const cache = await caches.open(AUDIO_CACHE);
  let n = 0;
  for (const p of new Set(paths)) if (await cache.match(audioUrl(p))) n++;
  return n;
}
