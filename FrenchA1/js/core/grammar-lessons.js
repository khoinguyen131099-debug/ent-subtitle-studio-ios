// Liên kết ngữ pháp với Leçon. Hàm thuần, không đụng DOM.
// Một chủ đề ngữ pháp "thuộc" Leçon khi có bước của Leçon trỏ tới nó (steps[].grammar hoặc steps[].practice.grammar).
// Tự suy ra từ lessons.json nên thêm Leçon mới là ngữ pháp của nó tự có thẻ, không phải khai báo lại ở grammar.json.

export const NO_LESSON = 'none';
export const ALL_LESSONS = 'all';

// Tên ngắn của Leçon để dán thẻ: trường `tag` nếu có, không thì phần tiêu đề trước dấu ":" ("Leçon 35: Muốn thay đổi" → "Leçon 35").
export function lessonTag(lesson) {
  if (lesson.tag) return lesson.tag;
  const t = String(lesson.title_vi || lesson.id);
  const i = t.indexOf(':');
  return (i > 0 ? t.slice(0, i) : t).trim();
}

// Số thứ tự của Leçon: lấy số đầu tiên trong tên ngắn hoặc tiêu đề ("Leçon 10: …" → 10). Bài không có số (Leçon mẫu) xếp sau cùng.
export function lessonNumber(lesson) {
  const m = /(\d+)/.exec(lessonTag(lesson)) || /(\d+)/.exec(String(lesson.title_vi || ''));
  return m ? Number(m[1]) : Infinity;
}
const tagNumber = (tag) => { const m = /(\d+)/.exec(String(tag || '')); return m ? Number(m[1]) : Infinity; };

// Xếp Leçon từ bé đến lớn (ổn định: bằng số thì giữ thứ tự gốc).
export function sortLessons(lessons) {
  return (lessons || []).map((l, i) => ({ l, i, n: lessonNumber(l) })).sort((a, b) => (a.n === b.n ? a.i - b.i : a.n < b.n ? -1 : 1)).map((x) => x.l);
}

// Tìm Leçon theo số hoặc chữ trong tên, tiêu đề, tóm tắt, mục tiêu. q rỗng trả về tất cả. fold: hàm bỏ dấu, hạ chữ thường.
export function searchLessons(lessons, q, fold = (x) => String(x).toLowerCase()) {
  const query = fold(String(q || '').trim());
  if (!query) return lessons;
  return lessons.filter((l) => fold([lessonTag(l), l.title_vi, l.title_fr, l.summary, ...(l.goals || [])].join(' ')).includes(query));
}

// Map id chủ đề → mảng { id, tag, title } các Leçon liên quan, giữ thứ tự Leçon trong lessons.json, không trùng.
export function grammarLessons(lessons) {
  const map = new Map();
  for (const l of lessons || []) {
    const ids = new Set();
    for (const s of l.steps || []) {
      if (s.grammar) ids.add(s.grammar);
      if (s.practice && s.practice.grammar) ids.add(s.practice.grammar);
    }
    for (const g of ids) {
      if (!map.has(g)) map.set(g, []);
      map.get(g).push({ id: l.id, tag: lessonTag(l), title: l.title_vi });
    }
  }
  return map;
}

// Các nút lọc: Tất cả, từng Leçon có ngữ pháp (kèm số chủ đề), và "Chưa thuộc Leçon" nếu còn chủ đề lẻ.
export function lessonFilters(topics, map) {
  const byLesson = new Map();
  let free = 0;
  for (const t of topics) {
    const ls = map.get(t.id) || [];
    if (!ls.length) free++;
    for (const l of ls) {
      if (!byLesson.has(l.id)) byLesson.set(l.id, { id: l.id, label: l.tag, count: 0 });
      byLesson.get(l.id).count++;
    }
  }
  return [
    { id: ALL_LESSONS, label: 'Tất cả', count: topics.length },
    ...[...byLesson.values()].sort((a, b) => (tagNumber(a.label) === tagNumber(b.label) ? 0 : tagNumber(a.label) < tagNumber(b.label) ? -1 : 1)),
    ...(free && byLesson.size ? [{ id: NO_LESSON, label: 'Chưa thuộc Leçon', count: free }] : []),
  ];
}

// Xếp chủ đề theo thứ tự Leçon: chủ đề thuộc Leçon bé nhất đứng trước (nhiều Leçon thì lấy số bé nhất), Leçon không số (mẫu) sau,
// chủ đề chưa thuộc Leçon cuối cùng. Ổn định: cùng Leçon giữ thứ tự gốc.
export function sortTopicsByLesson(topics, map, desc = false) {
  const key = (t) => {
    const ls = map.get(t.id) || [];
    if (!ls.length) return Infinity; // chưa thuộc Leçon: luôn cuối, cả khi xếp giảm dần
    return Math.min(...ls.map((l) => { const n = tagNumber(l.tag); return Number.isFinite(n) ? n : 1e9; }));
  };
  const sign = desc ? -1 : 1;
  return topics.map((t, i) => ({ t, i, k: key(t) })).sort((a, b) => {
    if (a.k === b.k) return a.i - b.i;
    if (a.k === Infinity) return 1;
    if (b.k === Infinity) return -1;
    return sign * (a.k - b.k);
  }).map((x) => x.t);
}

// filter: một mã Leçon (chuỗi) hoặc mảng nhiều mã (hợp của các Leçon). Mảng rỗng hoặc có 'all' = tất cả.
export function filterByLesson(topics, map, filter) {
  const sel = Array.isArray(filter) ? filter : [filter];
  if (!sel.length || sel.includes(ALL_LESSONS) || sel.every((x) => !x)) return topics;
  return topics.filter((t) => {
    const ls = map.get(t.id) || [];
    return sel.some((f) => (f === NO_LESSON ? !ls.length : ls.some((l) => l.id === f)));
  });
}
