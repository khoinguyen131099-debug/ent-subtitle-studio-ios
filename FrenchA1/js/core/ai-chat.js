// Hỏi AI trong ứng dụng: chat với Gemini hoặc ChatGPT bằng API key của chính người học (chuyển từ app so-tay-bac-si).
// NGOẠI LỆ MẠNG có chủ đích: chỉ gửi khi người học bấm Gửi; nội dung gửi = các tin trong khung chat.
// API key nằm trên máy (IndexedDB, kho "meta"), không đưa vào bản sao lưu và không gửi đi đâu ngoài nhà cung cấp đã chọn.

export const NCC = {
  gemini: { ten: 'Gemini', model: 'gemini-flash-latest' },
  openai: { ten: 'ChatGPT', model: 'gpt-4o-mini' },
};
// Chế độ Tự động: mỗi key chờ chữ đầu tiên tối đa vài giây; quá hạn thì thử key kế tiếp, hết các key thì xuống mô hình sau (chuyển từ so-tay-bac-si).
// Bản Flash mới nhất (Gemini): 2 giây; mô hình kế: 2 giây; hai mô hình sau nữa: 3 giây; các mô hình còn lại: 15 giây.
export const waitFor = (m, models, moi = '') => { // giây chờ chữ đầu mỗi key theo vị trí: 1-2: 5s, 3-4: 10s (bản Flash mới nhất đứng từ vị trí 3 trở đi: 3s), từ 5: chờ như thường
  const pos = models.indexOf(m);
  if (pos < 0 || pos > 3) return 0;
  return moi && m === moi && pos >= 2 ? 3 : [5, 5, 10, 10][pos];
};
export const MUC_CTX = 7; // chỉ gửi kèm ~6 tin gần nhất để tiết kiệm token

export function systemPrompt(now = new Date()) {
  let ngay;
  try { ngay = now.toLocaleString('vi-VN', { weekday: 'long', day: 'numeric', month: 'numeric', year: 'numeric', hour: '2-digit', minute: '2-digit' }); } catch { ngay = now.toISOString(); }
  return `Bạn là gia sư tiếng Pháp cho người Việt đang học trình độ A1–A2. Bây giờ là ${ngay}. Luôn trả lời bằng tiếng Việt, đơn giản, ngắn gọn đủ ý; ví dụ tiếng Pháp phải kèm bản dịch tiếng Việt. Dùng từ vựng và cấu trúc phù hợp với trình độ học phần người học đang học. Có cấu trúc (gạch đầu dòng, bảng khi so sánh). Nói rõ khi không chắc, không bịa nghĩa hay quy tắc.`;
}

export const newState = () => ({ ncc: 'gemini', model: {}, key: {}, tay: {}, muc: {}, tim: {}, auto: {}, lastKey: {}, cool: {}, chon: {}, msgs: [], busy: false });

// Nhiều API key cho mỗi nhà cung cấp: lưu thành một chuỗi, mỗi key một dòng.
export const keysOf = (a, ncc) => String(a.key[ncc || a.ncc] || '').split('\n').map((x) => x.trim()).filter(Boolean);

// Các trường được lưu lên máy (không gồm tin nhắn).
export const savedFields = (a) => ({ ncc: a.ncc, key: { ...a.key }, model: { ...a.model }, tay: { ...a.tay }, muc: { ...a.muc }, kt: a.kt !== false, chon: Object.fromEntries(Object.entries(a.chon || {}).map(([k, v]) => [k, [...v]])) });
export function applySaved(a, x) {
  if (!x || typeof x !== 'object') return a;
  if (NCC[x.ncc]) a.ncc = x.ncc;
  for (const k of ['key', 'model', 'tay', 'muc']) if (x[k] && typeof x[k] === 'object') a[k] = { ...x[k] };
  if (x.kt === false) a.kt = false;
  if (x.chon && typeof x.chon === 'object') for (const k of Object.keys(NCC)) if (Array.isArray(x.chon[k])) a.chon[k] = x.chon[k].filter((m) => typeof m === 'string').slice(0, 40);
  return a;
}

