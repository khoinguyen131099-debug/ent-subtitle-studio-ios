// Vẽ câu trả lời của AI (markdown rút gọn) bằng DOM; không dùng innerHTML. Liên kết chỉ cho https và mở tab mới.
import { h } from './dom.js';

const INLINE = /(<br\s*\/?>|\[[^\]\n]+\]\(https?:\/\/[^\s)]+\)|https?:\/\/[^\s<>()[\]"']+|\*\*\*[^*\n]+?\*\*\*|\*\*[^*\n]+?\*\*|__[^_\n]+?__|`[^`\n]+?`|\*(?![\s*])[^*\n]+?\*|(?<![\w])_(?![\s_])[^_\n]+?_(?![\w]))/g;

function inline(el, text) {
  const re = new RegExp(INLINE.source, 'g');
  let pos = 0, m;
  while ((m = re.exec(text))) {
    if (m.index > pos) el.append(document.createTextNode(text.slice(pos, m.index)));
    let t = m[0];
    if (/^<br/i.test(t)) { el.append(h('br')); pos = m.index + t.length; continue; }
    if (t[0] === '[' || t.startsWith('http')) {
      let txt, url, tail = '';
      if (t[0] === '[') { const k = t.lastIndexOf(']('); txt = t.slice(1, k); url = t.slice(k + 2, -1); }
      else { const z = /[.,;:!?'"]+$/.exec(t); if (z) { tail = z[0]; t = t.slice(0, -tail.length); } txt = url = t; }
      let ok = null;
      try { const u = new URL(url); if (u.protocol === 'https:') ok = u.href; } catch { /* địa chỉ hỏng */ }
      if (ok) el.append(h('a', { class: 'ai-a', href: ok, target: '_blank', rel: 'noopener noreferrer nofollow', title: ok }, txt));
      else el.append(document.createTextNode(txt));
      if (tail) el.append(document.createTextNode(tail));
      pos = m.index + m[0].length; continue;
    }
    if (t.startsWith('***')) el.append(h('strong', null, h('em', null, t.slice(3, -3))));
    else if (t.startsWith('**') || t.startsWith('__')) { const b = h('strong'); inline(b, t.slice(2, -2)); el.append(b); }
    else if (t[0] === '`') el.append(h('code', null, t.slice(1, -1)));
    else el.append(h('em', null, t.slice(1, -1)));
    pos = m.index + t.length;
  }
  if (pos < text.length) el.append(document.createTextNode(text.slice(pos)));
}

export function renderMd(root, text) {
  root.replaceChildren();
  const lines = String(text).replace(/\r/g, '').split('\n');
  let i = 0, para = [], list = null, listTag = '';
  const flushP = () => { if (para.length) { const p = h('p'); para.forEach((l, k) => { if (k) p.append(h('br')); inline(p, l); }); root.append(p); para = []; } };
  const flushL = () => { list = null; listTag = ''; };
  const cellsOf = (l) => l.trim().replace(/^\||\|$/g, '').split('|').map((c) => c.trim());
  while (i < lines.length) {
    const ln = lines[i];
    if (/^\s*```/.test(ln)) {
      flushP(); flushL(); const code = []; i++;
      while (i < lines.length && !/^\s*```/.test(lines[i])) code.push(lines[i++]);
      i++; root.append(h('pre', null, h('code', null, code.join('\n')))); continue;
    }
    if (!ln.trim()) { flushP(); flushL(); i++; continue; }
    let m;
    if ((m = /^\s{0,3}(#{1,6})\s+(.*)$/.exec(ln))) { flushP(); flushL(); const hd = h('div', { class: 'ai-h' }); inline(hd, m[2].replace(/\s*#+\s*$/, '')); root.append(hd); i++; continue; }
    if (/^\s*([-*_])\s*(\1\s*){2,}$/.test(ln)) { flushP(); flushL(); root.append(h('hr')); i++; continue; }
    if (/^\s*\|.*\|\s*$/.test(ln) && i + 1 < lines.length && /^\s*\|?\s*:?-{2,}:?\s*(\|\s*:?-{2,}:?\s*)*\|?\s*$/.test(lines[i + 1])) {
      flushP(); flushL();
      const tb = h('table', { class: 'ai-tb' }), th = h('tr');
      cellsOf(ln).forEach((c) => { const x = h('th'); inline(x, c); th.append(x); });
      tb.append(h('thead', null, th));
      const bd = h('tbody'); i += 2;
      while (i < lines.length && /^\s*\|.*\|\s*$/.test(lines[i])) { const tr = h('tr'); cellsOf(lines[i]).forEach((c) => { const x = h('td'); inline(x, c); tr.append(x); }); bd.append(tr); i++; }
      tb.append(bd); root.append(h('div', { class: 'ai-tbw' }, tb)); continue;
    }
    if ((m = /^(\s*)>\s?(.*)$/.exec(ln))) { flushP(); flushL(); const q = h('div', { class: 'ai-q' }); inline(q, m[2]); root.append(q); i++; continue; }
    if ((m = /^(\s*)([-*+•])\s+(.*)$/.exec(ln)) || (m = /^(\s*)(\d+)[.)]\s+(.*)$/.exec(ln))) {
      flushP();
      const tag = /\d/.test(m[2]) ? 'ol' : 'ul', lvl = Math.min(2, Math.floor(m[1].replace(/\t/g, '  ').length / 2));
      if (!list || listTag !== tag || list._lvl !== lvl) { list = h(tag, { class: 'ai-l l' + lvl }); list._lvl = lvl; listTag = tag; if (tag === 'ol') list.setAttribute('start', m[2]); root.append(list); }
      const li = h('li'); inline(li, m[3]); list.append(li); i++; continue;
    }
    flushL(); para.push(ln.trim()); i++;
  }
  flushP();
}
