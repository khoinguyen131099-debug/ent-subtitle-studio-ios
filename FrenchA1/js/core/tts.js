// Phát âm bằng giọng có sẵn của thiết bị (đã kiểm tra offline ở Step 0.1).
// Chỉ gọi speak() từ thao tác bấm của người dùng. "canceled"/"interrupted" là bình thường, không phải lỗi.
import { frenchVoices, chooseVoice, loadPrefs, savePrefs, sanitize } from './tts-prefs.js';

const supported = typeof window !== 'undefined' && 'speechSynthesis' in window;

function store() {
  try { return window.localStorage; } catch { return null; }
}

let prefs = store() ? loadPrefs(store()) : sanitize(null);

export function getPrefs() { return { ...prefs }; }

export function setPrefs(next) {
  prefs = sanitize({ ...prefs, ...next });
  if (store()) savePrefs(store(), prefs);
  return getPrefs();
}

export function listFrenchVoices() {
  return supported ? frenchVoices(speechSynthesis.getVoices()) : [];
}

export function ttsAvailable() {
  return supported;
}

export function hasFrenchVoice() {
  return supported && listFrenchVoices().length > 0;
}

export function speak(text) {
  if (!supported || !text) return false;
  speechSynthesis.cancel();
  const u = new SpeechSynthesisUtterance(text);
  const voice = chooseVoice(speechSynthesis.getVoices(), prefs);
  u.lang = voice ? voice.lang : 'fr-FR';
  if (voice) u.voice = voice;
  u.rate = prefs.rate;
  speechSynthesis.speak(u);
  return true;
}

if (supported) {
  // Danh sách giọng nạp bất đồng bộ trên một số trình duyệt.
  speechSynthesis.addEventListener('voiceschanged', () => {});
  speechSynthesis.getVoices();
}
