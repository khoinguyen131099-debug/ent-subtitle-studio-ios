// Khung "Hỏi AI" kiểu Gemini (chuyển từ app so-tay-bac-si): bảng nổi mở từ nút trên thanh, dùng được ở mọi trang.
// Chỉ gửi khi người học bấm nút Gửi. API key nằm trên máy (xem core/ai-store.js).
import { h } from '../ui/dom.js';
import { renderMd } from '../ui/markdown.js';
import { openMenu, closeMenu, toast } from '../ui/menu.js';
import { NCC, MUC_CTX, newState, keysOf, askAll, loadModels, rankModels, CAN_TIM, parseKeyFile, maskKey, KEYFILE_MAX_BYTES, sapMoi, chenTheoGoiY, chonOf, lamMoiDs, tomTatDs, giaiThichLoi, LY_DO_LOI, thoiGian, kiemTraHanMuc, tomTatKiemTra, thuMot } from '../core/ai-chat.js';
import { loadAiSettings, saveAiSettings, hetStore } from '../core/ai-store.js';

const MUC = { tudong: 'Tự động', nhanh: 'Nhanh' };
const NS = 'http://www.w3.org/2000/svg';
const IC = {
  pen: 'M17 3a2.85 2.83 0 1 1 4 4L7.5 20.5 2 22l1.5-5.5Z',
  close: 'M19 6.41 17.59 5 12 10.59 6.41 5 5 6.41 10.59 12 5 17.59 6.41 19 12 13.41 17.59 19 19 17.59 13.41 12z',
  settings: 'M19.14 12.94c.04-.3.06-.61.06-.94 0-.32-.02-.64-.07-.94l2.03-1.58c.18-.14.23-.41.12-.61l-1.92-3.32c-.12-.22-.37-.29-.59-.22l-2.39.96c-.5-.38-1.03-.7-1.62-.94l-.36-2.54c-.04-.24-.24-.41-.48-.41h-3.84c-.24 0-.43.17-.47.41l-.36 2.54c-.59.24-1.13.57-1.62.94l-2.39-.96c-.22-.08-.47 0-.59.22L2.74 8.87c-.12.21-.08.47.12.61l2.03 1.58c-.05.3-.09.63-.09.94s.02.64.07.94l-2.03 1.58c-.18.14-.23.41-.12.61l1.92 3.32c.12.22.37.29.59.22l2.39-.96c.5.38 1.03.7 1.62.94l.36 2.54c.05.24.24.41.48.41h3.84c.24 0 .44-.17.47-.41l.36-2.54c.59-.24 1.13-.56 1.62-.94l2.39.96c.22.08.47 0 .59-.22l1.92-3.32c.12-.22.07-.47-.12-.61l-2.01-1.58zM12 15.6c-1.98 0-3.6-1.62-3.6-3.6s1.62-3.6 3.6-3.6 3.6 1.62 3.6 3.6-1.62 3.6-3.6 3.6z',
  edit: 'M3 17.25V21h3.75L17.81 9.94l-3.75-3.75L3 17.25zM20.71 7.04c.39-.39.39-1.02 0-1.41l-2.34-2.34c-.39-.39-1.02-.39-1.41 0l-1.83 1.83 3.75 3.75 1.83-1.83z',
  copy: 'M16 1H4c-1.1 0-2 .9-2 2v14h2V3h12V1zm3 4H8c-1.1 0-2 .9-2 2v14c0 1.1.9 2 2 2h11c1.1 0 2-.9 2-2V7c0-1.1-.9-2-2-2zm0 16H8V7h11v14z',
  check: 'M9 16.17 4.83 12l-1.42 1.41L9 19 21 7l-1.41-1.41z',
  up: 'M4 12l1.41 1.41L11 7.83V20h2V7.83l5.58 5.59L20 12l-8-8-8 8z',
  chev: 'M7.41 8.59 12 13.17l4.59-4.58L18 10l-6 6-6-6z',
  plus: 'M19 13h-6v6h-2v-6H5v-2h6V5h2v6h6v2z',
  share: 'M16 5l-1.42 1.42-1.59-1.59V16h-1.98V4.83L9.42 6.42 8 5l4-4 4 4zm4 5v11c0 1.1-.9 2-2 2H6c-1.11 0-2-.9-2-2V10c0-1.11.89-2 2-2h3v2H6v11h12V10h-3V8h3c1.1 0 2 .89 2 2z',
  redo: 'M17.65 6.35A7.958 7.958 0 0 0 12 4c-4.42 0-7.99 3.58-7.99 8s3.57 8 7.99 8c3.73 0 6.84-2.55 7.73-6h-2.08A5.99 5.99 0 0 1 12 18c-3.31 0-6-2.69-6-6s2.69-6 6-6c1.66 0 3.14.69 4.22 1.78L13 11h7V4l-2.35 2.35z',
  more: 'M6 10c-1.1 0-2 .9-2 2s.9 2 2 2 2-.9 2-2-.9-2-2-2zm12 0c-1.1 0-2 .9-2 2s.9 2 2 2 2-.9 2-2-.9-2-2-2zm-6 0c-1.1 0-2 .9-2 2s.9 2 2 2 2-.9 2-2-.9-2-2-2z',
  down: 'M20 12l-1.41-1.41L13 16.17V4h-2v12.17l-5.58-5.59L4 12l8 8 8-8z',
};
export function ico(name, size = 24) {
  const svg = document.createElementNS(NS, 'svg');
  svg.setAttribute('viewBox', '0 0 24 24'); svg.setAttribute('width', size); svg.setAttribute('height', size);
  svg.setAttribute('aria-hidden', 'true'); svg.setAttribute('focusable', 'false');
  const p = document.createElementNS(NS, 'path'); p.setAttribute('d', IC[name]);
  if (name === 'pen') { p.setAttribute('fill', 'none'); p.setAttribute('stroke', 'currentColor'); p.setAttribute('stroke-width', '1.5'); p.setAttribute('stroke-linecap', 'round'); p.setAttribute('stroke-linejoin', 'round'); } // nét mảnh, tinh tế
  else p.setAttribute('fill', 'currentColor');
  svg.append(p); return svg;
}
const iconBtn = (name, label, onclick, cls) => h('button', { type: 'button', class: 'gm-ib' + (cls ? ' ' + cls : ''), title: label, 'aria-label': label, onclick }, ico(name, 22));

const A = newState();      // trạng thái phiên: tin nhắn, key đang dùng, mô hình đã chọn…
let loaded = null;
const ensureLoaded = () => loaded || (loaded = loadAiSettings(A));
const persist = () => saveAiSettings(A);
// Tự kiểm tra hạn mức (Gemini) ở nền khi mở khung chat; người học hỏi thật thì dừng
function kiemTraNen() {
  if (A.busy || A.daKiemTra) return;
  kiemTraHanMuc(A, env).then((r) => { const t = tomTatKiemTra(r); if (t && isAiOpen()) toast(t, 7000); });
}
const env = { toast, het: hetStore };

