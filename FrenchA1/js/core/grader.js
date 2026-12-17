// Chấm bài dựa trên dữ liệu của từng câu hỏi. Hàm thuần, không đụng DOM hay IndexedDB.
// Câu hỏi: { answers: [đáp án chấp nhận...], wrong: { "đáp án sai": { kind, why } } }
// Thứ tự kiểm tra (mỗi câu trả lời chỉ rơi vào MỘT loại, không tính trùng):
//   1. khớp đáp án chấp nhận            -> correct  (1 điểm)
//   2. chỉ khác dấu                      -> accent   (0,5 điểm)
//   3. nằm trong danh sách lỗi đã biết   -> wrong, kind = conjugation | grammar (kèm giải thích)
//   4. gần đúng (sai 1–2 ký tự)          -> wrong, kind = spelling
//   5. còn lại                           -> wrong, kind = wrong

export function normalize(s) {
  return String(s ?? '')
    .normalize('NFC')
    .toLowerCase()
    .replace(/[‘’ʼ`´]/g, "'")
    .replace(/[  ]/g, ' ')
    .replace(/\s+/g, ' ')
    .trim()
    .replace(/\s+([?!:;,.])/g, '$1')
    .replace(/[.!?…]+$/, '')
    .trim();
}

export function stripAccents(s) {
  return s.normalize('NFD').replace(/[̀-ͯ]/g, '').replace(/œ/g, 'oe').replace(/æ/g, 'ae');
}

export function distance(a, b) {
  const m = a.length, n = b.length;
  if (!m) return n;
  if (!n) return m;
  let prev = Array.from({ length: n + 1 }, (_, j) => j);
  for (let i = 1; i <= m; i++) {
    const cur = [i];
    for (let j = 1; j <= n; j++) {
      cur[j] = Math.min(prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + (a[i - 1] === b[j - 1] ? 0 : 1));
    }
    prev = cur;
  }
  return prev[n];
}

function nearMiss(input, targets) {
  return targets.some((t) => {
    const limit = t.length >= 12 ? 2 : t.length >= 4 ? 1 : 0;
    return limit > 0 && distance(input, t) <= limit;
  });
}

export function grade(exercise, rawInput) {
  const input = normalize(rawInput);
  if (!input) return { status: 'empty', score: 0 };
  const answers = exercise.answers;
  const accepted = answers.map(normalize);
  const best = answers[0];

  if (accepted.includes(input)) return { status: 'correct', score: 1, category: null, expected: best };

  const bare = stripAccents(input);
  const accentMatch = accepted.findIndex((a) => stripAccents(a) === bare);
  if (accentMatch >= 0) {
    return {
      status: 'accent', score: 0.5, category: 'accent', expected: best,
      message: `Đúng từ nhưng sai dấu. Viết đúng: ${answers[accentMatch]}`,
    };
  }

  for (const [key, info] of Object.entries(exercise.wrong || {})) {
    const k = normalize(key);
    if (k === input || stripAccents(k) === bare) {
      return { status: 'wrong', score: 0, category: info.kind || 'wrong', expected: best, message: info.why };
    }
  }

  if (nearMiss(bare, accepted.map(stripAccents))) {
    return {
      status: 'wrong', score: 0, category: 'spelling', expected: best,
      message: 'Gần đúng nhưng sai chính tả. Hãy kiểm tra lại từng chữ cái.',
    };
  }
  return { status: 'wrong', score: 0, category: 'wrong', expected: best, message: '' };
}

// Tô đỏ vị trí sai: so từng ký tự bài làm với đáp án chấp nhận gần nhất (ít sửa nhất).
// Trả về các đoạn { t, bad } theo thứ tự trong bài làm; ký tự còn thiếu hiện thành "_" (bad) đúng vị trí thiếu.
// Không phân biệt hoa/thường và kiểu dấu nháy; sai dấu (e/é) vẫn tính là sai.
const tidy = (s) => String(s ?? '').normalize('NFC').replace(/[  ]/g, ' ').replace(/\s+/g, ' ').trim().replace(/\s+([?!:;,.])/g, '$1').replace(/[.!?…]+$/, '').trim();
const key = (c) => c.toLowerCase().replace(/[‘’ʼ`´]/g, "'");

export function markDiff(given, answers) {
  const g = [...tidy(given)];
  if (!g.length) return [];
  let best = null;
  for (const a of answers || []) {
    const t = [...tidy(a)];
    const m = g.length, n = t.length;
    const d = Array.from({ length: m + 1 }, (_, i) => [i, ...Array(n).fill(0)]);
    for (let j = 1; j <= n; j++) d[0][j] = j;
    for (let i = 1; i <= m; i++) for (let j = 1; j <= n; j++) {
      d[i][j] = Math.min(d[i - 1][j] + 1, d[i][j - 1] + 1, d[i - 1][j - 1] + (key(g[i - 1]) === key(t[j - 1]) ? 0 : 1));
    }
    if (!best || d[m][n] < best.cost) best = { cost: d[m][n], d, t };
  }
  const out = []; // theo thứ tự ngược, đảo lại ở cuối
  if (!best) return [{ t: g.join(''), bad: true }];
  let i = g.length, j = best.t.length;
  const { d, t } = best;
  while (i > 0 || j > 0) {
    if (i > 0 && j > 0 && key(g[i - 1]) === key(t[j - 1]) && d[i][j] === d[i - 1][j - 1]) { out.push({ t: g[i - 1], bad: false }); i--; j--; }
    else if (i > 0 && j > 0 && d[i][j] === d[i - 1][j - 1] + 1) { out.push({ t: g[i - 1], bad: true }); i--; j--; }
    else if (i > 0 && d[i][j] === d[i - 1][j] + 1) { out.push({ t: g[i - 1], bad: true }); i--; }
    else { out.push({ t: g[i - 1] === ' ' ? ' ' : '_', bad: true, missing: true }); j--; }
  }
  const segs = [];
  for (const c of out.reverse()) {
    const last = segs[segs.length - 1];
    if (last && last.bad === c.bad) last.t += c.t; else segs.push({ t: c.t, bad: c.bad });
  }
  return segs;
}