// Nhập nhanh từ tệp .txt (không gửi đi đâu). Nhận key theo hình dạng: Gemini "AIza…", ChatGPT "sk-…".
// Không thấy key nào đúng hình dạng thì mỗi dòng dài >= 20 ký tự, không dấu cách coi là key của nhà cung cấp đang chọn (có thể kèm "TEN=" ở đầu dòng).
// Mỗi tab chỉ nhận key của chính nó; key của nhà cung cấp kia bị bỏ qua. Không bao giờ trả lại nội dung dòng không hợp lệ.
export const KEYFILE_MAX_BYTES = 200 * 1024;
export const KEYFILE_MAX_KEYS = 20;
export function extractKeys(text, ncc) {
  const out = { gemini: [], openai: [] }, add = (k, v) => { if (!out[k].includes(v)) out[k].push(v); };
  const t = String(text).replace(/^\uFEFF/, '');
  (t.match(/AIza[0-9A-Za-z_-]{35}/g) || []).forEach((v) => add('gemini', v));
  (t.match(/sk-[A-Za-z0-9_-]{20,}/g) || []).forEach((v) => add('openai', v));
  if (!out.gemini.length && !out.openai.length) {
    for (const ln of t.split(/\r?\n/)) {
      const k = ln.trim().replace(/^.*[=:]\s*/, '').replace(/^["']|["']$/g, '').trim();
      if (k.length >= 20 && !/\s/.test(k) && /^[A-Za-z0-9_\-.]+$/.test(k)) add(ncc, k);
    }
  }
  return out;
}
// existing: các key đang có của nhà cung cấp ncc. Trả về key mới (đã gộp, không trùng), số key thêm, trùng, và số key của tab khác bị bỏ qua.
export function parseKeyFile(text, ncc, existing = []) {
  const found = extractKeys(text, ncc);
  const other = Object.keys(found).filter((k) => k !== ncc).reduce((n, k) => n + found[k].length, 0);
  const keys = [...existing];
  let added = 0, dup = 0;
  for (const k of found[ncc]) { if (keys.includes(k)) dup++; else if (keys.length < KEYFILE_MAX_KEYS) { keys.push(k); added++; } }
  return { keys, added, dup, other };
}
export const maskKey = (k) => '…' + String(k).slice(-4);

export function errMsg(status, ncc) {
  const ten = (NCC[ncc] || NCC.gemini).ten;
  if (status === 400) return 'Yêu cầu không hợp lệ (kiểm tra tên mô hình).';
  if (status === 401 || status === 403) return 'API key không đúng hoặc chưa được cấp quyền.';
  if (status === 404) return 'Không tìm thấy mô hình này (kiểm tra tên mô hình).';
  if (status === 429) return 'Đã vượt hạn mức hoặc gửi quá nhanh. Thử lại sau.';
  if (status >= 500) return 'Máy chủ ' + ten + ' đang lỗi. Thử lại sau.';
  return 'Lỗi ' + status + ' từ ' + ten + '.';
}

// Đọc luồng SSE: gọi onData cho từng đối tượng JSON trong các dòng "data: ..."
export async function readSSE(res, onData) {
  const rd = res.body.getReader(), dec = new TextDecoder();
  let buf = '';
  const line1 = (raw) => {
    const line = raw.replace(/\r$/, '');
    if (!line.startsWith('data:')) return;
    const d = line.slice(5).trim();
    if (!d || d === '[DONE]') return;
    try { onData(JSON.parse(d)); } catch { /* dòng không phải JSON: bỏ qua */ }
  };
  for (;;) {
    const { done, value } = await rd.read();
    if (done) break;
    buf += dec.decode(value, { stream: true });
    let k;
    while ((k = buf.indexOf('\n')) >= 0) { line1(buf.slice(0, k)); buf = buf.slice(k + 1); }
  }
  line1(buf);
}

// Chọn tìm web (Gemini): Tự động chỉ khi câu hỏi nhờ tra cứu.
export const CAN_TIM = /tìm|link|liên kết|đường dẫn|video|youtube|nguồn|tài liệu|bài báo|mới nhất|cập nhật|hiện nay|website|trang web|202\d|sai rồi|nhầm|không đúng|đính chính/i;

// Giảm "suy nghĩ" để trả lời nhanh; trả null nếu mô hình không hỗ trợ.
export function thinkingConfig(model) {
  const m = /gemini-(\d+(?:\.\d+)?)/.exec(model); if (!m) return null;
  const v = parseFloat(m[1]);
  if (v >= 3) return { thinkingLevel: 'low' };
  if (v >= 2.5 && /flash/.test(model) && !/lite/.test(model)) return { thinkingBudget: 0 };
  return null;
}

// Gọi một (key, mô hình). onChunk(text) nhận từng đoạn chữ khi AI đang viết. Trả về toàn bộ câu trả lời.
export async function callOnce(a, hist, model, onChunk, key, env = {}) {
  const ncc = a.ncc, ten = NCC[ncc].ten;
  const toast = env.toast || (() => {});
  const fetchFn = env.fetch || globalThis.fetch.bind(globalThis);
  const ctrl = new AbortController(), to = setTimeout(() => ctrl.abort(), 180000);
  a.ctrl = ctrl;
  let out = '', tk = null, web = false, nguon = [], idleT = 0, idleHit = false, got = false, ly = ''; // ly: lý do Google ghi khi không trả nội dung
  const giay = () => (got ? (a.web ? 75 : 40) : (env.wait && !a.web ? env.wait : (a.web ? 45 : 15)));
  // không nhận được dữ liệu nào trong một lúc thì coi là mô hình đang kẹt: ngắt để chuyển mô hình khác
  const reset = () => { clearTimeout(idleT); idleT = setTimeout(() => { idleHit = true; ctrl.abort(); }, giay() * 1000); };
  const retry = () => { clearTimeout(to); return callOnce(a, hist, model, onChunk, key, env); };
  try {
    let url, headers, body;
    if (ncc === 'gemini') {
      url = 'https://generativelanguage.googleapis.com/v1beta/models/' + encodeURIComponent(model) + ':streamGenerateContent?alt=sse';
      headers = { 'Content-Type': 'application/json', 'x-goog-api-key': key };
      body = { systemInstruction: { parts: [{ text: systemPrompt() }] }, contents: hist.map((m) => ({ role: m.role === 'user' ? 'user' : 'model', parts: [{ text: m.text }] })) };
      tk = !a.tay[ncc] && !(a.khongTk || {})[model] ? thinkingConfig(model) : null;
      if (tk) body.generationConfig = { thinkingConfig: tk };
      web = !!a.web && !a.khongWeb && !((a.webNghiDen || 0) > Date.now());
      if (web) body.tools = [{ google_search: {} }];
    } else {
      url = 'https://api.openai.com/v1/chat/completions';
      headers = { 'Content-Type': 'application/json', Authorization: 'Bearer ' + key };
      body = { model, stream: true, messages: [{ role: 'system', content: systemPrompt() }].concat(hist.map((m) => ({ role: m.role === 'user' ? 'user' : 'assistant', content: m.text }))) };
    }
    reset();
    const r = await fetchFn(url, { method: 'POST', headers, body: JSON.stringify(body), signal: ctrl.signal, credentials: 'omit', referrerPolicy: 'no-referrer' });
    if (!r.ok) {
      let code = '', raw = '', detail = '', quota = '';
      try {
        const ej = await r.json();
        raw = JSON.stringify(ej).toLowerCase().slice(0, 4000);
        quota = (/"quotaid":\s*"([^"]+)"/.exec(raw) || [])[1] || '';
        code = String((ej.error && (ej.error.code || ej.error.type || ej.error.status)) || '');
        detail = String((ej.error && ej.error.message) || '').replace(/\s+/g, ' ').slice(0, 220);
      } catch { /* không có JSON */ }
      if (web && r.status === 429 && /ground|search/.test(raw)) { // hết hạn mức RIÊNG của công cụ tìm kiếm: tắt tìm web một lúc, hỏi lại không kèm
        a.webNghiDen = Date.now() + 30 * 60000; toast('Hết hạn mức tìm web của Google, tạm tắt tìm web 30 phút.');
        return retry();
      }
      if (web && r.status === 400 && /google_search|tool/.test(raw)) { a.khongWeb = true; return retry(); }
      if (tk && r.status === 400 && /thinking/.test(raw)) { (a.khongTk || (a.khongTk = {}))[model] = true; return retry(); }
      const keyLoi = r.status === 401 || (r.status === 400 && /api_key_invalid|api key not valid|invalid_api_key/.test(raw));
      const msg = keyLoi ? 'API key không hợp lệ (kiểm tra lại đã dán đủ và đúng chưa).'
        : code === 'insufficient_quota' ? 'Tài khoản ' + ten + ' đã hết hạn mức hoặc chưa có credit (insufficient_quota). Gói miễn phí thường không dùng được API ChatGPT: cần nạp credit, hoặc dùng Gemini.'
        : errMsg(r.status, ncc) + (detail ? ' (' + detail + ')' : '');
      throw Object.assign(new Error(msg), { status: r.status, code, raw, detail, quota, keyLoi });
    }
    const them = (t) => { if (t) got = true; reset(); if (t) { out += t; if (onChunk) onChunk(t); } };
    const textOf = (j) => (ncc === 'gemini'
      ? ((((j.candidates || [])[0] || {}).content || {}).parts || []).map((p) => p.text || '').join('')
      : ((((j.choices || [])[0] || {}).delta || (j.choices || [])[0] || {}).content) || (((j.choices || [])[0] || {}).message || {}).content || '');
    if (r.body && r.body.getReader) {
      await readSSE(r, (j) => {
        if (ncc === 'gemini') {
          const c0 = (j.candidates || [])[0] || {};
          if ((j.promptFeedback || {}).blockReason) ly = 'bị chặn: ' + j.promptFeedback.blockReason; else if (c0.finishReason && c0.finishReason !== 'STOP') ly = c0.finishReason;
          const gc = (c0.groundingMetadata || {}).groundingChunks; if (gc && gc.length) nguon = gc;
        }
        them(textOf(j));
      });
    } else {
      them(textOf(await r.json()));
    }
    if (out.trim() && nguon.length) { // có tìm web: nối danh sách nguồn thật (link https do Google trả về)
      const thay = new Set(), ds = [];
      nguon.forEach((c) => {
        const w = (c && c.web) || {};
        if (typeof w.uri === 'string' && /^https:\/\/[^\s()]+$/.test(w.uri) && !thay.has(w.uri)) { thay.add(w.uri); ds.push('- [' + String(w.title || w.uri).replace(/[[\]\n]/g, ' ').slice(0, 120) + '](' + w.uri + ')'); }
      });
      if (ds.length) them('\n\n**Nguồn tìm kiếm:**\n' + ds.slice(0, 8).join('\n'));
    }
    if (!out.trim()) throw Object.assign(new Error('Mô hình ' + model + ' không trả về nội dung' + (ly ? ' (' + ly + ')' : '') + '.'), { rong: true, ly }); // thử mô hình kế tiếp thay vì dừng
    return out.trim();
  } catch (e) {
    if (e.name === 'AbortError') {
      if (a.dung) throw Object.assign(new Error('Đã dừng.'), { dung: true });
      if (idleHit) {
        if (out.trim()) throw Object.assign(new Error('Kết nối bị treo giữa chừng.'), { mang: true, out });
        throw Object.assign(new Error('Mô hình ' + model + ' không phản hồi (quá ' + giay() + ' giây).'), { status: 504, treo: true, dauHan: !!(env.wait && !a.web), gio: giay() });
      }
      throw new Error('Quá thời gian chờ (180 giây).');
    }
    if (e instanceof TypeError) {
      const off = typeof navigator !== 'undefined' && navigator.onLine === false;
      throw Object.assign(new Error(off ? 'Thiết bị đang offline.' : 'Không kết nối được tới ' + ten + ' (kết nối bị ngắt hoặc máy chủ không trả lời). Thử lại.'), { mang: true, out });
    }
    throw e;
  } finally { clearTimeout(to); clearTimeout(idleT); }
}

// Tải danh sách mô hình từ nhà cung cấp (chỉ gửi API key).
export async function listModels(a, keyOv, env = {}) {
  const fetchFn = env.fetch || globalThis.fetch.bind(globalThis);
  const ncc = a.ncc, key = (keyOv || keysOf(a, ncc)[0] || '').trim();
  const ctrl = new AbortController(), to = setTimeout(() => ctrl.abort(), 30000);
  try {
    const url = ncc === 'gemini' ? 'https://generativelanguage.googleapis.com/v1beta/models?pageSize=1000' : 'https://api.openai.com/v1/models';
    const headers = ncc === 'gemini' ? { 'x-goog-api-key': key } : { Authorization: 'Bearer ' + key };
    const r = await fetchFn(url, { headers, signal: ctrl.signal, credentials: 'omit', referrerPolicy: 'no-referrer' });
    if (!r.ok) throw new Error(errMsg(r.status, ncc));
    const j = await r.json();
    let ids, kot = [];
    if (ncc === 'gemini') {
      const ms = (j.models || []).filter((m) => (m.supportedGenerationMethods || []).includes('generateContent'));
      const id = (m) => String(m.name || '').replace(/^models\//, '');
      ids = ms.map(id);
      kot = ms.filter((m) => /preview|experimental|\bbeta\b|thử nghiệm/i.test(`${m.displayName || ''} ${m.description || ''} ${m.version || ''}`)).map(id);
    } else {
      ids = (j.data || []).map((m) => String(m.id || '')).filter((id) => /^(gpt|chatgpt|o\d)/.test(id) && !/embed|tts|whisper|dall|image|audio|realtime|transcribe|moderation|search|instruct/.test(id));
    }
    ids = Array.from(new Set(ids.filter(Boolean))).sort().reverse();
    if (!ids.length) throw new Error('Không có mô hình nào phù hợp.');
    (a.chuaOnDinh || (a.chuaOnDinh = {}))[ncc] = kot;
    return ids;
  } catch (e) {
    if (e.name === 'AbortError') throw new Error('Quá thời gian chờ.');
    if (e instanceof TypeError) throw Object.assign(new Error(typeof navigator !== 'undefined' && navigator.onLine === false ? 'Thiết bị đang offline.' : 'Không kết nối được. Kiểm tra mạng.'), { mang: true });
    throw e;
  } finally { clearTimeout(to); }
}

// Sắp các mô hình người học đã tick: bản thường trước, Lite/mini/nano sau; trong mỗi nhóm bản mới nhất đến cũ nhất.
export function soSanhMoi(x, y) {
  const ver = (id) => (id.match(/\d+(\.\d+)?/g) || ['0']).map(parseFloat);
  const p = ver(x), q = ver(y), lite = (m) => (/lite|-mini|-nano/.test(m) ? 1 : 0);
  if (lite(x) !== lite(y)) return lite(x) - lite(y);
  for (let i = 0; i < Math.max(p.length, q.length); i++) { const d = (q[i] || 0) - (p[i] || 0); if (d) return d; }
  return 0;
}
export const sapMoi = (ids) => ids.slice().sort(soSanhMoi);
// Tick một mô hình: chèn đúng chỗ theo thứ tự gợi ý (không nối vào cuối), nên bỏ tick rồi tick lại thì về vị trí gợi ý.
export function chenTheoGoiY(c, m) {
  if (c.includes(m)) return;
  const k = c.findIndex((y) => soSanhMoi(m, y) < 0);
  if (k < 0) c.push(m); else c.splice(k, 0, m);
}
export const chonOf = (a, ncc) => { const c = a.chon || (a.chon = {}); return c[ncc || a.ncc] || (c[ncc || a.ncc] = []); };
// Cập nhật danh sách mô hình từ nhà cung cấp: thay danh sách cũ, cho mô hình bị đánh dấu lỗi trong phiên được thử lại; trả về phần mới / bị gỡ.
export async function lamMoiDs(a, env = {}) {
  const ncc = a.ncc, cu = (a.ds || {})[ncc] || [];
  const ids = await loadModels(a, keysOf(a), env);
  (a.ds || (a.ds = {}))[ncc] = ids; (a.dsT || (a.dsT = {}))[ncc] = Date.now(); a.loiDem = {};
  return { tong: ids.length, them: cu.length ? ids.filter((m) => !cu.includes(m)) : [], bo: cu.filter((m) => !ids.includes(m)) };
}
export const tomTatDs = (k) => 'Đã cập nhật: ' + k.tong + ' mô hình' + (k.them.length ? '. Mới: ' + k.them.slice(0, 4).join(', ') + (k.them.length > 4 ? '…' : '') : '') + (k.bo.length ? '. Đã bị gỡ: ' + k.bo.slice(0, 4).join(', ') + (k.bo.length > 4 ? '…' : '') : '') + '.';

// Chế độ TỰ ĐỘNG: ưu tiên bản Flash mới nhất, rồi Flash-Lite, rồi các bản cũ hơn (ChatGPT: mini, nano, bản thường).
export function rankModels(ncc, ids, a = {}) {
  const kot = (a.chuaOnDinh || {})[ncc] || [], dem = a.loiDem || {};
  const sach = ids.filter((i) => !kot.includes(i));
  if (sach.length) ids = sach; // bỏ bản preview/beta nếu còn bản chính thức
  const ver = (id) => (id.match(/\d+(\.\d+)?/g) || ['0']).map(parseFloat);
  const cmp = (x, y) => { const p = ver(x), q = ver(y); for (let i = 0; i < Math.max(p.length, q.length); i++) { const d = (q[i] || 0) - (p[i] || 0); if (d) return d; } return 0; };
  const loai = /image|tts|live|audio|embed|thinking|preview|exp|vision|robotics|computer|dall|whisper|transcribe|realtime|search|moderation|omni/;
  let nhom;
  if (ncc === 'gemini') {
    const f = ids.filter((i) => /flash/.test(i) && !loai.test(i));
    nhom = [f.filter((i) => !/lite/.test(i)), f.filter((i) => /lite/.test(i))];
  } else {
    const g = ids.filter((i) => /^gpt-[\d.]+o?(-mini|-nano)?$/.test(i));
    nhom = [g.filter((i) => /mini/.test(i)), g.filter((i) => /nano/.test(i)), g.filter((i) => !/mini|nano/.test(i))];
  }
  const lon = [].concat(...nhom.map((g) => g.sort(cmp)));
  const hong = (m) => ((dem[ncc + '|' + m] || 0) >= 2 ? 1 : 0); // hay lỗi máy chủ/mạng trong phiên: đẩy xuống cuối
  return lon.filter((m) => !hong(m)).concat(lon.filter(hong));
}

async function listModelsAny(a, keys, env) {
  let loi = null;
  for (const k of keys) { try { return await listModels(a, k, env); } catch (e) { loi = e; } }
  throw loi || new Error('Không tải được danh sách mô hình.');
}
export const loadModels = listModelsAny;

export function classify(e) {
  if (e.rong) return 'tai'; // mô hình trả về rỗng: coi như mô hình đó đang lỗi, sang mô hình kế
  if (e.mang) return 'mang';
  if (e.keyLoi) return 'key';
  if (e.code === 'insufficient_quota') return 'key-het';
  if (e.status === 429) return 'het';
  if (e.status === 404 || e.status === 403) return 'model';
  if (e.status >= 500 && e.status < 600) return 'tai';
  return 'khac';
}
export function loaiHan(x) {
  const q = (x.quota || '') + ' ' + (x.raw || ''), t = [];
  if (/perday|per_day/.test(q)) t.push('theo ngày'); else if (/perminute|per_minute/.test(q)) t.push('theo phút');
  if (/inputtoken|tokens/.test(q)) t.push('token'); else if (/request/.test(q)) t.push('số lượt gọi');
  if (/ground|search/.test(q)) t.push('tìm web');
  return t.length ? ' (' + t.join(', ') + ')' : '';
}
// Ghi nhận từng lần gọi theo (key, mô hình) để hiện trong "Chi tiết" của khung cài đặt (chỉ ở bộ nhớ, không lưu).
const LY_DO = { key: 'API key không hợp lệ', 'key-het': 'key hết hạn mức', model: 'không dùng được mô hình này', tai: 'máy chủ quá tải', mang: 'mất kết nối' };
const sach = (x) => String(x || '').replace(/aiza[\w-]{16,}/gi, '[ẩn]').replace(/sk-[\w-]{12,}/gi, '[ẩn]'); // không để lộ key trong chi tiết lỗi
export function ghi(a, ncc, i, m, kq, e) {
  const t = a.info || (a.info = {}), k = ncc + '|' + i + '|' + m, r = t[k] || (t[k] = { ok: 0, het: 0, loi: 0 });
  if (kq === 'ok') { r.ok++; r.lastOk = Date.now(); return; }
  if (kq === 'het') { r.het++; r.why = 'hết hạn mức' + loaiHan(e); } else { r.loi++; r.why = e && e.rong ? 'không trả nội dung' + (e.ly ? ' (' + e.ly + ')' : '') : e && e.status === 504 ? 'không phản hồi kịp (quá thời gian chờ chữ đầu tiên)' : LY_DO[kq] || 'lỗi'; }
  r.t = Date.now();
  r.last = e ? { t: r.t, kq, status: e.status || 0, code: sach(e.code), detail: sach(e.detail), quota: sach(e.quota), msg: sach(e.message), raw: sach(e.raw).slice(0, 700), rong: !!e.rong, ly: sach(e.ly), dauHan: !!e.dauHan, gio: e.gio || 0, mang: !!e.mang } : null;
}
// Giải thích lỗi và gợi ý cách sửa, dựng từ r.last (cửa sổ bấm vào một mô hình ở "Chi tiết API key")
export function giaiThichLoi(l) {
  if (l.dauHan) return ['Không ra chữ đầu tiên trong ' + l.gio + ' giây (giới hạn đang đặt cho vị trí này của mô hình).', 'Cách sửa: bỏ tick mô hình này, hoặc cho nó xuống vị trí từ thứ 5 trở đi (chờ 15 giây), hoặc thử lại lúc mạng tốt. Các bản mới nhất thường mất vài giây mới ra chữ đầu.'];
  if (l.rong) return ['Mô hình trả về rỗng' + (l.ly ? ' (lý do Google ghi: ' + l.ly + ')' : '') + '.', 'Cách sửa: thử lại; nếu lặp lại, bỏ tick mô hình này.'];
  if (l.mang) return ['Mất kết nối giữa chừng hoặc không tới được máy chủ.', 'Cách sửa: kiểm tra mạng rồi thử lại.'];
  if (l.status === 429) { const lh = loaiHan({ quota: l.quota, raw: l.raw }); return ['Hết hạn mức' + lh + '.', /theo ngày/.test(lh) ? 'Cách sửa: hạn mức theo ngày của Google làm mới khoảng 14–15 giờ (giờ Việt Nam); thêm key ở dự án Google khác để có thêm hạn mức.' : 'Cách sửa: chờ khoảng một phút rồi thử lại; hoặc thêm key ở dự án Google khác.']; }
  if (l.status === 404) return ['Mô hình không còn trong tài khoản (hoặc đã đổi tên).', 'Cách sửa: bấm "Cập nhật danh sách mô hình", bỏ tick mô hình này.'];
  if (l.status === 403) return ['Key không được phép dùng mô hình này (thường do giới hạn theo tài khoản, khu vực hoặc dự án).', 'Cách sửa: bỏ tick mô hình này hoặc dùng key của dự án khác.'];
  if (l.status === 401 || l.kq === 'key') return ['Key không hợp lệ.', 'Cách sửa: kiểm tra đã dán đủ và đúng key chưa.'];
  if (l.status === 400) return ['Yêu cầu bị từ chối (400).', 'Cách sửa: xem lời nhắn của nhà cung cấp bên dưới; có thể mô hình này không nhận một tham số của app.'];
  if (l.status >= 500) return ['Máy chủ của nhà cung cấp đang quá tải hoặc lỗi (' + l.status + ').', 'Cách sửa: thường chỉ tạm thời; thử lại sau ít phút hoặc dùng mô hình khác. Đổi key không giúp.'];
  return ['Lỗi chưa phân loại.', 'Xem lời nhắn bên dưới.'];
}
export const LY_DO_LOI = LY_DO;
// Số mili giây còn lại tới nửa đêm giờ Thái Bình Dương (lúc Google làm mới hạn mức theo ngày), cộng 2 phút an toàn
export function msDenNuaDemPT(d = new Date()) {
  try {
    const p = new Intl.DateTimeFormat('en-US', { timeZone: 'America/Los_Angeles', hour12: false, hour: 'numeric', minute: 'numeric', second: 'numeric' }).formatToParts(d);
    const g = (t) => parseInt(p.find((x) => x.type === t).value, 10);
    return (86400 - ((g('hour') % 24) * 3600 + g('minute') * 60 + g('second'))) * 1000 + 120000;
  } catch { return 30 * 60000; }
}
export const thoiGian = (sec) => (sec >= 7200 ? Math.floor(sec / 3600) + ' giờ ' + Math.round((sec % 3600) / 60) + ' phút' : sec >= 90 ? Math.round(sec / 60) + ' phút' : sec + ' giây');
// Mã băm một chiều rút gọn của key (để nhớ key đã hết hạn mức mà không lưu chính key)
export async function bamKey(k) { const b = await crypto.subtle.digest('SHA-256', new TextEncoder().encode('frA1|' + k)); return Array.from(new Uint8Array(b).slice(0, 6)).map((x) => x.toString(16).padStart(2, '0')).join(''); }
export function restMs(e, loai) {
  if (loai === 'key' || loai === 'key-het') return 30 * 60000;
  if (loai === 'model') return 15 * 60000;
  if (loai === 'tai') return 60000;
  if (loai === 'mang') return 30000;
  const raw = e.raw || '';
  if (/perday|per_day|daily/.test(raw)) return msDenNuaDemPT(); // hết hạn mức theo ngày: nghỉ tới khi Google làm mới
  const m = /"retrydelay":\s*"(\d+(?:\.\d+)?)s"/.exec(raw);
  const sec = m ? parseFloat(m[1]) : 60;
  return Math.min(10 * 60000, Math.max(15000, (sec + 1) * 1000));
}
const sleep = (ms) => new Promise((ok) => setTimeout(ok, ms));

// Thử lần lượt các key rồi tới mô hình kế tiếp. Với mỗi mô hình: key 1 -> key 2 -> ...; hết hạn mức mọi key thì sang mô hình sau.
// Tổ hợp (key, mô hình) vừa báo hết hạn mức được "nghỉ" một lúc để lần hỏi sau không phải thử lại từ đầu.
export async function askAll(a, hist, onChunk, env = {}) {
  const toast = env.toast || (() => {});
  const ncc = a.ncc, keys = keysOf(a, ncc), tay = !!a.tay[ncc];
  if (!keys.length) throw new Error('Chưa nhập API key của ' + NCC[ncc].ten + '.');
  let models, moi = '', tuChon = false; // moi: mô hình đầu danh sách; tuChon: người học tự tick danh sách mô hình
  if (tay) models = [(a.model[ncc] || NCC[ncc].model).trim()];
  else {
    let ids = (a.ds || {})[ncc];
    if (!ids) {
      try { ids = await listModelsAny(a, keys, env); } catch (e) {
        if (!e.mang || (typeof navigator !== 'undefined' && navigator.onLine === false)) throw e;
        await sleep(800); ids = await listModelsAny(a, keys, env); // lỗi mạng thoáng qua: thử lại một lần
      }
      (a.ds || (a.ds = {}))[ncc] = ids; (a.dsT || (a.dsT = {}))[ncc] = Date.now();
    }
    const chon = chonOf(a, ncc).filter((m) => ids.includes(m));
    if (chonOf(a, ncc).length && !chon.length) throw new Error('Các mô hình bạn đã tick không còn trong tài khoản. Mở Cài đặt API key → "Cập nhật danh sách mô hình" để chọn lại, hoặc bỏ tick hết để app tự chọn.');
    if (chon.length) { tuChon = true; models = chon; moi = models[0]; } // chỉ chạy các mô hình đã tick, đúng thứ tự trong bảng
    else models = rankModels(ncc, ids, a);
    if (!models.length) throw new Error('Không tìm thấy mô hình phù hợp trong tài khoản. Chọn tay và nhập tên mô hình.');
    if (tuChon) { /* giữ nguyên danh sách và thứ tự đã tick */ } else if (ncc === 'gemini') { const lite = models.filter((m) => /lite/.test(m)), chinh = models.filter((m) => !/lite/.test(m)); moi = chinh[0] || ''; models = chinh.slice(0, 6).concat(lite.slice(0, 3)); } else models = models.slice(0, 7);
  }
  if (!tay && tuChon && a.dauKT && a.dauKT[ncc] && models.includes(a.dauKT[ncc].m) && Date.now() - a.dauKT[ncc].t < 30 * 60000) { const lan = a.dauKT[ncc].m; models = [lan].concat(models.filter((x) => x !== lan)); } // kết quả test nền (30 phút): bắt đầu tại mô hình đã biết dùng được, kể cả khi dùng danh sách tự tick
  // Mô hình vừa trả lời được (trong 10 phút) thì thử trước.
  if (!tay && !tuChon) { const lan = a.auto[ncc]; if (lan && models.includes(lan) && Date.now() - (a.autoT || 0) < 600000) models = [lan].concat(models.filter((x) => x !== lan)); }
  const thuTu = keys.map((_, i) => i), nhatKy = [], now = () => Date.now(), nghi = (id) => (a.cool[id] || 0) > now();
  // Nạp lại các tổ hợp (key, mô hình) đã hết hạn mức THEO NGÀY (nhớ trên máy, chỉ lưu mã băm của key) cho tới khi hạn mức trở lại
  a.kh = a.kh || {};
  let het = {};
  if (env.het) {
    try {
      for (const k of keys) if (!a.kh[k]) a.kh[k] = await bamKey(k);
      het = await env.het.load();
      keys.forEach((k, i) => { const pre = ncc + '|' + a.kh[k] + '|'; Object.keys(het).forEach((x) => { if (x.startsWith(pre)) { const id = ncc + '|' + i + '|' + x.slice(pre.length); a.cool[id] = Math.max(a.cool[id] || 0, het[x]); } }); });
    } catch { het = {}; }
  }
  async function luot(boQua) {
    let loi = null, dem = 0;
    for (const m of models) {
      const idM = ncc + '|*|' + m;
      if (!boQua && nghi(idM)) continue;
      for (const i of thuTu) {
        const id = ncc + '|' + i + '|' + m, idKey = ncc + '|' + i + '|*';
        if (!boQua && (nghi(id) || nghi(idKey))) continue;
        dem++;
        a.thu = { model: m, key: i }; if (a.onTry) a.onTry();
        const waitM = a.waitOverride ?? waitFor(m, models, moi); // giây; 0 = chờ như thường
        const envM = !tay && models.length > 1 && waitM ? { ...env, wait: waitM } : env; // chế độ Tự động: mỗi key chờ ngắn
        try {
          let out;
          try { out = await callOnce(a, hist, m, onChunk, keys[i], envM); } catch (e0) { // lỗi mạng thoáng qua khi chưa nhận chữ nào: thử lại ngay một lần
            if (!e0.mang || (e0.out || '').trim() || a.dung || (typeof navigator !== 'undefined' && navigator.onLine === false)) throw e0;
            await sleep(800); out = await callOnce(a, hist, m, onChunk, keys[i], envM);
          }
          const doi = a.lastKey[ncc] !== undefined && a.lastKey[ncc] !== i && keys.length > 1;
          { const kx = ncc + '|' + (a.kh[keys[i]] || '') + '|' + m; if (het[kx] && env.het) { delete het[kx]; env.het.save(het).catch(() => {}); } delete a.cool[id]; } // dùng lại được: bỏ dấu hết hạn mức
          ghi(a, ncc, i, m, 'ok'); a.lastKey[ncc] = i; if (!tay) { a.auto[ncc] = m; a.autoT = Date.now(); }
          if (!tay && !tuChon && ncc === 'gemini' && /lite/.test(m) && models.some((x) => !/lite/.test(x))) toast('Đang dùng bản Flash-Lite (Flash hết hạn mức): câu trả lời có thể kém chính xác hơn.');
          (a.loiDem || (a.loiDem = {}))[ncc + '|' + m] = 0;
          if (doi) toast('Đã chuyển sang API key ' + (i + 1) + '/' + keys.length);
          return { out };
        } catch (e) {
          loi = e; const lo = classify(e);
          if (lo === 'khac') throw e;
          nhatKy.push({ m, i, e, lo }); ghi(a, ncc, i, m, lo, e);
          if (e.status === 404 && a.ds && a.ds[ncc]) a.ds[ncc] = a.ds[ncc].filter((x) => x !== m);
          if (lo === 'tai' || lo === 'mang') { const d = a.loiDem || (a.loiDem = {}); d[ncc + '|' + m] = (d[ncc + '|' + m] || 0) + 1; }
          if (lo === 'mang') {
            if (a.dung || (typeof navigator !== 'undefined' && navigator.onLine === false)) throw e;
            if ((e.out || '').trim()) { // đã nhận một phần rồi mới bị ngắt: giữ phần đã có, không hỏi lại (tránh lặp chữ)
              const gc = '\n\n_(Kết nối bị ngắt giữa chừng, câu trả lời có thể chưa đầy đủ. Hãy hỏi lại nếu cần.)_';
              if (onChunk) onChunk(gc);
              return { out: e.out.trim() + gc };
            }
            a.cool[idM] = now() + restMs(e, lo); break;
          }
          if (lo === 'tai' && e.treo && envM.wait && i < thuTu.length - 1) { a.cool[id] = now() + restMs(e, lo); continue; } // treo ở key này: thử key kế tiếp (mỗi key chờ ngắn)
          if (lo === 'tai') { a.cool[idM] = now() + restMs(e, lo); break; }
          { const ms = restMs(e, lo); a.cool[lo === 'key' || lo === 'key-het' ? idKey : id] = now() + ms;
            if (lo === 'het' && ms > 60 * 60000 && a.kh[keys[i]] && env.het) { het[ncc + '|' + a.kh[keys[i]] + '|' + m] = now() + ms; env.het.save(het).catch(() => {}); } } // hết hạn mức theo ngày: nhớ trên máy
        }
      }
    }
    return { loi, dem };
  }
  let r = await luot(false);
  if (r.out !== undefined) return r.out;
  if (!r.dem) { // tất cả đang "nghỉ": không gọi lại (tránh đốt thêm hạn mức), trừ khi người học bấm "Thử lại ngay"
    if (!a.chiThu) {
      let soon = Infinity;
      for (const m of models) for (const i of thuTu) { const t = Math.max(a.cool[ncc + '|' + i + '|' + m] || 0, a.cool[ncc + '|' + i + '|*'] || 0, a.cool[ncc + '|*|' + m] || 0); if (t > now() && t < soon) soon = t; }
      const giay = soon === Infinity ? 60 : Math.max(5, Math.round((soon - now()) / 1000));
      throw Object.assign(new Error('Các mô hình/API key đang tạm nghỉ vì vừa hết hạn mức hoặc lỗi. Thử lại sau khoảng ' + thoiGian(giay) + ', hoặc bấm "Thử lại ngay".'), { status: 429, nghi: true });
    }
    r = await luot(true); if (r.out !== undefined) return r.out;
  }
  const e = r.loi;
  const nhan = (x) => (x.keyLoi ? 'API key không hợp lệ' : x.status === 429 || x.code === 'insufficient_quota' ? 'hết hạn mức' + loaiHan(x) : x.rong ? 'không trả nội dung' + (x.ly ? ' (' + x.ly + ')' : '') : x.status === 404 ? 'không tìm thấy mô hình' : x.status >= 500 ? 'máy chủ lỗi' : x.mang ? 'lỗi mạng' : 'lỗi ' + (x.status || ''));
  const duy = [], thay = new Set();
  for (const t of nhatKy) { const k = t.m + '|' + nhan(t.e); if (!thay.has(k)) { thay.add(k); duy.push('• ' + t.m + ': ' + nhan(t.e)); } }
  if (!e || !nhatKy.length) throw e;
  if (keys.length > 1 && nhatKy.every((t) => t.e.status === 429 || t.e.keyLoi)) throw Object.assign(new Error('Tất cả ' + keys.length + ' API key đều không dùng được lúc này (hết hạn mức hoặc không hợp lệ). Đợi một lúc, hoặc thêm API key khác.'), { status: e.status });
  if (duy.length > 1) throw Object.assign(new Error('Các mô hình đã thử đều không trả lời được:\n' + duy.join('\n') + '\nHãy thử lại sau ít phút hoặc thêm API key khác.'), { status: e.status });
  throw e;
}

// ===== Kiểm tra hạn mức khi mở khung chat (chỉ Gemini) =====
// Mỗi phiên (chưa hỏi lần nào) gửi vài yêu cầu RẤT NHỎ (nội dung cố định "1+1=? Chỉ trả lời một chữ số.", tối đa 1 token) tới chính máy chủ Gemini,
// để biết key/mô hình nào còn dùng được. Mô hình 1 với TẤT CẢ key trước, rồi mới hạ xuống mô hình sau, tới khi gặp mô hình dùng được.
export async function thamDo(a, key, model, giay, env = {}) {
  const fetchFn = env.fetch || globalThis.fetch.bind(globalThis);
  const ctrl = new AbortController(), to = setTimeout(() => ctrl.abort(), giay * 1000);
  try {
    const r = await fetchFn('https://generativelanguage.googleapis.com/v1beta/models/' + encodeURIComponent(model) + ':generateContent', {
      method: 'POST', headers: { 'Content-Type': 'application/json', 'x-goog-api-key': key },
      body: JSON.stringify({ contents: [{ role: 'user', parts: [{ text: '1+1=? Chỉ trả lời một chữ số.' }] }], generationConfig: { maxOutputTokens: 1 } }),
      signal: ctrl.signal, credentials: 'omit', referrerPolicy: 'no-referrer' });
    if (r.ok) { try { await r.json(); } catch { /* bỏ qua */ } return null; }
    let raw = '', code = '', detail = '', quota = '';
    try { const ej = await r.json(); raw = JSON.stringify(ej).toLowerCase().slice(0, 4000); quota = (/"quotaid":\s*"([^"]+)"/.exec(raw) || [])[1] || ''; code = String((ej.error && (ej.error.code || ej.error.type || ej.error.status)) || ''); detail = String((ej.error && ej.error.message) || '').replace(/\s+/g, ' ').slice(0, 240); } catch { /* bỏ qua */ }
    const er = new Error('HTTP ' + r.status);
    Object.assign(er, { status: r.status, code, raw, detail, quota, keyLoi: r.status === 401 || (r.status === 400 && /api_key_invalid|api key not valid/.test(raw)) });
    return er;
  } catch (e) {
    const er = new Error(e.name === 'AbortError' ? 'Không phản hồi kịp' : 'Mất kết nối');
    if (e.name === 'AbortError') Object.assign(er, { status: 504, dauHan: true, gio: giay }); else er.mang = true;
    return er;
  } finally { clearTimeout(to); }
}

// Trả về { thang, ha, hong[] } hoặc { khongAi: true } khi chưa mô hình nào dùng được; null khi bỏ qua / bị dừng.
export async function kiemTraHanMuc(a, env = {}) {
  const ncc = 'gemini', keys = keysOf(a, ncc), now = () => Date.now();
  if (a.kt === false || a.daKiemTra || a.busy || a.ncc !== ncc || !keys.length || (typeof navigator !== 'undefined' && navigator.onLine === false)) return null;
  a.daKiemTra = true; a.dungKT = false;
  try {
    a.kh = a.kh || {};
    for (const k of keys) if (!a.kh[k]) a.kh[k] = await bamKey(k);
    let het = env.het ? await env.het.load() : {};
    keys.forEach((k, i) => { const pre = ncc + '|' + a.kh[k] + '|'; Object.keys(het).forEach((x) => { if (x.startsWith(pre)) { const id = ncc + '|' + i + '|' + x.slice(pre.length); a.cool[id] = Math.max(a.cool[id] || 0, het[x]); } }); });
    let ids = (a.ds || {})[ncc];
    if (!ids) { ids = await listModelsAny(a, keys, env); (a.ds || (a.ds = {}))[ncc] = ids; (a.dsT || (a.dsT = {}))[ncc] = Date.now(); }
    const tick = chonOf(a, ncc).filter((m) => ids.includes(m)), tuChon = tick.length > 0;
    let models, moi = '';
    if (tuChon) { models = tick; moi = tick[0]; }
    else { const xs = rankModels(ncc, ids, a), lite = xs.filter((m) => /lite/.test(m)), chinh = xs.filter((m) => !/lite/.test(m)); moi = chinh[0] || ''; models = chinh.slice(0, 6).concat(lite.slice(0, 3)); }
    const gioCho = (m, p) => (m === moi ? 5 : [5, 5, 5, 5][p] || 15); // riêng khi tự kiểm tra: mô hình 1–4 chờ 5 giây, còn lại 15 giây
    let thang = null; const ketQuaMo = [];
    for (let p = 0; p < Math.min(models.length, 6) && !thang; p++) {
      const m = models[p];
      if ((a.cool[ncc + '|*|' + m] || 0) > now()) { ketQuaMo.push({ m }); continue; }
      const kqM = [];
      for (let i = 0; i < keys.length; i++) {
        if (a.dungKT || a.busy) return null;
        const k = keys[i], id = ncc + '|' + i + '|' + m;
        if ((a.cool[id] || 0) > now() || (a.cool[ncc + '|' + i + '|*'] || 0) > now()) { kqM.push({ i, nghi: true }); continue; } // đã biết đang nghỉ
        const e = await thamDo(a, k, m, gioCho(m, p), env);
        if (a.dungKT) return null;
        if (!e) {
          const kx = ncc + '|' + a.kh[k] + '|' + m; if (het[kx] && env.het) { delete het[kx]; env.het.save(het).catch(() => {}); }
          delete a.cool[id]; ghi(a, ncc, i, m, 'ok'); kqM.push({ i, ok: true }); continue;
        }
        const lo = classify(e); ghi(a, ncc, i, m, lo === 'khac' ? 'loi' : lo, e);
        if (lo === 'mang' && typeof navigator !== 'undefined' && navigator.onLine === false) return null;
        if (e.dauHan) { kqM.push({ i, loi: 'chưa phản hồi kịp trong ' + e.gio + ' giây' }); continue; } // test nền chậm không nói lên mô hình hỏng: KHÔNG cho nghỉ, thử key kế
        const ms = restMs(e, lo === 'khac' ? 'het' : lo);
        if (lo === 'key' || lo === 'key-het') { a.cool[ncc + '|' + i + '|*'] = now() + ms; kqM.push({ i, loi: lo === 'key' ? 'key không hợp lệ' : 'hết hạn mức' }); continue; }
        if (lo === 'tai' || lo === 'mang') { a.cool[ncc + '|*|' + m] = now() + ms; kqM.push({ i, loi: 'máy chủ quá tải hoặc không phản hồi kịp' }); break; } // lỗi theo mô hình: không thử tiếp các key, hạ mô hình
        a.cool[id] = now() + ms;
        if (lo === 'het' && ms > 60 * 60000 && env.het) { het[ncc + '|' + a.kh[k] + '|' + m] = now() + ms; env.het.save(het).catch(() => {}); }
        kqM.push({ i, loi: lo === 'het' ? 'hết hạn mức' + loaiHan(e) : 'lỗi' });
      }
      ketQuaMo.push({ m, kq: kqM });
      if (kqM.some((x) => x.ok)) thang = { m, kq: kqM };
    }
    if (a.dungKT) return null;
    if (thang) {
      const dung = thang.kq.filter((x) => x.ok).map((x) => x.i);
      if (!tuChon) { a.auto[ncc] = thang.m; a.autoT = Date.now(); } else (a.dauKT || (a.dauKT = {}))[ncc] = { m: thang.m, t: Date.now() }; // mô hình dùng được tốt nhất: hỏi lần đầu đi thẳng vào đó
      a.lastKey[ncc] = dung[0];
      return { thang: thang.m, ha: ketQuaMo.filter((x) => x.m !== thang.m).length, hong: thang.kq.filter((x) => x.loi).map((x) => 'key ' + (x.i + 1) + ' ' + x.loi) };
    }
    return ketQuaMo.length ? { khongAi: true } : null;
  } catch { return null; } // kiểm tra nền thất bại: bỏ qua, lần hỏi thật sẽ tự xử lý
}
export const tomTatKiemTra = (r) => !r ? '' : r.khongAi
  ? 'Kiểm tra hạn mức: chưa mô hình nào dùng được với các key hiện có (hết hạn mức hoặc lỗi). Xem "Chi tiết" của từng key.'
  : (r.hong.length || r.ha ? 'Kiểm tra hạn mức: dùng ' + r.thang + (r.ha ? ' (đã hạ qua ' + r.ha + ' mô hình ưu tiên hơn không dùng được)' : '') + (r.hong.length ? '; ' + r.hong.join('; ') : '') + '.' : '');

// Nút "Thử lại" ở Chi tiết key: gửi đúng MỘT yêu cầu thử (cùng nội dung cố định như test nền) cho cặp (key, mô hình), chỉ Gemini.
export async function thuMot(a, i, m, env = {}) {
  const ncc = 'gemini', k = keysOf(a, ncc)[i];
  if (!k || a.ncc !== ncc) return null;
  a.kh = a.kh || {}; if (!a.kh[k]) a.kh[k] = await bamKey(k);
  const id = ncc + '|' + i + '|' + m, e = await thamDo(a, k, m, 15, env), now = Date.now(), kx = ncc + '|' + a.kh[k] + '|' + m;
  if (!e) {
    if (env.het) { const het = await env.het.load(); if (het[kx]) { delete het[kx]; await env.het.save(het).catch(() => {}); } }
    delete a.cool[id]; delete a.cool[ncc + '|*|' + m]; delete a.cool[ncc + '|' + i + '|*']; ghi(a, ncc, i, m, 'ok'); return { ok: true };
  }
  const lo = classify(e); ghi(a, ncc, i, m, lo, e);
  if (e.dauHan) return { e, lo }; // chậm chưa nói lên mô hình hỏng: ghi lại nhưng không cho nghỉ
  const ms = restMs(e, lo === 'khac' ? 'het' : lo);
  if (lo === 'key' || lo === 'key-het') a.cool[ncc + '|' + i + '|*'] = now + ms;
  else if (lo === 'tai' || lo === 'mang') a.cool[ncc + '|*|' + m] = now + ms;
  else {
    a.cool[id] = now + ms;
    if (lo === 'het' && ms > 60 * 60000 && env.het) { const het = await env.het.load(); het[kx] = now + ms; await env.het.save(het).catch(() => {}); }
  }
  return { e, lo };
}
