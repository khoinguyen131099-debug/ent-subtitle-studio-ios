// Dựng DOM từ chuỗi có định dạng (xem core/rich.js). Luôn dùng createElement/textContent, không dùng innerHTML.
import { parseRich } from '../core/rich.js';

const TAG = { b: 'strong', i: 'em', u: 'u', mark: 'mark', c: 'span' };
function build(nodes) {
  return nodes.map((n) => {
    if (n.text != null) return document.createTextNode(n.text);
    const el = document.createElement(TAG[n.tag]);
    if (n.tag === 'c') el.className = 'rc rc-' + n.color;
    el.append(...build(n.kids));
    return el;
  });
}
export const rich = (text) => build(parseRich(text));
