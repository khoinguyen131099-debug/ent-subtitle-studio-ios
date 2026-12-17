import { h } from '../ui/dom.js';
import { APP_VERSION, isStandalone, formatDateTime } from '../core/env.js';
import {
  exportBackup, copyBackup, importBackupText, undoLastImport, latestSnapshot, backupStatus, exportWordPrompt,
} from '../core/backup.js';
import { MAX_BYTES } from '../core/backup-format.js';
import { buildWordPrompt } from '../core/word-prompt.js';
import { ttsAvailable, speak, getPrefs, setPrefs, listFrenchVoices } from '../core/tts.js';
import { refreshUserContent, allUserItems } from '../core/user-items.js';
import { RATE_STOPS, rateLabel, nearestRateIndex, autoVoice } from '../core/tts-prefs.js';

const SAMPLE = "Bonjour, je m'appelle Claire. J'habite à Paris.";

// Chọn giọng đọc và tốc độ; danh sách giọng nạp bất đồng bộ nên vẽ lại khi trình duyệt báo có giọng mới.
function voiceCard() {
  const card = h('section', { class: 'card', 'data-testid': 'voice-card' });
  const draw = () => {
    if (!ttsAvailable()) {
      card.replaceChildren(h('h2', {}, 'Giọng đọc'), h('p', { class: 'muted' }, 'Trình duyệt này không hỗ trợ đọc thành tiếng.'));
      return;
    }
    const voices = listFrenchVoices();
    const prefs = getPrefs();
    const auto = autoVoice(voices);
    const voiceSel = h('select', {
      class: 'answer-input', 'aria-label': 'Giọng đọc', 'data-testid': 'voice-select',
      onchange: (e) => setPrefs({ voiceURI: e.target.value || null }),
    },
    h('option', { value: '' }, 'Tự động' + (auto ? ` (${auto.name})` : '')),
    voices.map((v) => h('option', { value: v.voiceURI, selected: v.voiceURI === prefs.voiceURI },
      `${v.name} (${v.lang})${v.localService ? '' : ' · cần mạng'}`)));
    const idx = nearestRateIndex(prefs.rate);
    const rateValue = h('strong', { 'data-testid': 'rate-value' }, rateLabel(RATE_STOPS[idx]) + '×');
    const slider = h('input', {
      type: 'range', min: '0', max: String(RATE_STOPS.length - 1), step: '1', value: String(idx), list: 'rate-ticks',
      class: 'rate-slider', 'aria-label': 'Tốc độ đọc', 'data-testid': 'rate-slider',
      'aria-valuetext': `Tốc độ ${rateLabel(RATE_STOPS[idx])} lần`,
      oninput: (e) => {
        const r = RATE_STOPS[Number(e.target.value)];
        setPrefs({ rate: r });
        rateValue.textContent = rateLabel(r) + '×';
        e.target.setAttribute('aria-valuetext', `Tốc độ ${rateLabel(r)} lần`);
      },
      onchange: () => speak(SAMPLE), // thả tay ra thì đọc thử bằng tốc độ vừa chọn
    });
    const ticks = h('div', { class: 'rate-ticks', 'aria-hidden': 'true' }, RATE_STOPS.map((r) => h('span', {}, rateLabel(r))));
    const rateBox = h('div', {}, slider,
      h('datalist', { id: 'rate-ticks' }, RATE_STOPS.map((_, i) => h('option', { value: String(i) }))), ticks);
    card.replaceChildren(
      h('h2', {}, 'Giọng đọc'),
      voices.length ? '' : h('div', { class: 'notice warn' },
        'Chưa thấy giọng tiếng Pháp trên máy. Trên iPad/iPhone: Cài đặt → Trợ năng → Nội dung được đọc → Giọng nói → Tiếng Pháp, tải một giọng rồi mở lại app.'),
      h('label', { class: 'muted' }, 'Giọng'), voiceSel,
      h('label', { class: 'muted', style: 'display:block;margin-top:10px' }, 'Tốc độ: ', rateValue), rateBox,
      h('p', { class: 'muted', style: 'margin-top:10px' }, 'Giọng đánh dấu "cần mạng" sẽ không đọc được khi offline. Chọn giọng cài sẵn trên máy để dùng offline.'),
      h('div', { class: 'row' }, h('button', { type: 'button', 'data-testid': 'voice-test', onclick: () => speak(SAMPLE) }, 'Nghe thử')));
  };
  draw();
  if (ttsAvailable()) {
    const onVoices = () => {
      if (!card.isConnected) return speechSynthesis.removeEventListener('voiceschanged', onVoices);
      draw();
    };
    speechSynthesis.addEventListener('voiceschanged', onVoices);
  }
  return card;
}

