// Hàng nút lọc theo loại từ (Tất cả, Danh từ, Tính từ…) cho tab Thẻ từ vựng; chọn một loại một lúc, nhớ trên máy.
import { h } from '../ui/dom.js';
import { posGroups, usablePos, ALL_POS } from '../core/vocab-filter.js';

const KEY = 'french-a1-vocab-pos';

function load() { try { return window.localStorage.getItem(KEY) || ALL_POS; } catch { return ALL_POS; } }
function save(pos) { try { window.localStorage.setItem(KEY, pos); } catch { /* không lưu được thì thôi */ } }

// getItems(): các từ trong phạm vi đang xem (đã lọc theo nhóm trình độ). Gọi refresh() khi phạm vi đổi.
// showAll: mở ở "Tất cả" (không lưu), dùng khi nhảy tới một mục cụ thể từ ô tìm kiếm.
export function posPicker(getItems, onChange, { showAll = false } = {}) {
  const state = { pos: showAll ? ALL_POS : usablePos(getItems(), load()) };
  const node = h('div', { class: 'chips', role: 'group', 'aria-label': 'Lọc theo loại từ', 'data-testid': 'vocab-pos' });
  function draw() {
    const items = getItems();
    state.pos = usablePos(items, state.pos);
    node.replaceChildren(...posGroups(items).map((g) => h('button', {
      type: 'button', class: 'chip' + (state.pos === g.pos ? ' on' : ''), 'aria-pressed': String(state.pos === g.pos), 'data-pos': g.pos,
      disabled: g.count === 0 && g.pos !== ALL_POS,
      onclick: () => { state.pos = g.pos; save(g.pos); draw(); onChange(g.pos); },
    }, `${g.label} · ${g.count}`)));
  }
  draw();
  return { state, node, refresh: draw };
}
