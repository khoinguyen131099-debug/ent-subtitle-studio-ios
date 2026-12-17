// Hàng nút chọn nhóm trình độ (A1, A2…), chọn được nhiều nhóm, luôn giữ ít nhất một nhóm.
import { h } from '../ui/dom.js';
import { levelGroups, toggleLevel, loadLevels, saveLevels, USER_LEVEL } from '../core/level-filter.js';

function storage() {
  try { return window.localStorage; } catch { return null; }
}

// Trả về { levels: Set, node, groups }. onChange(levels) được gọi sau khi người dùng bấm.
// ensure: một nhóm phải đang được chọn lúc mở (không lưu), dùng khi nhảy tới một mục cụ thể từ ô tìm kiếm.
export function levelPicker(items, kind, onChange, { ensure = null } = {}) {
  const groups = levelGroups(items);
  const ids = groups.filter((g) => g.count > 0).map((g) => g.level); // chỉ nhóm đã có mục mới chọn được
  const st = storage();
  const saved = st ? loadLevels(st, kind, ids) : null;
  const state = { levels: new Set(saved || ids) };
  if (ensure && ids.includes(ensure)) state.levels.add(ensure);
  const node = h('div', { class: 'chips', role: 'group', 'aria-label': 'Chọn nhóm trình độ', 'data-testid': kind + '-levels' });
  function draw() {
    node.replaceChildren(...groups.map((g) => h('button', {
      type: 'button', class: 'chip' + (state.levels.has(g.level) ? ' on' : ''), 'aria-pressed': String(state.levels.has(g.level)), 'data-level': g.level,
      disabled: g.count === 0,
      onclick: () => { state.levels = toggleLevel(state.levels, g.level); if (st) saveLevels(st, kind, state.levels, ids); draw(); onChange(state.levels); },
    }, g.count ? `${g.level} · ${g.count}` : `${g.level} · ${g.level === USER_LEVEL ? 'chưa có' : 'sắp có'}`)));
  }
  draw();
  return { state, node, groups, available: ids.length };
}