export async function renderSettings(root, state, params = [], flash = null) {
  if (state.dbError) {
    root.replaceChildren(h('div', { class: 'content' }, h('h1', {}, 'Cài đặt'),
      h('div', { class: 'notice bad', role: 'alert' }, 'Không mở được kho lưu dữ liệu: ' + state.dbError.message)));
    return;
  }

  // Thông báo kết quả được giữ lại khi trang vẽ lại sau mỗi thao tác.
  const result = h('div', { role: 'status', 'aria-live': 'polite' });
  let current = flash;
  const draw = () => result.replaceChildren(current ? h('div', { class: 'notice ' + current.kind }, ...current.nodes) : '');
  const show = (kind, ...nodes) => { current = { kind, nodes }; draw(); };
  const refresh = () => renderSettings(root, state, params, current);
  draw();

  // Tải prompt tạo file từ vựng, kèm danh sách từ vựng và động từ đã có (cả từ đã thêm từ file JSON).
  async function downloadPrompt() {
    try {
      const vocab = state.content ? state.content.items({ type: 'vocab' }) : [];
      const verbs = state.content ? state.content.items({ type: 'verbs' }) : [];
      const r = await exportWordPrompt(buildWordPrompt(vocab, verbs));
      if (r.ok) show('good', `Đã tải file prompt ${r.name}, kèm danh sách ${vocab.length} từ vựng và ${verbs.length} động từ đã có trong app. Gửi file này cho AI cùng danh sách từ bạn muốn thêm.`);
    } catch (e) { show('bad', 'Không tải được prompt: ' + e.message); }
  }

  const userCount = (await allUserItems()).length;
  const status = await backupStatus();
  const snap = await latestSnapshot();
  const persisted = navigator.storage && navigator.storage.persisted ? await navigator.storage.persisted() : null;
  let usage = null;
  try { if (navigator.storage && navigator.storage.estimate) usage = (await navigator.storage.estimate()).usage; } catch { /* không bắt buộc */ }

  async function onExport() {
    try {
      const r = await exportBackup();
      if (r.cancelled) return show('warn', 'Đã hủy, chưa lưu file.');
      show('good', r.method === 'share'
        ? `Đã xuất ${r.name}. Hãy chọn "Lưu vào Tệp" (iCloud Drive) trong bảng chia sẻ.`
        : `Đã tải xuống ${r.name}.`);
      refresh();
    } catch (e) { show('bad', 'Xuất thất bại: ' + e.message); }
  }

  async function onCopy() {
    try { await copyBackup(); show('good', 'Đã sao chép nội dung sao lưu vào bộ nhớ tạm.'); refresh(); }
    catch (e) { show('bad', 'Không sao chép được: ' + e.message); }
  }

  async function onImport(ev) {
    const file = ev.target.files && ev.target.files[0];
    ev.target.value = '';
    if (!file) return;
    if (file.size > MAX_BYTES) return show('bad', 'File quá lớn (tối đa 5 MB). Chưa thay đổi gì.');
    try {
      const r = await importBackupText(await file.text());
      if (!r.ok) {
        return show('bad', h('strong', {}, 'Không nhập được, dữ liệu hiện tại không bị thay đổi.'),
          h('ul', {}, r.errors.map((e) => h('li', {}, e))));
      }
      await refreshUserContent(state);
      show('good', r.total === 0
        ? `Đã nhập từ của tôi: thêm hoặc cập nhật ${r.stats.userItems || 0} từ. Tiến độ học không thay đổi.`
        : `Đã gộp ${r.total} bản ghi: thêm mới ${r.stats.added}, cập nhật ${r.stats.updated}, giữ nguyên ${r.stats.kept}.` + (r.stats.userItems ? ` Từ của tôi: thêm hoặc cập nhật ${r.stats.userItems}.` : ''));
      refresh();
    } catch (e) { show('bad', 'Nhập thất bại, dữ liệu hiện tại không bị thay đổi: ' + e.message); }
  }

  async function onUndo() {
    if (!confirm('Đưa tiến độ về trạng thái trước lần nhập gần nhất?')) return;
    try {
      const r = await undoLastImport();
      await refreshUserContent(state);
      show(r.ok ? 'good' : 'warn', r.ok ? `Đã hoàn tác. Tiến độ còn ${r.restored} bản ghi.` : 'Không có gì để hoàn tác.');
      refresh();
    } catch (e) { show('bad', 'Hoàn tác thất bại: ' + e.message); }
  }

  async function onPersist() {
    const ok = navigator.storage && navigator.storage.persist ? await navigator.storage.persist() : false;
    show(ok ? 'good' : 'warn', ok ? 'Đã yêu cầu lưu bền vững thành công.' : 'Hệ thống chưa cấp quyền lưu bền vững. Hãy sao lưu thường xuyên.');
    refresh();
  }

  root.replaceChildren(h('div', { class: 'content' },
    h('h1', {}, 'Cài đặt'),

    h('div', { class: 'grid grid-2' },
      h('a', { class: 'tile', href: '#/words', 'data-testid': 'user-words-tile' },
        h('strong', {}, 'Từ mới'),
        h('span', { class: 'muted' }, userCount ? `Bạn đã thêm ${userCount} từ. Thêm, sửa, nhập từ file JSON hoặc xuất từ vựng.` : 'Tự thêm từ vựng, động từ hoặc nhập từ file JSON.')),
      h('button', { type: 'button', class: 'tile tile-btn', 'data-testid': 'settings-prompt', onclick: downloadPrompt },
        h('strong', {}, 'Prompt từ mới'),
        h('span', { class: 'muted' }, 'Tải file prompt để nhờ AI soạn file từ vựng JSON, kèm danh sách từ và động từ đã có để tránh thêm lại.'))),

    h('section', { class: 'card' },
      h('h2', {}, 'Sao lưu và khôi phục'),
      h('dl', { class: 'kv' },
        h('dt', {}, 'Sao lưu gần nhất'), h('dd', {}, status.lastBackupAt ? formatDateTime(status.lastBackupAt) : 'Chưa có'),
        h('dt', {}, 'Bản ghi tiến độ'), h('dd', {}, String(status.count))),
      h('p', { class: 'muted', style: 'margin-top:10px' },
        'Dữ liệu học nằm trên máy này. Hãy sao lưu thường xuyên và lưu file vào iCloud Drive. Khi nhập, app chỉ gộp, không xóa dữ liệu hiện có.'),
      h('div', { class: 'row' },
        h('button', { class: 'primary', type: 'button', onclick: onExport }, 'Xuất sao lưu'),
        h('label', { class: 'btn', for: 'import-file' }, 'Nhập sao lưu'),
        h('input', { id: 'import-file', class: 'file-input', type: 'file', accept: '.json,application/json', onchange: onImport }),
        h('button', { type: 'button', onclick: onCopy }, 'Sao chép JSON'),
        snap && h('button', { type: 'button', onclick: onUndo }, 'Hoàn tác lần nhập gần nhất')),
      result),

    h('section', { class: 'card' },
      h('h2', {}, 'Lưu trữ trên máy'),
      h('dl', { class: 'kv' },
        h('dt', {}, 'Lưu bền vững'), h('dd', {}, persisted === null ? 'Không rõ' : persisted ? 'Có' : 'Chưa'),
        h('dt', {}, 'Dung lượng dùng'), h('dd', {}, usage == null ? 'Không rõ' : (usage / 1024).toFixed(0) + ' KB')),
      h('p', { class: 'muted', style: 'margin-top:10px' },
        'iOS có thể xóa dữ liệu web nếu máy thiếu bộ nhớ. Cài app ra màn hình chính và sao lưu định kỳ để an toàn.'),
      persisted === false && h('div', { class: 'row' }, h('button', { type: 'button', onclick: onPersist }, 'Yêu cầu lưu bền vững'))),

    voiceCard(),

    h('section', { class: 'card' },
      h('h2', {}, 'Thông tin'),
      h('dl', { class: 'kv' },
        h('dt', {}, 'Phiên bản app'), h('dd', {}, APP_VERSION),
        h('dt', {}, 'Nội dung'), h('dd', {}, state.content ? state.content.version : '—'),
        h('dt', {}, 'Chế độ'), h('dd', {}, isStandalone() ? 'App màn hình chính' : 'Trình duyệt'),
        h('dt', {}, 'Mạng'), h('dd', {}, navigator.onLine ? 'Online' : 'Offline')))
  ));
}