// Chữ mới hiện dần (mờ -> rõ) giống Gemini: bọc phần chữ mới trong <span>, delay âm để tiếp tục đúng tiến độ khi vẽ lại.
function fadeTail(root, f) {
  const now = performance.now(), nodes = [], w = document.createTreeWalker(root, NodeFilter.SHOW_TEXT);
  let n, total = 0;
  while ((n = w.nextNode())) { nodes.push(n); total += n.nodeValue.length; }
  if (total > f.len) f.segs.push({ from: f.len, t: now });
  f.len = total;
  f.segs = f.segs.filter((sg) => now - sg.t < 520);
  if (!f.segs.length) return;
  const segAt = (q) => { let k = -1; for (let i = 0; i < f.segs.length; i++) if (f.segs[i].from <= q) k = i; return k; };
  let pos = 0;
  for (const nd of nodes) {
    const txt = nd.nodeValue, len = txt.length, end = pos + len;
    if (len && end > f.segs[0].from) {
      const frag = document.createDocumentFragment();
      let i = 0;
      while (i < len) {
        const k = segAt(pos + i), nf = k + 1 < f.segs.length ? f.segs[k + 1].from - pos : len, j = Math.min(len, Math.max(nf, i + 1)), piece = txt.slice(i, j);
        if (k < 0) frag.append(piece);
        else { const sp = document.createElement('span'); sp.className = 'gm-f'; sp.style.animationDelay = '-' + Math.round(now - f.segs[k].t) + 'ms'; sp.textContent = piece; frag.append(sp); }
        i = j;
      }
      nd.replaceWith(frag);
    }
    pos = end;
  }
}

// Hộp xác nhận nhỏ nằm trong khung chat. Trả về Promise<boolean>.
function confirmPanel(host, title, text, okLabel) {
  return new Promise((done) => {
    const close = (v) => { box.remove(); done(v); };
    const box = h('div', { class: 'ai-overlay', role: 'alertdialog', 'aria-label': title, 'data-testid': 'ai-confirm', onclick: (e) => { if (e.target === box) close(false); } },
      h('div', { class: 'ai-overlay-card' }, h('h2', null, title), h('p', null, text),
        h('div', { class: 'row' },
          h('button', { type: 'button', class: 'danger', 'data-testid': 'ai-confirm-ok', onclick: () => close(true) }, okLabel),
          h('button', { type: 'button', onclick: () => close(false) }, 'Hủy'))));
    host.append(box);
  });
}

// Chi tiết một key: từng mô hình dùng được hay đang hết hạn mức (kèm đếm ngược) và số lần thành công / hết hạn mức trong phiên.
// Cửa sổ lỗi chi tiết của một mô hình: nguyên nhân, cách sửa, dữ liệu thô (đã ẩn key), nút sao chép.
function errPanel(host, title, why, rows, raw, text) {
  const close = () => box.remove();
  const box = h('div', { class: 'ai-overlay', role: 'dialog', 'aria-label': 'Chi tiết lỗi', 'data-testid': 'ai-err', onclick: (e) => { if (e.target === box) close(); } },
    h('div', { class: 'ai-overlay-card' }, h('h2', null, title),
      h('div', { class: 'ai-err-why' }, h('b', null, why[0]), h('p', null, why[1])),
      rows.map((d) => h('div', { class: 'ai-err-r' }, h('span', { class: 'muted' }, d[0]), h('span', null, d[1]))),
      raw ? h('details', null, h('summary', null, 'Dữ liệu thô (rút gọn, đã ẩn key)'), h('pre', { class: 'ai-err-raw' }, raw)) : null,
      h('div', { class: 'row' },
        h('button', { type: 'button', 'data-testid': 'ai-err-copy', onclick: async () => { try { await navigator.clipboard.writeText(text); toast('Đã sao chép chi tiết lỗi.'); } catch { toast('Không sao chép được.'); } } }, 'Sao chép'),
        h('button', { type: 'button', class: 'primary', onclick: close }, 'Đóng'))));
  host.append(box);
}

