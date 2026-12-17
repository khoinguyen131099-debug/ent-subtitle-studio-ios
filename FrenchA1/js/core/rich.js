// Định dạng chữ gọn cho nội dung (Leçon, ngữ pháp, giải thích bài tập). Không dùng HTML thô: chỉ các dấu sau.
//   **đậm**   *nghiêng*   __gạch chân__   ==tô nền vàng==
//   {đỏ:chữ}  {xanh:chữ}  {lục:chữ}  {cam:chữ}  {tím:chữ}  {xám:chữ}   (không dấu cũng được: do, luc, tim, xam)
//   :ok: ✓   :no: ✗   :warn: ⚠   :star: ★   :arrow: →   :idea: 💡   :pen: ✎   :ear: 🔊
// Dấu mở mà không có dấu đóng thì giữ nguyên như chữ thường. Các dấu lồng nhau được.
export const COLORS = { 'đỏ': 'red', do: 'red', xanh: 'blue', 'lục': 'green', luc: 'green', cam: 'orange', 'tím': 'purple', tim: 'purple', 'xám': 'gray', xam: 'gray' };
export const SYMBOLS = { ok: '✓', no: '✗', warn: '⚠', star: '★', arrow: '→', idea: '💡', pen: '✎', ear: '🔊' };
const KINDS = { '**': 'b', '*': 'i', '__': 'u', '==': 'mark' };
const RX = new RegExp('\\*\\*|\\*|__|==|\\{(' + Object.keys(COLORS).join('|') + '):|\\}|:(' + Object.keys(SYMBOLS).join('|') + '):', 'g');

// Trả về cây: [{ text } | { tag: 'b'|'i'|'u'|'mark'|'c', color?, kids: [...] }]
export function parseRich(input) {
  const s = String(input ?? '');
  const root = { kids: [] }, stack = [root];
  const top = () => stack[stack.length - 1];
  const text = (t) => { if (!t) return; const k = top().kids, l = k[k.length - 1]; if (l && l.text != null) l.text += t; else k.push({ text: t }); };
  const unwind = (frame) => { // dấu mở không có dấu đóng: trả về chữ thường
    const parent = stack[stack.length - 1];
    parent.kids.push({ text: frame.lit }, ...frame.kids);
  };
  let last = 0, m;
  RX.lastIndex = 0;
  while ((m = RX.exec(s))) {
    text(s.slice(last, m.index)); last = RX.lastIndex;
    const tok = m[0];
    if (m[2]) { text(SYMBOLS[m[2]]); continue; }
    if (tok === '}') {
      const k = stack.findLastIndex((f) => f.tag === 'c');
      if (k < 1) { text(tok); continue; }
      while (stack.length - 1 > k) unwind(stack.pop());
      const f = stack.pop(); top().kids.push({ tag: 'c', color: f.color, kids: f.kids });
      continue;
    }
    if (m[1]) { stack.push({ tag: 'c', color: COLORS[m[1]], lit: tok, kids: [] }); continue; }
    const tag = KINDS[tok];
    const k = stack.findLastIndex((f) => f.tag === tag);
    if (k < 1) { stack.push({ tag, lit: tok, kids: [] }); continue; }
    while (stack.length - 1 > k) unwind(stack.pop());
    const f = stack.pop(); top().kids.push({ tag, kids: f.kids });
  }
  text(s.slice(last));
  while (stack.length > 1) unwind(stack.pop());
  return root.kids;
}

// Chữ thường, đã bỏ dấu định dạng (dùng cho lời nhắn gửi AI, tìm kiếm…).
export function plainRich(input) {
  const walk = (ns) => ns.map((n) => (n.text != null ? n.text : walk(n.kids))).join('');
  return walk(parseRich(input));
}
