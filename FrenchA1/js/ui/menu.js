// Menu nổi gắn vào một nút và thông báo nhỏ, dùng cho khung Hỏi AI.
// items: {head}, {sep}, {label, sub, icon(Node), on, keep, disabled, fn}. opt: {cls, right}
import { h } from './dom.js';

let cur = null;
export function closeMenu() {
  if (!cur) return;
  const c = cur; cur = null;
  c.el.remove(); c.anchor.setAttribute('aria-expanded', 'false');
  document.removeEventListener('pointerdown', c.out, true); document.removeEventListener('keydown', c.key, true); window.removeEventListener('resize', c.rs);
}

const CHECK = 'M9 16.17 4.83 12l-1.42 1.41L9 19 21 7l-1.41-1.41z';
function svg(d) {
  const NS = 'http://www.w3.org/2000/svg', s = document.createElementNS(NS, 'svg'), p = document.createElementNS(NS, 'path');
  s.setAttribute('viewBox', '0 0 24 24'); s.setAttribute('width', '20'); s.setAttribute('height', '20'); s.setAttribute('aria-hidden', 'true');
  p.setAttribute('d', d); p.setAttribute('fill', 'currentColor'); s.append(p); return s;
}

export function openMenu(anchor, items, opt = {}) {
  if (cur && cur.anchor === anchor) { closeMenu(); return; }
  closeMenu();
  const el = h('div', { class: 'pop-menu' + (opt.cls ? ' ' + opt.cls : ''), role: 'menu' });
  for (const it of items) {
    if (!it) continue;
    if (it.sep) { el.append(h('div', { class: 'pm-sep' })); continue; }
    if (it.head) { el.append(h('div', { class: 'pm-head' }, it.head)); continue; }
    el.append(h('button', {
      type: 'button', role: 'menuitem', class: 'pm-it' + (it.on ? ' on' : ''), disabled: it.disabled || null,
      onclick: () => { if (!it.keep) closeMenu(); if (it.fn) it.fn(); },
    },
    it.icon ? h('span', { class: 'pm-ic' }, it.icon) : null,
    h('span', { class: 'pm-tx' }, h('span', { class: 'pm-l' }, it.label), it.sub ? h('span', { class: 'pm-s' }, it.sub) : null),
    it.on ? h('span', { class: 'pm-ck' }, svg(CHECK)) : null));
  }
  document.body.append(el);
  const r = anchor.getBoundingClientRect(), w = el.offsetWidth, hh = el.offsetHeight;
  const vh = window.visualViewport ? window.visualViewport.height : innerHeight, duoi = vh - r.bottom - 12, tren = r.top - 12;
  const len = hh > duoi && tren > duoi; // dưới không đủ chỗ mà phía trên rộng hơn thì mở lên trên
  let left = opt.right ? r.right - w : r.left;
  left = Math.max(8, Math.min(left, innerWidth - w - 8));
  el.style.left = left + 'px';
  if (len) { const mh = Math.max(160, tren); el.style.maxHeight = mh + 'px'; el.style.top = Math.max(8, Math.round(r.top - 6 - Math.min(hh, mh))) + 'px'; }
  else { el.style.top = Math.round(r.bottom + 6) + 'px'; el.style.maxHeight = Math.max(160, duoi) + 'px'; }
  el.style.transformOrigin = (len ? 'bottom ' : 'top ') + (opt.right ? 'right' : 'left');
  anchor.setAttribute('aria-expanded', 'true');
  const c = {
    el, anchor,
    out: (e) => { const t = e.target; if (t && t.closest && (t.closest('.pop-menu') || anchor.contains(t))) return; closeMenu(); },
    key: (e) => { if (e.key === 'Escape') { e.stopPropagation(); closeMenu(); anchor.focus(); } },
    rs: () => closeMenu(),
  };
  cur = c;
  document.addEventListener('pointerdown', c.out, true); document.addEventListener('keydown', c.key, true); window.addEventListener('resize', c.rs);
  const f = el.querySelector('.pm-it.on') || el.querySelector('.pm-it');
  if (f && !window.matchMedia('(pointer: coarse)').matches) f.focus({ preventScroll: true });
}

let toastEl = null, toastT = 0;
export function toast(text, ms = 3500) {
  if (!toastEl) { toastEl = h('div', { class: 'ai-toast', role: 'status', 'aria-live': 'polite' }); document.body.append(toastEl); }
  toastEl.textContent = text; toastEl.classList.add('show');
  clearTimeout(toastT); toastT = setTimeout(() => toastEl.classList.remove('show'), ms);
}