// Chi tiết một key: từng mô hình dùng được hay đang hết hạn mức (kèm đếm ngược); bấm dòng có lỗi để xem lỗi chi tiết và cách sửa.
function detailPanel(a, i, host) {
  const ncc = a.ncc, list = h('div', { class: 'ai-det', 'data-testid': 'ai-detail-list' });
  const tick = chonOf(a, ncc);
  const ms = tick.length ? [...tick] : [...rankModels(ncc, (a.ds || {})[ncc] || [], a)]; // đã tick bảng mô hình: chỉ liệt kê đúng các mô hình đó, theo thứ tự app chạy
  for (const k of Object.keys(a.info || {})) { const p = k.split('|'); const m = p.slice(2).join('|'); if (p[0] === ncc && p[1] === String(i) && !ms.includes(m)) ms.push(m); }
  const dem = (n) => thoiGian(Math.ceil(n / 1000));
  const trangThai = (m, now, keyUntil) => {
    const r = (a.info || {})[ncc + '|' + i + '|' + m] || { ok: 0, het: 0, loi: 0 };
    const until = Math.max(a.cool[ncc + '|' + i + '|' + m] || 0, keyUntil, a.cool[ncc + '|*|' + m] || 0), nghi = until > now, loi = !r.ok && (r.het || r.loi);
    return { r, nghi, cls: nghi ? 'bad' : r.ok ? 'ok' : loi ? 'bad' : 'na',
      text: nghi ? (r.why || 'đang nghỉ') + ' · còn ~' + dem(until - now) : r.ok ? 'dùng được' : loi && r.why ? 'chưa thành công · lỗi gần nhất: ' + r.why : 'chưa dùng' };
  };
  function xemLoi(m, r) {
    const l = r.last, gt = giaiThichLoi(l), ago = Math.max(0, Math.round((Date.now() - l.t) / 1000));
    const dong = [['Mô hình', m], ['API key', 'số ' + (i + 1)], ['Thời điểm', new Date(l.t).toLocaleTimeString('vi-VN') + ' (' + (ago >= 90 ? Math.round(ago / 60) + ' phút' : ago + ' giây') + ' trước)'], ['Mã lỗi (HTTP)', l.status ? String(l.status) : '(không có)'], ['Loại', l.kq === 'het' ? 'hết hạn mức' : LY_DO_LOI[l.kq] || l.kq], ['Số lần ghi nhận', 'thành công ' + r.ok + ' · hết hạn mức ' + r.het + ' · lỗi khác ' + r.loi]];
    if (l.code) dong.push(['Mã từ nhà cung cấp', l.code]);
    if (l.quota) dong.push(['Hạn mức bị vượt', l.quota]);
    if (l.detail) dong.push(['Lời nhắn của nhà cung cấp', l.detail]); else if (l.msg) dong.push(['Thông báo của app', l.msg]);
    const text = ['Lỗi ' + m + ' (key ' + (i + 1) + ')'].concat(dong.map((d) => d[0] + ': ' + d[1]), ['Nguyên nhân: ' + gt[0], gt[1]], l.raw ? ['Dữ liệu thô (rút gọn, đã ẩn key): ' + l.raw] : []).join('\n');
    errPanel(host, 'Chi tiết lỗi', gt, dong, l.raw, text);
  }
  let sig = '', els = {}, ban = null; const dangThu = {};
  async function thu(m) {
    if (dangThu[m]) return; dangThu[m] = true; sig = ''; draw();
    let kq = null; try { kq = await thuMot(a, i, m, env); } catch { /* bỏ qua */ }
    delete dangThu[m]; sig = ''; draw();
    toast(!kq ? 'Không thử được.' : kq.ok ? m + ' (key ' + (i + 1) + '): dùng được.' : m + ' (key ' + (i + 1) + '): ' + (((a.info || {})[ncc + '|' + i + '|' + m] || {}).why || 'lỗi') + '.', 4000);
  }
  function draw() {
    const now = Date.now(), keyUntil = a.cool[ncc + '|' + i + '|*'] || 0;
    const tt = ms.map((m) => trangThai(m, now, keyUntil));
    const khoa = JSON.stringify(tt.map((x) => [x.r.ok, x.r.het, x.r.loi, x.r.why || '', x.nghi, x.r.last ? x.r.last.t : 0])) + (keyUntil > now ? 1 : 0) + JSON.stringify(ms.map((m) => !!dangThu[m]));
    const banTxt = () => 'Key này đang nghỉ (' + ((Object.values(a.info || {}).filter((x) => x.why).sort((x, y) => y.t - x.t)[0] || {}).why || 'lỗi') + '), còn khoảng ' + dem(keyUntil - Date.now()) + '.';
    if (khoa === sig) { // chỉ đổi số đếm ngược tại chỗ, không dựng lại dòng (để bấm được)
      tt.forEach((x, k) => { if (els[ms[k]]) els[ms[k]].textContent = x.text; }); if (ban && keyUntil > now) ban.textContent = banTxt(); return;
    }
    sig = khoa; els = {}; ban = null; list.replaceChildren();
    if (!ms.length) { list.append(h('p', { class: 'muted' }, 'Chưa có dữ liệu. Hãy hỏi AI vài câu, hoặc bấm "Cập nhật danh sách mô hình" rồi mở lại.')); return; }
    if (keyUntil > now) { ban = h('p', { class: 'ai-det-bad' }, banTxt()); list.append(ban); }
    if (tt.some((x) => x.r.last)) list.append(h('p', { class: 'muted ai-hint' }, 'Bấm vào dòng có lỗi để xem lỗi chi tiết và cách sửa.'));
    ms.forEach((m, k) => {
      const x = tt[k], r = x.r, sEl = h('div', { class: 'ai-det-s ' + x.cls }, x.text);
      els[m] = sEl;
      const row = h('div', { class: 'ai-det-row' + (r.last ? ' clk' : ''), role: r.last ? 'button' : null, tabindex: r.last ? '0' : null, 'data-testid': r.last ? 'ai-det-err' : null },
        h('div', { class: 'ai-det-m' }, m), sEl,
        h('div', { class: 'ai-det-c muted' }, 'Thành công ' + r.ok + ' · hết hạn mức ' + r.het + (r.loi ? ' · lỗi khác ' + r.loi : '')),
        r.last ? h('div', { class: 'ai-det-more' }, 'Xem lỗi chi tiết ›') : null,
        ncc === 'gemini' ? h('button', { type: 'button', class: 'small ai-det-retry', 'data-testid': 'ai-det-retry', disabled: !!dangThu[m] || null, 'aria-label': 'Thử lại ' + m + ' với API key ' + (i + 1), onclick: (ev) => { ev.stopPropagation(); thu(m); } }, dangThu[m] ? 'Đang thử…' : 'Thử lại') : null);
      if (r.last) { row.addEventListener('click', () => xemLoi(m, r)); row.addEventListener('keydown', (e) => { if (e.target === row && (e.key === 'Enter' || e.key === ' ')) { e.preventDefault(); xemLoi(m, r); } }); }
      list.append(row);
    });
  }
  draw(); const tm = setInterval(draw, 1000);
  const closeDet = () => { clearInterval(tm); panel.remove(); };
  const panel = h('div', { class: 'ai-overlay', role: 'dialog', 'aria-label': 'Chi tiết API key', 'data-testid': 'ai-detail', onclick: (e) => { if (e.target === panel) closeDet(); } },
    h('div', { class: 'ai-overlay-card' }, h('h2', null, `Chi tiết API key ${i + 1} (${NCC[ncc].ten})`), list,
      h('p', { class: 'muted ai-hint' }, 'Số liệu thành công / lỗi chỉ tính từ lúc mở app (không lưu). Mô hình hết hạn mức THEO NGÀY được nhớ trên máy này (chỉ lưu mã băm một chiều của key) và không bị thử lại cho tới khi Google làm mới hạn mức (khoảng 14–15 giờ, giờ Việt Nam). Thêm hoặc xóa key thì app thử lại.'),
      h('div', { class: 'row' }, h('button', { type: 'button', class: 'primary', 'data-testid': 'ai-detail-close', onclick: closeDet }, 'Đóng'))));
  host.append(panel);
}

