// Ô tìm kiếm chung: bấm kính lúp thì thả ra một ô ngay tại trang đang xem (không đổi tab).
// Gõ thì hiện gợi ý bên dưới; nhấn Enter (hoặc bấm một gợi ý) mới chuyển tới mục đó.
import { h } from '../ui/dom.js';
import { suggest, setVocabFocus, selectionQuery } from '../core/search.js';
import { buildPreview } from './search-preview.js';

const KIND_VI = { vocab: 'Từ vựng', verb: 'Động từ', grammar: 'Ngữ pháp' };

// Chuyển tới địa chỉ; nếu đã đang ở đúng địa chỉ đó thì ép vẽ lại (hashchange không tự bắn khi trùng).
function go(href) {
  if (location.hash === href) window.dispatchEvent(new HashChangeEvent('hashchange'));
  else location.hash = href;
}

// Dòng chứa chữ đã gõ, chữ khớp được tô sáng: "Mục "Quy tắc": …ça <fera> un grand salon…"
function lineNode(row) {
  const l = row.line;
  if (!l || !l.text) return null;
  const hit = l.end > l.start;
  return h('div', { class: 'search-line', 'data-testid': 'search-line' },
    row.where ? h('span', { class: 'search-where' }, row.where + ': ') : null,
    hit ? [l.text.slice(0, l.start), h('mark', { class: 'search-mark' }, l.text.slice(l.start, l.end)), l.text.slice(l.end)] : l.text);
}

// Biểu tượng "Aa" (chữ A hoa và chữ a thường) với kính lúp đè lên chữ a một chút, tự vẽ nên giống nhau trên mọi máy.
function lookupIcon() {
  const ns = 'http://www.w3.org/2000/svg';
  const svg = document.createElementNS(ns, 'svg');
  for (const [k, v] of Object.entries({ viewBox: '0 0 31 24', width: '41.3', height: '32', fill: 'none', stroke: 'currentColor', 'stroke-width': '2', 'stroke-linecap': 'round', 'stroke-linejoin': 'round', 'aria-hidden': 'true' })) svg.setAttribute(k, v);
  const add = (tag, attrs) => { const el = document.createElementNS(ns, tag); for (const [k, v] of Object.entries(attrs)) el.setAttribute(k, v); svg.append(el); };
  add('path', { d: 'M2 20 7.5 5l5.5 15M4 15h7' }); // A hoa
  add('circle', { cx: '17.2', cy: '16.6', r: '3.4' }); // thân chữ a
  add('path', { d: 'M20.6 13v7' }); // nét đứng chữ a
  add('circle', { cx: '23.6', cy: '9.6', r: '4.4', style: 'fill: var(--accent)' }); // kính lúp, nền che phần chữ a bị đè (chỉ chồng một chút)
  add('path', { d: 'm26.8 12.8 2.4 2.4' });
  return svg;
}

