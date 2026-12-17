// Sao lưu/khôi phục thực tế: xuất file, nhập file (gộp an toàn) và hoàn tác lần nhập gần nhất.
// Nhập luôn là GỘP, trong một giao dịch duy nhất, và tự lưu bản chụp trước khi ghi.
import { run, wrap, getMeta, setMeta, getDeviceId, getAll } from './db.js';
import { allProgress } from './progress.js';
import { allMistakes } from './mistakes.js';
import { allUserItems } from './user-items.js';
import { buildBackupText, parseBackup, mergeProgress } from './backup-format.js';

const KEEP_SNAPSHOTS = 3;

// wordsOnly: chỉ từ vựng và động từ người học tự thêm, không có tiến độ học và sổ lỗi.
export async function createBackupText({ wordsOnly = false } = {}) {
  const userItems = await allUserItems();
  if (wordsOnly) return buildBackupText({ progress: [], mistakes: [], userItems, deviceId: await getDeviceId(), scope: 'words' });
  return buildBackupText({ progress: await allProgress(), mistakes: await allMistakes(), userItems, deviceId: await getDeviceId() });
}

function fileName(wordsOnly = false) {
  const d = new Date();
  const p = (n) => String(n).padStart(2, '0');
  return `french-a1-${wordsOnly ? 'words' : 'backup'}-${d.getFullYear()}${p(d.getMonth() + 1)}${p(d.getDate())}-${p(d.getHours())}${p(d.getMinutes())}.json`;
}

const markBackedUp = () => setMeta('lastBackupAt', Date.now());

// Chỉ iPhone/iPad (kể cả iPadOS giả dạng Mac) dùng bảng chia sẻ để lưu vào Tệp/iCloud Drive.
// Máy tính (Windows, macOS, Linux) tải file xuống thẳng, vì bảng chia sẻ của Windows làm người dùng không lưu được file.
export function preferShare(nav = typeof navigator !== 'undefined' ? navigator : {}) {
  const ua = nav.userAgent || '';
  return /iPhone|iPad|iPod/.test(ua) || (nav.platform === 'MacIntel' && (nav.maxTouchPoints || 0) > 1);
}

// Trên iPhone/iPad dùng bảng chia sẻ; nơi khác tải file xuống.
async function shareOrDownload(text, name, type = 'application/json') {
  const file = new File([text], name, { type });
  if (preferShare() && navigator.canShare && navigator.canShare({ files: [file] })) {
    try {
      await navigator.share({ files: [file], title: name });
      return { ok: true, method: 'share', name };
    } catch (err) {
      if (err && err.name === 'AbortError') return { ok: false, cancelled: true };
      // Lỗi khác: rơi xuống cách tải file.
    }
  }
  const url = URL.createObjectURL(file);
  const a = document.createElement('a');
  a.href = url; a.download = name;
  document.body.appendChild(a); a.click(); a.remove();
  setTimeout(() => URL.revokeObjectURL(url), 15000);
  return { ok: true, method: 'download', name };
}

export async function exportBackup({ wordsOnly = false } = {}) {
  const r = await shareOrDownload(await createBackupText({ wordsOnly }), fileName(wordsOnly));
  if (r.ok && !wordsOnly) await markBackedUp(); // sao lưu riêng từ vựng không tính là sao lưu đầy đủ (nhắc sao lưu vẫn giữ)
  return r;
}

// Xuất danh sách từ vựng và động từ (text đã dựng sẵn) thành file JSON; không phải sao lưu, không đổi mốc sao lưu.
export function exportWordList(text) {
  const d = new Date();
  const p = (n) => String(n).padStart(2, '0');
  return shareOrDownload(text, `french-a1-tu-vung-${d.getFullYear()}${p(d.getMonth() + 1)}${p(d.getDate())}-${p(d.getHours())}${p(d.getMinutes())}.json`);
}

// Tải file prompt (văn bản) để đưa cho AI soạn file từ vựng. Không phải sao lưu.
export function exportWordPrompt(text) {
  const d = new Date();
  const p = (n) => String(n).padStart(2, '0');
  return shareOrDownload(text, `french-a1-prompt-tu-moi-${d.getFullYear()}${p(d.getMonth() + 1)}${p(d.getDate())}-${p(d.getHours())}${p(d.getMinutes())}.txt`, 'text/plain');
}

export async function copyBackup() {
  const text = await createBackupText();
  await navigator.clipboard.writeText(text);
  await markBackedUp();
  return { ok: true };
}

// Trả về { ok:false, errors } mà KHÔNG thay đổi gì nếu file không hợp lệ.
export async function importBackupText(text) {
  const parsed = await parseBackup(text);
  if (!parsed.ok) return parsed;
  const incoming = parsed.backup.data.progress;
  const incomingMistakes = parsed.backup.data.mistakes;
  const incomingUser = parsed.backup.data.userItems || [];
  const stats = await run(['progress', 'snapshots', 'mistakes', 'useritems'], 'readwrite', async (progress, snapshots, mistakes, useritems) => {
    const current = await wrap(progress.getAll());
    const currentMistakes = await wrap(mistakes.getAll());
    const currentUser = await wrap(useritems.getAll());
    const mergedUser = mergeProgress(currentUser, incomingUser, 'id');
    const { result, stats: s } = mergeProgress(current, incoming);
    const merged = mergeProgress(currentMistakes, incomingMistakes, 'id');
    await wrap(snapshots.put({ ts: Date.now(), progress: current, mistakes: currentMistakes, userItems: currentUser }));
    for (const rec of result) await wrap(progress.put(rec));
    for (const rec of merged.result) await wrap(mistakes.put(rec));
    for (const rec of mergedUser.result) await wrap(useritems.put(rec));
    const keys = (await wrap(snapshots.getAllKeys())).sort((a, b) => a - b);
    for (const k of keys.slice(0, Math.max(0, keys.length - KEEP_SNAPSHOTS))) await wrap(snapshots.delete(k));
    return { ...s, userItems: mergedUser.stats.added + mergedUser.stats.updated };
  });
  return { ok: true, stats, total: incoming.length };
}

export async function latestSnapshot() {
  const all = await getAll('snapshots');
  return all.length ? all.sort((a, b) => b.ts - a.ts)[0] : null;
}

// Đưa tiến độ về đúng trạng thái trước lần nhập gần nhất.
export async function undoLastImport() {
  return run(['progress', 'snapshots', 'mistakes', 'useritems'], 'readwrite', async (progress, snapshots, mistakes, useritems) => {
    const keys = (await wrap(snapshots.getAllKeys())).sort((a, b) => b - a);
    if (!keys.length) return { ok: false };
    const snap = await wrap(snapshots.get(keys[0]));
    await wrap(progress.clear());
    for (const rec of snap.progress) await wrap(progress.put(rec));
    if (snap.mistakes) { // bản chụp cũ (trước sổ lỗi) không có phần này: giữ nguyên sổ lỗi hiện tại
      await wrap(mistakes.clear());
      for (const rec of snap.mistakes) await wrap(mistakes.put(rec));
    }
    if (snap.userItems) { // bản chụp cũ (trước từ của tôi) không có phần này: giữ nguyên từ hiện tại
      await wrap(useritems.clear());
      for (const rec of snap.userItems) await wrap(useritems.put(rec));
    }
    await wrap(snapshots.delete(keys[0]));
    return { ok: true, restored: snap.progress.length };
  });
}

export async function backupStatus() {
  const progress = await allProgress();
  return { lastBackupAt: await getMeta('lastBackupAt'), count: progress.length };
}