// Hộp cài đặt: nhà cung cấp, API key, mô hình
function settingsPanel(a, host, done) {
  const keysBox = h('div', { class: 'ai-keys' });
  const modelInp = h('input', { type: 'text', autocomplete: 'off', list: 'ai-models', 'aria-label': 'Tên mô hình', 'data-testid': 'ai-model' });
  const dl = h('datalist', { id: 'ai-models' });
  const dsBtn = h('button', { type: 'button', 'data-testid': 'ai-load-models', onclick: async () => {
    if (!navigator.onLine) { toast('Đang offline.'); return; }
    if (!keysOf(a).length) { toast('Nhập API key trước.'); return; }
    dsBtn.disabled = true; dsBtn.textContent = 'Đang cập nhật…';
    try {
      const kq = await lamMoiDs(a, env); fillList(); drawBang();
      toast(tomTatDs(kq), 6000);
      if (!tuDong.checked) { modelInp.focus(); modelInp.select(); }
    } catch (e) { toast(e.message || 'Không tải được danh sách.'); }
    dsBtn.disabled = false; dsBtn.textContent = 'Cập nhật danh sách mô hình';
  } }, 'Cập nhật danh sách mô hình');
  const ktChk = h('input', { type: 'checkbox', 'aria-label': 'Tự kiểm tra hạn mức khi mở khung chat', 'data-testid': 'ai-kt' });
  ktChk.addEventListener('change', () => { a.kt = ktChk.checked ? true : false; persist(); });
  const tuDong = h('input', { type: 'checkbox', 'aria-label': 'Tự động chọn mô hình', 'data-testid': 'ai-auto' });
  const body = h('div', { class: 'ai-set' });
  const fillList = () => { dl.replaceChildren(...((a.ds || {})[a.ncc] || []).map((m) => h('option', { value: m }))); };
  // Bảng tick các mô hình app tự chạy (chế độ Tự động): chạy từ trên xuống; tick tự vào vị trí gợi ý (mới đến cũ, Lite sau), chỉnh bằng ▲▼.
  const bang = h('div', { class: 'ai-mtab', 'data-testid': 'ai-mtab' });
  function drawBang() { // vẽ lại nhưng giữ vị trí cuộn của bảng, của cửa sổ và ô đang bấm
    const cu = bang.querySelector('.ai-mlist'), topBang = cu ? cu.scrollTop : 0, giu = [];
    for (let el = bang.parentElement; el; el = el.parentElement) if (el.scrollTop > 0) giu.push([el, el.scrollTop]);
    const ae = document.activeElement, nhan = ae && bang.contains(ae) ? ae.getAttribute('aria-label') : null;
    veBang();
    const moi = bang.querySelector('.ai-mlist'); if (moi) moi.scrollTop = topBang;
    giu.forEach(([el, t]) => { el.scrollTop = t; });
    if (nhan) { const f = Array.from(bang.querySelectorAll('[aria-label]')).find((x) => x.getAttribute('aria-label') === nhan); if (f) f.focus({ preventScroll: true }); }
  }
  function veBang() {
    bang.replaceChildren();
    const ncc = a.ncc, chon = chonOf(a, ncc), daTai = ((a.ds || {})[ncc] || []).length > 0;
    // Chưa tải danh sách (vd vừa mở lại app): vẫn hiện các mô hình đã tick đã lưu, và nhớ chúng trong phiên để bỏ tick xong vẫn còn trong bảng (tick lại được)
    const biet = (a.bietMo || (a.bietMo = {}))[ncc] || (a.bietMo[ncc] = []);
    chon.forEach((m) => { if (!biet.includes(m)) biet.push(m); });
    const ds = daTai ? a.ds[ncc] : biet;
    if (!ds.length) { bang.append(h('p', { class: 'muted ai-hint' }, 'Chưa có danh sách. Bấm "Cập nhật danh sách mô hình" ở trên rồi tick các mô hình muốn dùng.')); return; }
    const dungDuoc = (m) => !/image|tts|live|audio|embed|dall|whisper|transcribe|realtime|moderation|robotics|computer|search/.test(m);
    const daTick = chon.filter((m) => ds.includes(m)), mat = chon.filter((m) => !ds.includes(m));
    const luc = (a.dsT || {})[ncc], chua = sapMoi(ds.filter((m) => dungDuoc(m) && !chon.includes(m)));
    const luu = () => { persist(); drawBang(); };
    const hang = (m, i) => h('div', { class: 'ai-mrow' + (i >= 0 ? ' on' : '') },
      h('label', { class: 'ai-mname' },
        h('input', { type: 'checkbox', checked: i >= 0, 'aria-label': 'Dùng mô hình ' + m, onchange: (e) => { const c = chonOf(a, ncc); if (e.target.checked) chenTheoGoiY(c, m); else { const k = c.indexOf(m); if (k >= 0) c.splice(k, 1); } luu(); } }),
        h('span', null, (i >= 0 ? (i + 1) + '. ' : '') + m)),
      i >= 0 ? h('span', { class: 'ai-mmv' },
        h('button', { type: 'button', class: 'ai-mv', title: 'Đưa lên', 'aria-label': 'Đưa ' + m + ' lên', disabled: i === 0 || null, onclick: () => { const c = chonOf(a, ncc), k = c.indexOf(m); if (k > 0) { c.splice(k, 1); c.splice(k - 1, 0, m); luu(); } } }, '▲'),
        h('button', { type: 'button', class: 'ai-mv', title: 'Đưa xuống', 'aria-label': 'Đưa ' + m + ' xuống', disabled: i === daTick.length - 1 || null, onclick: () => { const c = chonOf(a, ncc), k = c.indexOf(m); if (k >= 0 && k < c.length - 1) { c.splice(k, 1); c.splice(k + 1, 0, m); luu(); } } }, '▼')) : null);
    bang.append(
      !daTai ? h('p', { class: 'muted ai-hint' }, 'Đây là danh sách đã lưu trên máy. Bấm "Cập nhật danh sách mô hình" để xem thêm các mô hình khác trong tài khoản.') : null,
      h('p', { class: 'muted ai-hint' }, daTick.length ? 'App chỉ chạy ' + daTick.length + ' mô hình đã tick, chạy từ trên xuống. Mô hình mới tick tự vào vị trí gợi ý (bản mới nhất đến cũ nhất, Lite sau), muốn đổi thì dùng mũi tên mờ ở mép phải mỗi dòng; mô hình 1–2 chờ 5 giây mỗi key, 3–4 chờ 10 giây, còn lại chờ 15 giây rồi chuyển.' : 'Chưa tick mô hình nào: app tự chọn theo mặc định (ưu tiên Flash rồi Flash-Lite).'),
      h('div', { class: 'ai-mlist' }, daTick.map((m, i) => hang(m, i)), chua.map((m) => hang(m, -1))),
      mat.length ? h('div', { class: 'ai-mat' }, h('p', { class: 'ai-warn' }, 'Mô hình đã tick nhưng không còn trong tài khoản (bỏ tick để dọn):'), mat.map((m) => h('label', { class: 'ai-mname' }, h('input', { type: 'checkbox', checked: true, 'aria-label': 'Bỏ ' + m, onchange: () => { const c = chonOf(a, ncc), k = c.indexOf(m); if (k >= 0) c.splice(k, 1); luu(); } }), h('span', null, m)))) : null,
      luc ? h('p', { class: 'muted ai-hint' }, 'Danh sách cập nhật lúc ' + new Date(luc).toLocaleTimeString('vi-VN', { hour: '2-digit', minute: '2-digit' }) + '. Bấm "Cập nhật danh sách mô hình" để lấy mô hình mới nhất từ ' + NCC[ncc].ten + '.') : null,
      daTick.length ? h('button', { type: 'button', class: 'small', 'data-testid': 'ai-untick', onclick: () => { chonOf(a).length = 0; luu(); } }, 'Bỏ tick hết (về tự chọn mặc định)') : null);
  }
  function drawKeys() {
    keysBox.replaceChildren();
    const arr = String(a.key[a.ncc] || '').split('\n');
    const save = () => { a.key[a.ncc] = arr.join('\n'); a.cool = {}; hetStore.clear(); delete a.lastKey[a.ncc]; persist(); };
    arr.forEach((k, i) => keysBox.append(h('div', { class: 'ai-keyrow' },
      h('input', { type: 'password', autocomplete: 'off', 'aria-label': 'API key ' + (i + 1), placeholder: 'Dán API key ' + (i + 1), value: k, 'data-testid': 'ai-key', oninput: (e) => { arr[i] = e.target.value; save(); } }),
      h('button', { type: 'button', class: 'small', 'aria-label': 'Chi tiết API key ' + (i + 1), 'data-testid': 'ai-key-detail', onclick: () => detailPanel(a, i, host) }, 'Chi tiết'),
      arr.length > 1 ? h('button', { type: 'button', class: 'small', 'aria-label': 'Xóa API key ' + (i + 1), onclick: () => { arr.splice(i, 1); save(); drawKeys(); } }, 'Xóa') : null)));
    keysBox.append(h('button', { type: 'button', class: 'small', onclick: () => { arr.push(''); save(); drawKeys(); const ins = keysBox.querySelectorAll('input'); ins[ins.length - 1].focus(); } }, '+ Thêm API key'));
  }
  // Nhập nhanh: chọn hoặc kéo tệp .txt (mỗi dòng một key) vào ô. Tệp chỉ được đọc trên máy, không gửi đi đâu.
  const dropMsg = h('div', { class: 'ai-drop-msg', role: 'status', 'aria-live': 'polite', 'data-testid': 'ai-drop-msg' });
  async function importFile(file) {
    if (!file) return;
    if (file.size > KEYFILE_MAX_BYTES) { dropMsg.textContent = 'Tệp quá lớn (tối đa 200 KB). Chỉ cần một tệp .txt, mỗi dòng một key.'; return; }
    if (!/\.txt$/i.test(file.name) && file.type && !file.type.startsWith('text/')) { dropMsg.textContent = 'Chỉ nhận tệp .txt.'; return; }
    let text;
    try { text = await file.text(); } catch { dropMsg.textContent = 'Không đọc được tệp.'; return; }
    const r = parseKeyFile(text, a.ncc, keysOf(a));
    text = '';
    if (!r.added) {
      dropMsg.textContent = r.other ? 'Tệp chỉ có key của nhà cung cấp khác (' + r.other + ' key). Hãy mở đúng tab để nhập.'
        : r.dup ? 'Các key trong tệp đã có sẵn (' + r.dup + ' trùng).' : 'Không tìm thấy API key nào trong tệp (mỗi dòng một key, không có khoảng trắng).';
      return;
    }
    a.key[a.ncc] = r.keys.join('\n'); a.cool = {}; hetStore.clear(); delete a.lastKey[a.ncc]; persist();
    draw();
    dropMsg.textContent = 'Đã thêm ' + r.added + ' key cho ' + NCC[a.ncc].ten + ' (' + r.keys.slice(-r.added).map(maskKey).join(', ') + ')' + (r.dup ? ', bỏ ' + r.dup + ' key trùng' : '') + (r.other ? ', bỏ ' + r.other + ' key của tab khác' : '') + '. Nên xóa tệp .txt khỏi máy sau khi nhập.';
  }
  const fileInp = h('input', { type: 'file', accept: '.txt,text/plain', class: 'file-input', tabindex: '-1', 'aria-hidden': 'true', 'data-testid': 'ai-keyfile', onchange: (e) => { importFile(e.target.files[0]); e.target.value = ''; } });
  const dropZone = h('div', { class: 'ai-drop', 'data-testid': 'ai-drop',
    ondragover: (e) => { e.preventDefault(); dropZone.classList.add('over'); },
    ondragleave: () => dropZone.classList.remove('over'),
    ondrop: (e) => { e.preventDefault(); dropZone.classList.remove('over'); importFile(e.dataTransfer && e.dataTransfer.files[0]); },
  },
  h('button', { type: 'button', class: 'ai-drop-btn', 'data-testid': 'ai-drop-pick', onclick: () => fileInp.click() }, 'Nhập nhanh từ tệp .txt'),
  h('span', { class: 'muted' }, 'Chọn hoặc kéo tệp vào đây. Mỗi dòng một API key.'), fileInp);
  function draw() {
    drawKeys(); fillList();
    modelInp.value = a.model[a.ncc] || NCC[a.ncc].model;
    tuDong.checked = !a.tay[a.ncc]; ktChk.checked = a.kt !== false;
    modelInp.disabled = tuDong.checked; drawBang();
    body.replaceChildren(
      h('div', { class: 'ai-tabs', role: 'tablist' }, Object.keys(NCC).map((k) => {
        const n = keysOf(a, k).length;
        return h('button', { type: 'button', role: 'tab', 'aria-selected': a.ncc === k ? 'true' : 'false', class: 'ai-tab' + (a.ncc === k ? ' on' : ''), 'data-ncc': k, onclick: () => { a.ncc = k; persist(); draw(); } },
          NCC[k].ten + (n ? ' · ' + n + ' key' : ''));
      })),
      h('div', { class: 'field' }, h('span', { class: 'field-label' }, 'API key ' + NCC[a.ncc].ten + ' (có thể thêm nhiều key)'), keysBox),
      dropZone, dropMsg,
      h('p', { class: 'muted ai-hint' }, a.ncc === 'gemini'
        ? 'Hết hạn mức ở key này, app tự thử key kế tiếp với cùng mô hình; hết hạn mức ở mọi key thì chuyển sang mô hình khác. Hạn mức miễn phí của Gemini tính theo dự án Google, nên hãy tạo các key ở các dự án khác nhau.'
        : 'Hết hạn mức ở key này, app tự thử key kế tiếp với cùng mô hình; hết hạn mức ở mọi key thì chuyển sang mô hình khác. Key ChatGPT (OpenAI) tính phí theo tài khoản OpenAI của bạn.'),
      h('label', { class: 'pick' }, tuDong, h('span', null, (a.ncc === 'gemini' ? 'Tự động chọn mô hình (khuyên dùng): ưu tiên bản Flash, hết hạn mức thì tự đổi key rồi chuyển sang bản Flash-Lite' : 'Tự động chọn mô hình (khuyên dùng): hết hạn mức thì tự đổi key rồi chuyển sang mô hình khác của ChatGPT'))),
      a.ncc === 'gemini' ? h('label', { class: 'pick' }, ktChk, h('span', null, 'Tự kiểm tra hạn mức khi mở khung chat: gửi vài yêu cầu rất nhỏ (nội dung cố định "1+1=? Chỉ trả lời một chữ số.", không có nội dung của bạn) để biết key và mô hình nào còn dùng được, lần hỏi đầu không phải chờ chạy thử. Mỗi yêu cầu tính vào hạn mức miễn phí của bạn.')) : null,
      dsBtn,
      tuDong.checked ? h('div', { class: 'field' }, h('span', { class: 'field-label' }, 'Mô hình app tự chạy (tick để dùng, chạy từ trên xuống)'), bang) : null,
      h('label', { class: 'field' }, h('span', { class: 'field-label' }, 'Mô hình (chỉ dùng khi tắt Tự động)'), modelInp, dl),
      h('p', { class: 'ai-warn' }, 'Key chỉ lưu trên máy này (không có trong bản sao lưu); tệp .txt chỉ được đọc trên máy, không gửi đi đâu. Nội dung bạn gửi sẽ đi tới máy chủ của ' + (a.ncc === 'gemini' ? 'Google (Gemini)' : 'OpenAI (ChatGPT)') + '. Đừng nhập thông tin cá nhân của bạn.'));
  }
  modelInp.addEventListener('input', () => { a.model[a.ncc] = modelInp.value; persist(); });
  tuDong.addEventListener('change', () => { a.tay[a.ncc] = !tuDong.checked; persist(); draw(); });
  draw();
  const closeSet = () => { panel.remove(); done(); };
  const panel = h('div', { class: 'ai-overlay', role: 'dialog', 'aria-label': 'Cài đặt Hỏi AI', 'data-testid': 'ai-settings', onclick: (e) => { if (e.target === panel) closeSet(); } },
    h('div', { class: 'ai-overlay-card' }, h('h2', null, 'Cài đặt Hỏi AI'), body,
      h('div', { class: 'row' }, h('button', { type: 'button', class: 'primary', 'data-testid': 'ai-settings-done', onclick: closeSet }, 'Xong'))));
  host.append(panel);
  keysBox.querySelector('input')?.focus();
}