export function mountSearch(state, button) {
  const input = h('input', {
    type: 'search', class: 'answer-input', placeholder: 'Tìm từ, động từ, ngữ pháp…', 'aria-label': 'Tìm kiếm tất cả',
    autocomplete: 'off', autocapitalize: 'off', spellcheck: 'false', role: 'combobox', 'aria-expanded': 'false',
    'aria-controls': 'search-list', 'aria-autocomplete': 'list', 'data-testid': 'search-input',
  });
  const list = h('ul', { class: 'search-list', id: 'search-list', role: 'listbox', 'data-testid': 'search-suggestions' });
  const hint = h('p', { class: 'muted', 'data-testid': 'search-hint', 'aria-live': 'polite' });
  const detail = h('div', { class: 'search-detail', hidden: true, 'data-testid': 'search-detail' });
  const panel = h('div', { class: 'search-panel card', id: 'search-panel', hidden: true, 'data-testid': 'search-panel' }, input, hint, list, detail);
  document.querySelector('.app').append(panel);

  let rows = [];
  let active = 0;
  let inline = false; // mở từ chữ tô đen: chọn kết quả thì xem ngay trong cửa sổ, không chuyển trang đang đọc

  function mark() {
    [...list.children].forEach((li, i) => { li.setAttribute('aria-selected', String(i === active)); li.classList.toggle('on', i === active); });
    const cur = list.children[active];
    if (cur) { input.setAttribute('aria-activedescendant', cur.id); cur.scrollIntoView({ block: 'nearest' }); } else input.removeAttribute('aria-activedescendant');
  }

  function openFull(row) {
    if (row.focus) setVocabFocus(row.focus);
    close();
    go(row.href);
  }

  // Xem nhanh trong cửa sổ: ẩn danh sách, hiện nội dung kèm nút quay lại và nút mở trang đầy đủ.
  function showDetail(row) {
    const p = state.content && buildPreview(row, state.content);
    if (!p) { openFull(row); return; }
    detail.replaceChildren(
      h('div', { class: 'row' },
        h('button', { type: 'button', class: 'small', 'data-testid': 'preview-back', onclick: hideDetail }, '← Kết quả'),
        h('button', { type: 'button', class: 'small primary', 'data-testid': 'preview-open', onclick: () => openFull(row) }, 'Mở đầy đủ')),
      p.node);
    detail.hidden = false; list.hidden = true; hint.hidden = true;
  }
  function hideDetailQuiet() { detail.hidden = true; detail.replaceChildren(); list.hidden = false; hint.hidden = false; }
  function hideDetail() {
    detail.hidden = true; detail.replaceChildren(); list.hidden = false; hint.hidden = false;
    if (!(window.matchMedia && window.matchMedia('(pointer: coarse)').matches)) input.focus();
  }

  function choose(row) {
    if (!row) return;
    if (inline) showDetail(row); else openFull(row);
  }

  function draw() {
    const q = input.value;
    const content = state.content;
    rows = []; active = 0;
    if (!content) { list.replaceChildren(); hint.textContent = 'Chưa tải được nội dung học.'; }
    else if (!q.trim()) { list.replaceChildren(); hint.textContent = 'Gõ để tìm trong từ vựng, bảng chia động từ và ngữ pháp. Không cần gõ dấu.'; }
    else {
      rows = suggest(content, q);
      hint.textContent = rows.length ? (inline ? 'Chọn một gợi ý để xem ngay tại đây. Bấm ra ngoài để đóng, bạn vẫn ở trang đang đọc.' : 'Nhấn Enter để mở mục đầu tiên, hoặc chọn một gợi ý.') : 'Không tìm thấy gì. Thử gõ không dấu hoặc một phần của từ.';
      list.replaceChildren(...rows.map((row, i) => h('li', {
        id: 'search-opt-' + i, role: 'option', class: 'search-item', 'data-testid': 'search-' + row.kind, 'data-href': row.href,
        onpointerdown: (e) => e.preventDefault(), // giữ tiêu điểm ở ô nhập
        onclick: () => choose(row),
      }, h('span', { class: 'search-kind' }, KIND_VI[row.kind]), h('strong', {}, row.title), row.sub ? h('span', { class: 'muted' }, ' — ' + row.sub) : null,
        lineNode(row))));
    }
    input.setAttribute('aria-expanded', String(rows.length > 0));
    mark();
  }

  function open() {
    inline = false; hideDetailQuiet();
    panel.hidden = false; button.setAttribute('aria-expanded', 'true');
    draw(); input.focus(); input.select();
  }
  function close() {
    if (panel.hidden) return;
    panel.hidden = true; button.setAttribute('aria-expanded', 'false');
  }

  // Mở ô tìm kiếm với sẵn chữ đã tô đen. Máy cảm ứng không tự focus để bàn phím không che kết quả.
  function openWith(text) {
    inline = true; hideDetailQuiet();
    panel.hidden = false; button.setAttribute('aria-expanded', 'true');
    input.value = text; draw();
    if (!(window.matchMedia && window.matchMedia('(pointer: coarse)').matches)) { input.focus(); input.setSelectionRange(text.length, text.length); }
  }

  // Tô đen một từ hoặc cụm từ ở bất kỳ đâu trong app thì hiện nút nhỏ "Tìm"; bấm vào để tra ngay chữ đó.
  const pick = h('button', { type: 'button', class: 'sel-search', hidden: true, 'data-testid': 'selection-search', 'aria-label': 'Tìm chữ đã chọn', title: 'Tìm chữ đã chọn' }, lookupIcon());
  document.querySelector('.app').append(pick);
  let picked = '';
  const inField = (n) => { const el = n && (n.nodeType === 1 ? n : n.parentElement); return !!el && !!el.closest('input, textarea, [contenteditable=""], [contenteditable="true"], .search-panel, .sel-search, .ai-sheet, .pop-menu'); };
  function hidePick() { pick.hidden = true; picked = ''; }
  function updatePick() {
    const sel = window.getSelection && window.getSelection();
    const q = sel && !sel.isCollapsed && sel.rangeCount ? selectionQuery(sel.toString()) : '';
    if (!q || inField(sel.anchorNode) || inField(sel.focusNode)) { hidePick(); return; }
    const r = sel.getRangeAt(0).getBoundingClientRect();
    if ((!r.width && !r.height) || r.bottom < 0 || r.top > window.innerHeight) { hidePick(); return; } // vùng chọn đã cuộn khỏi màn hình
    picked = q;
    pick.hidden = false;
    // Đặt dưới chữ đã chọn (menu sao chép của iPhone nằm phía trên), kẹp trong màn hình; sát đáy thì chuyển lên trên.
    // Mũi nhọn của khung chỉ vào giữa chữ đã tô.
    const w = pick.offsetWidth || 80, hh = pick.offsetHeight || 40, gap = 12;
    let top = r.bottom + gap, above = false;
    if (top + hh > window.innerHeight - 70) { top = Math.max(8, r.top - hh - gap); above = true; }
    const left = Math.min(Math.max(8, r.left + r.width / 2 - w / 2), window.innerWidth - w - 8);
    pick.style.top = top + 'px';
    pick.style.left = left + 'px';
    pick.style.setProperty('--arrow-x', Math.min(Math.max(16, r.left + r.width / 2 - left), w - 16) + 'px');
    pick.classList.toggle('above', above);
  }
  let timer = 0;
  document.addEventListener('selectionchange', () => { clearTimeout(timer); timer = setTimeout(updatePick, 200); });
  window.addEventListener('scroll', () => { if (!pick.hidden) updatePick(); }, { passive: true });
  pick.addEventListener('pointerdown', (e) => e.preventDefault()); // giữ nguyên vùng đang tô đen
  pick.addEventListener('click', () => {
    const q = picked;
    hidePick();
    if (window.getSelection) window.getSelection().removeAllRanges();
    if (q) openWith(q);
  });

  button.addEventListener('click', () => (panel.hidden ? open() : close()));
  input.addEventListener('input', () => { hideDetailQuiet(); draw(); });
  input.addEventListener('keydown', (e) => {
    if (e.key === 'Enter') { e.preventDefault(); choose(rows[active]); }
    else if (e.key === 'ArrowDown' && rows.length) { e.preventDefault(); active = (active + 1) % rows.length; mark(); }
    else if (e.key === 'ArrowUp' && rows.length) { e.preventDefault(); active = (active - 1 + rows.length) % rows.length; mark(); }
    else if (e.key === 'Escape') { if (!detail.hidden) hideDetail(); else { close(); button.focus(); } }
  });
  document.addEventListener('pointerdown', (e) => { if (!panel.hidden && !panel.contains(e.target) && !button.contains(e.target)) close(); });
  // Máy tính (có chuột): gõ chữ hoặc ký hiệu khi chưa ở trong ô nhập nào thì tự mở ô tìm kiếm và nhập luôn ký tự đó
  const mayTinh = window.matchMedia ? window.matchMedia('(hover: hover) and (pointer: fine)') : null;
  document.addEventListener('keydown', (e) => {
    if (!mayTinh || !mayTinh.matches || !panel.hidden || e.defaultPrevented || e.isComposing) return;
    if (e.ctrlKey || e.metaKey || e.altKey || e.key.length !== 1 || e.key === ' ') return;
    const t = e.target;
    if (t && (t.isContentEditable || /^(INPUT|TEXTAREA|SELECT)$/.test(t.tagName))) return;
    if (document.documentElement.classList.contains('ai-open') || document.querySelector('[role=dialog]:not([hidden]), [role=alertdialog]:not([hidden]), dialog[open]')) return;
    e.preventDefault();
    open(); input.value = e.key; draw();
    input.setSelectionRange(input.value.length, input.value.length);
  });
  window.addEventListener('hashchange', close); // đổi trang thì đóng ô tìm kiếm
}
