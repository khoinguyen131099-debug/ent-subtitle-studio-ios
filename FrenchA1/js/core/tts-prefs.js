// Tùy chọn giọng đọc: hàm thuần, không đụng DOM. Lưu theo từng máy (giọng của iPad khác iPhone) trong localStorage.
export const TTS_KEY = 'french-a1-tts';
// Các mốc tốc độ của thanh trượt (1 = tốc độ bình thường của giọng đọc).
export const RATE_STOPS = [0.5, 0.75, 1, 1.25, 1.5, 1.75, 2];
export const DEFAULT_RATE = 1;

// Số thập phân kiểu Việt: 0,75
export const rateLabel = (r) => String(r).replace('.', ',');

// Giá trị tốc độ -> chỉ số mốc gần nhất (lưu bản cũ như 0.9 sẽ về mốc gần nhất).
export function nearestRateIndex(rate) {
  const n = Number(rate);
  if (!Number.isFinite(n)) return RATE_STOPS.indexOf(DEFAULT_RATE);
  let best = 0;
  RATE_STOPS.forEach((v, i) => { if (Math.abs(v - n) < Math.abs(RATE_STOPS[best] - n)) best = i; });
  return best;
}

const norm = (lang) => String(lang || '').replace('_', '-');

export function frenchVoices(voices) {
  return (voices || []).filter((v) => /^fr/i.test(norm(v.lang)));
}

// Giọng tự động: ưu tiên giọng cài trên máy (chạy offline), rồi fr-FR.
const score = (v) => (v.localService ? 2 : 0) + (/^fr-fr$/i.test(norm(v.lang)) ? 1 : 0);
export function autoVoice(voices) {
  return frenchVoices(voices).sort((a, b) => score(b) - score(a))[0] || null;
}

// Giọng đã chọn nếu còn trên máy; nếu không còn thì quay về giọng tự động.
export function chooseVoice(voices, prefs) {
  const list = frenchVoices(voices);
  const picked = prefs && prefs.voiceURI ? list.find((v) => v.voiceURI === prefs.voiceURI) : null;
  return picked || autoVoice(voices);
}

export function sanitize(p) {
  const raw = p && p.rate;
  const rate = typeof raw === 'number' && Number.isFinite(raw) ? RATE_STOPS[nearestRateIndex(raw)] : DEFAULT_RATE;
  const voiceURI = p && typeof p.voiceURI === 'string' && p.voiceURI ? p.voiceURI : null;
  return { voiceURI, rate };
}

export function loadPrefs(storage) {
  try { return sanitize(JSON.parse(storage.getItem(TTS_KEY))); } catch { return sanitize(null); }
}

export function savePrefs(storage, prefs) {
  try { storage.setItem(TTS_KEY, JSON.stringify(sanitize(prefs))); return true; } catch { return false; }
}