// Trang chat. opts.onClose: nút đóng; opts.prompt: nội dung điền sẵn vào ô nhập (không tự gửi).
export function aiPage(opts = {}) {
  const a = A;
  const log = h('div', { class: 'gm-log', 'aria-live': 'polite', 'data-testid': 'ai-log' });
  const inp = h('textarea', { class: 'gm-in', rows: '1', 'aria-label': 'Câu hỏi', 'data-testid': 'ai-input' });
  const send = h('button', { type: 'button', class: 'gm-send', 'data-testid': 'ai-send' });
  const tit = h('span', { class: 'gm-name' }), modeV = h('span', { class: 'gm-mode-v' }), info = h('span', { class: 'gm-sub', 'data-testid': 'ai-info' });
  const modeBtn = h('button', { type: 'button', class: 'gm-mode', 'aria-haspopup': 'menu', 'aria-expanded': 'false', title: 'Chọn chế độ / mô hình', 'aria-label': 'Chọn chế độ và mô hình', 'data-testid': 'ai-mode', onclick: () => moMenu() }, tit, modeV, ico('chev', 20));
  const wrap = h('div', { class: 'gm' });

  function drawInfo() {
    tit.textContent = NCC[a.ncc].ten;
    modeV.textContent = a.tay[a.ncc] ? 'Chọn tay' : MUC[a.muc[a.ncc] || 'tudong'];
    inp.setAttribute('placeholder', 'Nhập câu hỏi cho ' + NCC[a.ncc].ten);
    const nk = keysOf(a).length, dang = a.busy && a.thu;
    const mo = a.tay[a.ncc] ? 'Chọn tay: ' + (a.model[a.ncc] || NCC[a.ncc].model) : 'Tự động: ' + (dang ? a.thu.model : a.auto[a.ncc] || 'sẽ chọn khi gửi tin đầu');
    const ki = dang ? a.thu.key : (a.lastKey[a.ncc] || 0);
    const mo2 = mo + (dang && a.web ? ' · tìm web' : '');
    info.textContent = nk ? mo2 + (nk > 1 ? ` · key ${ki + 1}/${nk}` : '') : mo2 + ' · chưa có API key';
  }
  const openSettings = () => settingsPanel(a, wrap, () => { drawInfo(); kiemTraNen(); });
  // Menu trên đầu khung chat (như Gemini web): nhà cung cấp, chế độ, tìm web, danh sách mô hình
  function moMenu() {
    const ncc = a.ncc, ds = (a.ds || {})[ncc] || [], cur = a.model[ncc] || NCC[ncc].model;
    const set = (fn) => () => { fn(); persist(); drawInfo(); };
    const items = [{ head: 'Nhà cung cấp' }, ...Object.keys(NCC).map((k) => ({ label: NCC[k].ten, on: k === ncc, fn: set(() => { a.ncc = k; }) })),
      { sep: true }, { head: 'Chế độ trả lời' },
      { label: 'Tự động', sub: ncc === 'gemini' ? 'Luôn trả lời nhanh; Flash hết hạn mức thì tự đổi key, rồi xuống bản Flash-Lite' : 'Ưu tiên bản mới nhất, hết hạn mức tự chuyển key / mô hình', on: !a.tay[ncc], fn: set(() => { a.tay[ncc] = false; a.muc[ncc] = 'tudong'; }) }];
    if (ncc === 'gemini') items.push({ sep: true }, ...webItems());
    items.push({ sep: true }, { head: 'Chọn tay' });
    if (ds.length) ds.slice(0, 60).forEach((m) => items.push({ label: m, on: !!a.tay[ncc] && m === cur, fn: set(() => { a.tay[ncc] = true; a.model[ncc] = m; }) }));
    else items.push({ label: cur, sub: 'Mô hình hiện đặt', on: !!a.tay[ncc], fn: set(() => { a.tay[ncc] = true; a.model[ncc] = cur; }) });
    items.push({ sep: true }, { label: 'Cập nhật danh sách mô hình', sub: 'Lấy tên mô hình mới nhất từ ' + NCC[ncc].ten, keep: true, fn: async () => {
      if (!navigator.onLine) { toast('Đang offline.'); return; }
      if (!keysOf(a).length) { closeMenu(); toast('Nhập API key trước.'); openSettings(); return; }
      try { const kq = await lamMoiDs(a, env); closeMenu(); toast(tomTatDs(kq), 6000); moMenu(); } catch (e) { toast(e.message || 'Không cập nhật được danh sách.'); }
    } });
    items.push({ label: 'Cài đặt API key…', fn: openSettings });
    openMenu(modeBtn, items, { cls: 'gm' });
  }
  function webItems() {
    const tim = a.tim[a.ncc] || 'tat', tT = (k) => () => { a.tim[a.ncc] = k; };
    return [{ head: 'Tìm trên web (Google Search)' },
      { label: 'Tự động', sub: 'Chỉ khi câu hỏi nhờ tra cứu (link, tài liệu, tin mới)', on: tim === 'tudong', fn: tT('tudong') },
      { label: 'Luôn bật', sub: 'Chậm hơn, tốn thêm hạn mức', on: tim === 'bat', fn: tT('bat') },
      { label: 'Tắt', on: tim === 'tat', fn: tT('tat') }];
  }
  function drawSend() {
    send.replaceChildren();
    const co = !!inp.value.trim();
    if (a.busy) { send.append(h('span', { class: 'gm-sq' })); send.className = 'gm-send stop'; send.title = 'Dừng'; send.setAttribute('aria-label', 'Dừng'); }
    else { send.append(ico('up', 22)); send.className = 'gm-send' + (co ? ' on' : ''); send.title = 'Gửi'; send.setAttribute('aria-label', 'Gửi'); }
  }

  // Hành động dưới mỗi câu trả lời: sao chép, chia sẻ, hỏi lại (chỉ câu cuối)
  function acts(m, cuoi) {
    const row = h('div', { class: 'gm-acts' });
    const nut = (name, label, fn) => { const b = iconBtn(name, label, fn, 'small'); row.append(b); return b; };
    const bc = nut('copy', 'Sao chép', async () => {
      try { await navigator.clipboard.writeText(m.text); bc.replaceChildren(ico('check', 22)); setTimeout(() => bc.replaceChildren(ico('copy', 22)), 1400); } catch { toast('Không sao chép được.'); }
    });
    nut('share', 'Chia sẻ', async () => {
      try { if (navigator.share) await navigator.share({ text: m.text }); else { await navigator.clipboard.writeText(m.text); toast('Đã sao chép câu trả lời.'); } } catch (e) { if (!e || e.name !== 'AbortError') toast('Không chia sẻ được.'); }
    });
    if (cuoi) nut('redo', 'Hỏi lại (kiểm chứng bằng tìm web)', () => {
      if (a.busy) return;
      const i = a.msgs.lastIndexOf(m), u = a.msgs[i - 1];
      if (!u || u.role !== 'user') return;
      a.msgs.splice(i - 1, 2); inp.value = u.text; grow(); a.ep = true; a.force = true; gui();
    });
    return row;
  }

  // Lượt cuối có chiều cao tối thiểu bằng khung nhìn để khi gửi, câu hỏi mới được cuộn lên đầu như Gemini.
  let liveEl = null;
  const fit = () => { const t = log.querySelector('.gm-turn:last-child'); if (t) t.style.minHeight = Math.max(160, log.clientHeight - 40) + 'px'; };
  const pinTurn = (smooth) => { const t = log.querySelector('.gm-turn:last-child'); if (t) log.scrollTo({ top: Math.max(0, t.offsetTop - 16), behavior: smooth ? 'smooth' : 'auto' }); };
  const upd = () => { down.classList.toggle('show', log.scrollHeight - log.scrollTop - log.clientHeight > 140); };
  const mdAnim = (el, m) => { renderMd(el, m.text); fadeTail(el, m.fade || (m.fade = { len: 0, segs: [] })); };
  function drawLog() {
    const keep = log.scrollTop;
    log.replaceChildren(); liveEl = null;
    const col = h('div', { class: 'gm-col' });
    if (!a.msgs.length) col.append(h('div', { class: 'gm-hello' }, h('div', { class: 'gm-hi' }, 'Bonjour'), h('div', { class: 'gm-hi2' }, 'Tôi là trợ lý học tiếng Pháp.'), h('div', { class: 'gm-hi2' }, 'Bạn muốn hỏi điều gì?')));
    const cuoiAi = a.busy ? null : [...a.msgs].reverse().find((x) => x.role === 'ai' && !x.err);
    let turn = null;
    for (const m of a.msgs) {
      if (m.role === 'user' || !turn) { turn = h('div', { class: 'gm-turn' }); col.append(turn); }
      if (m.role === 'user') {
        turn.append(h('div', { class: 'gm-urow' }, h('div', { class: 'gm-user' + (m.moi ? ' moi' : '') }, h('div', { class: 'gm-ut' }, m.text))));
        turn.append(h('div', { class: 'gm-urow gm-uacts' }, iconBtn('redo', 'Gửi lại tin nhắn này', () => {
          if (a.busy) return;
          const i = a.msgs.indexOf(m); if (i < 0) return;
          a.msgs.splice(i); inp.value = m.text; grow(); gui(); // bỏ tin này và mọi tin sau nó, rồi gửi lại
        }, 'small')));
        m.moi = false;
      } else if (m.err) {
        const lai = m === a.msgs[a.msgs.length - 1] && !a.busy ? h('button', { type: 'button', class: 'gm-retry', onclick: () => {
          const i = a.msgs.indexOf(m), u = a.msgs[i - 1];
          if (!u || u.role !== 'user' || a.busy) return;
          a.msgs.splice(i - 1, 2); inp.value = u.text; grow(); a.force = true; gui();
        } }, 'Thử lại ngay') : null;
        turn.append(h('div', { class: 'gm-arow' }, h('div', { class: 'gm-abody gm-err', 'data-testid': 'ai-error' }, m.text), lai));
      } else {
        const live = a.busy && m === a.msgs[a.msgs.length - 1];
        const body = h('div', { class: 'gm-abody' });
        if (!m.text) body.append(h('div', { class: 'gm-dots', role: 'status', 'aria-label': 'Đang trả lời' }, h('i'), h('i'), h('i')));
        else {
          const d = h('div', { class: 'ai-md', 'data-testid': 'ai-answer' });
          if (live) { mdAnim(d, m); liveEl = d; } else renderMd(d, m.text);
          body.append(d);
          if (!live) body.append(acts(m, m === cuoiAi));
        }
        turn.append(h('div', { class: 'gm-arow' }, body));
      }
    }
    log.append(col); fit();
    log.scrollTop = keep; upd(); drawSend();
  }
  function drawLive() { // đang nhận chữ: chỉ vẽ lại phần câu trả lời đang viết (không giật cuộn)
    const m = a.msgs[a.msgs.length - 1];
    if (!liveEl || !liveEl.isConnected || !m || m.role !== 'ai') { drawLog(); return; }
    mdAnim(liveEl, m); upd(); drawSend();
  }
  let raf = 0;
  a.onTry = drawInfo;
  a.redraw = () => { if (!raf) raf = requestAnimationFrame(() => { raf = 0; drawLive(); }); };
  a.redrawAll = drawLog;
  const grow = () => { inp.style.height = 'auto'; inp.style.height = Math.min(inp.scrollHeight, 168) + 'px'; drawSend(); };
  const mayTinh = () => window.matchMedia && matchMedia('(hover: hover) and (pointer: fine)').matches;

  async function gui() {
    const q = inp.value.trim(), ep = !!a.ep, force = !!a.force; a.ep = a.force = false;
    if (!q || a.busy) return;
    a.chiThu = force || ep;
    if (!navigator.onLine) { toast('Đang offline. Cần có mạng để hỏi AI.'); return; }
    if (!keysOf(a).length) { toast('Chưa nhập API key của ' + NCC[a.ncc].ten + '.'); openSettings(); return; }
    const hist = a.msgs.filter((m) => !m.err).slice(-(MUC_CTX - 1)).map((m) => ({ role: m.role, text: m.text })).concat([{ role: 'user', text: q }]);
    { const tm = a.tim[a.ncc] || 'tat'; a.web = a.ncc === 'gemini' && (tm === 'bat' || (tm === 'tudong' && CAN_TIM.test(q))); }
    if (ep) a.web = a.ncc === 'gemini'; // "Hỏi lại": kiểm chứng bằng tìm kiếm
    a.msgs.push({ role: 'user', moi: true, text: q });
    const live = { role: 'ai', text: '', ncc: a.ncc };
    a.msgs.push(live);
    a.daKiemTra = true; a.dungKT = true; // đã hỏi thật: dừng kiểm tra hạn mức nền
    inp.value = ''; grow(); a.busy = true; a.dung = false; drawLog(); pinTurn(true);
    if (!mayTinh()) inp.blur(); // điện thoại: gửi xong thì hạ bàn phím như Gemini
    const onChunk = (t) => { live.text += t; a.redraw(); };
    try {
      let out;
      try { out = await askAll(a, hist, onChunk, env); } catch (e) {
        if (!a.tay[a.ncc] || e.status !== 404) throw e;
        const ids = await loadModels(a, keysOf(a), env); (a.ds || (a.ds = {}))[a.ncc] = ids;
        const m = rankModels(a.ncc, ids, a)[0], cu = a.model[a.ncc] || NCC[a.ncc].model;
        if (!m || m === cu) throw e;
        a.model[a.ncc] = m; persist(); drawInfo();
        toast('Mô hình "' + cu + '" không còn. Đã đổi sang "' + m + '".');
        out = await askAll(a, hist, onChunk, env);
      }
      live.text = out; drawInfo();
    } catch (e) {
      const i = a.msgs.indexOf(live);
      if (i >= 0 && !live.text) a.msgs.splice(i, 1);
      if (!e.dung) a.msgs.push({ role: 'ai', err: true, text: e.message || 'Lỗi không xác định.' });
    }
    a.busy = false; a.dung = false; (a.redrawAll || drawLog)();
  }
  send.addEventListener('click', () => { if (a.busy) { a.dung = true; if (a.ctrl) a.ctrl.abort(); } else gui(); });
  inp.addEventListener('input', grow);
  // Máy tính (có chuột): Enter = gửi, Shift+Enter = xuống dòng. Điện thoại/cảm ứng: Enter xuống dòng, bấm nút gửi. Không gửi khi đang gõ dấu (IME).
  inp.addEventListener('keydown', (e) => {
    if (e.key !== 'Enter' || e.isComposing || e.keyCode === 229) return;
    if (e.ctrlKey || e.metaKey || (!e.shiftKey && mayTinh())) { e.preventDefault(); gui(); }
  });

  const moi = async () => {
    if (a.msgs.length && !(await confirmPanel(wrap, 'Xóa cuộc trò chuyện?', 'Toàn bộ hội thoại hiện tại sẽ bị xóa và không khôi phục được (lịch sử chat chỉ nằm trong bộ nhớ). Bạn có muốn bắt đầu cuộc trò chuyện mới?', 'Xóa và tạo mới'))) return;
    a.msgs = []; drawLog(); inp.focus();
  };
  const down = h('button', { type: 'button', class: 'gm-down', title: 'Cuộn xuống cuối', 'aria-label': 'Cuộn xuống cuối', onclick: () => log.scrollTo({ top: log.scrollHeight, behavior: 'smooth' }) }, ico('down', 22));
  log.addEventListener('scroll', upd, { passive: true });
  const plusBtn = iconBtn('plus', 'Thêm', () => openMenu(plusBtn, [{ label: 'Cuộc trò chuyện mới', icon: ico('edit', 20), fn: moi }, ...(a.ncc === 'gemini' ? [{ sep: true }, ...webItems()] : [])], { cls: 'gm' }), 'plus');
  const moreBtn = iconBtn('more', 'Thêm tùy chọn', () => openMenu(moreBtn, [{ label: 'Cài đặt API key…', icon: ico('settings', 20), fn: openSettings }], { cls: 'gm', right: true }));
  wrap.append(
    h('div', { class: 'gm-top' },
      opts.onClose ? h('button', { type: 'button', class: 'gm-circ gm-glass', title: 'Đóng', 'aria-label': 'Đóng', 'data-testid': 'ai-close', onclick: opts.onClose }, ico('close', 22)) : null,
      h('div', { class: 'gm-ttl' },
        h('div', { class: 'gm-ttlrow' }, modeBtn, h('button', { type: 'button', class: 'gm-new', title: 'Cuộc trò chuyện mới', 'aria-label': 'Cuộc trò chuyện mới', 'data-testid': 'ai-new', onclick: moi }, ico('pen', 20))),
        info),
      h('div', { class: 'gm-gap' }),
      h('div', { class: 'gm-caps gm-glass' }, moreBtn)),
    log,
    h('div', { class: 'gm-foot' }, down, h('div', { class: 'gm-pill gm-glass' }, plusBtn, inp, send)));
  wrap.addEventListener('gm-fit', () => { fit(); upd(); });
  drawInfo(); drawLog();
  if (opts.prompt) { inp.value = opts.prompt; grow(); }
  setTimeout(() => { fit(); pinTurn(false); upd(); }, 0);
  return wrap;
}

// Bảng Hỏi AI nổi: điện thoại toàn màn hình, màn rộng là ngăn kéo bên phải (kéo mép trái để đổi độ rộng).
let sheet = null, onKey = null, onOut = null, vvSync = null, rong = 0;
export function closeAI() {
  if (!sheet) return;
  const el = sheet; sheet = null;
  if (window.matchMedia && matchMedia('(prefers-reduced-motion: reduce)').matches) el.remove();
  else { el.classList.add('closing'); setTimeout(() => el.remove(), 180); }
  document.documentElement.classList.remove('ai-open');
  if (vvSync && window.visualViewport) { visualViewport.removeEventListener('resize', vvSync); visualViewport.removeEventListener('scroll', vvSync); }
  vvSync = null;
  closeMenu();
  document.removeEventListener('keydown', onKey, true); onKey = null;
  document.removeEventListener('pointerdown', onOut, true); onOut = null;
}
export const isAiOpen = () => !!sheet;

// opts.prompt: câu hỏi điền sẵn vào ô nhập (người học xem lại rồi tự bấm Gửi).
export async function openAI(opts = {}) {
  if (sheet) { if (opts.prompt) closeAI(); else { closeAI(); return; } }
  await ensureLoaded();
  if (sheet) return;
  A.tim = {}; // tìm trên web luôn về Tắt mỗi lần mở khung chat
  const body = aiPage({ onClose: closeAI, prompt: opts.prompt });
  const grip = h('div', { class: 'ai-grip', title: 'Kéo để đổi độ rộng (bấm đúp: về mặc định)', 'aria-hidden': 'true' }, h('span', { class: 'ai-grip-bar' }));
  sheet = h('div', { class: 'ai-sheet', role: 'dialog', 'aria-label': 'Hỏi AI', 'data-testid': 'ai-sheet' }, grip, body);
  if (rong) sheet.style.setProperty('--ai-w', rong + 'px');
  document.body.append(sheet);
  setTimeout(kiemTraNen, 300);
  // Bàn phím ảo: khung chat khớp vùng nhìn thấy (visualViewport) nên mở bàn phím chỉ đẩy ô nhập lên, không làm cả khung trôi
  document.documentElement.classList.add('ai-open');
  if (window.visualViewport) {
    const vv = window.visualViewport;
    vvSync = () => {
      if (!sheet) return;
      if (innerWidth < 700) {
        sheet.style.setProperty('--vvh', Math.round(vv.height) + 'px'); sheet.style.setProperty('--vvt', Math.round(vv.offsetTop) + 'px');
        sheet.classList.toggle('kb', innerHeight - vv.height > 120);
      } else { sheet.style.removeProperty('--vvh'); sheet.style.removeProperty('--vvt'); sheet.classList.remove('kb'); }
      if (window.scrollY || window.scrollX) window.scrollTo(0, 0);
      const g = sheet.querySelector('.gm'); if (g) g.dispatchEvent(new Event('gm-fit'));
    };
    vv.addEventListener('resize', vvSync); vv.addEventListener('scroll', vvSync); vvSync();
  }
  let raf = 0, nextW = 0;
  const apply = () => { raf = 0; if (sheet) sheet.style.setProperty('--ai-w', nextW + 'px'); };
  grip.addEventListener('pointerdown', (e) => {
    if (e.button) return; e.preventDefault();
    const el = sheet; el.classList.add('resizing'); grip.setPointerCapture(e.pointerId);
    const move = (ev) => { nextW = Math.round(Math.min(Math.max(innerWidth - ev.clientX, 340), innerWidth - 60)); rong = nextW; if (!raf) raf = requestAnimationFrame(apply); };
    const up = () => { el.classList.remove('resizing'); grip.removeEventListener('pointermove', move); grip.removeEventListener('pointerup', up); grip.removeEventListener('pointercancel', up); };
    grip.addEventListener('pointermove', move); grip.addEventListener('pointerup', up); grip.addEventListener('pointercancel', up);
  });
  grip.addEventListener('dblclick', () => { rong = 0; if (sheet) sheet.style.removeProperty('--ai-w'); });
  onKey = (e) => { if (e.key === 'Escape' && !document.querySelector('.ai-overlay, .pop-menu')) { e.stopPropagation(); closeAI(); } };
  document.addEventListener('keydown', onKey, true);
  // bấm ra ngoài bảng chat thì đóng (không tính hộp cài đặt, thông báo, menu và nút mở AI)
  onOut = (e) => { const t = e.target; if (!sheet || !t.closest || t.closest('.ai-sheet, .ai-toast, .ai-btn, .pop-menu, .ask-ai-open')) return; closeAI(); };
  document.addEventListener('pointerdown', onOut, true);
  const t = sheet.querySelector('textarea'); if (t) setTimeout(() => { t.focus(); t.setSelectionRange(t.value.length, t.value.length); }, 30);
}
