// "Hỏi AI": soạn sẵn câu hỏi kèm nội dung đang học để người học dán vào Gemini hoặc ChatGPT bằng tài khoản của chính họ.
// Ứng dụng không gọi API, không có khóa và không tự gửi dữ liệu nào; chỉ sao chép văn bản khi người dùng bấm.
export const AI_LINKS = [
  { id: 'gemini', label: 'Gemini', url: 'https://gemini.google.com/app' },
  { id: 'chatgpt', label: 'ChatGPT', url: 'https://chatgpt.com/' },
];

const INTRO = 'Tôi là người Việt đang học tiếng Pháp trình độ A1–A2. Hãy trả lời bằng tiếng Việt, đơn giản, kèm ví dụ tiếng Pháp có dịch.';
const lines = (...parts) => parts.filter((p) => typeof p === 'string' && p.trim()).join('\n');

export const generalPrompt = () => lines(INTRO, 'Câu hỏi của tôi:');

// v: mục từ vựng; label: từ kèm mạo từ (ví dụ "l'eau").
export function vocabPrompt(v, label) {
  const ex = v.example && v.example.fr ? `Ví dụ trong ứng dụng: ${v.example.fr}${v.example.vi ? ' — ' + v.example.vi : ''}` : '';
  return lines(
    INTRO,
    `Hãy giải thích từ "${label || v.fr}" (nghĩa trong ứng dụng: ${v.vi}).`,
    ex,
    'Cho tôi biết: nghĩa, giống và mạo từ, cách dùng, lỗi thường gặp của người Việt, và thêm 2 ví dụ đơn giản.',
  );
}

// Bản ghi trong Sổ lỗi hoặc câu vừa làm: { prompt_vi, text, given, expected[], explain }.
export function mistakePrompt(m) {
  const expected = Array.isArray(m.expected) ? m.expected.join(' / ') : '';
  return lines(
    INTRO,
    `Tôi làm một bài tập: ${[m.prompt_vi, m.text].filter(Boolean).join(' ')}`,
    m.given ? `Tôi trả lời: ${m.given}` : '',
    expected ? `Đáp án trong ứng dụng: ${expected}` : '',
    m.explain ? `Giải thích của ứng dụng: ${m.explain}` : '',
    'Hãy giải thích vì sao đáp án đó đúng, vì sao câu trả lời của tôi đúng hoặc sai, và cho tôi cách nhớ.',
  );
}

// Câu vừa làm trong màn Luyện tập (ex: bài tập, res: kết quả chấm, given: câu người học gõ).
export const exercisePrompt = (ex, res, given) => mistakePrompt({
  prompt_vi: ex.prompt_vi, text: ex.text, given,
  expected: ex.answers, explain: [res && res.message, ex.explain].filter(Boolean).join(' '),
});

// t: chủ đề ngữ pháp { title_vi, title_fr, sections[] }.
export function grammarPrompt(t) {
  const heads = (t.sections || []).map((s) => s.h).filter(Boolean).join('; ');
  return lines(
    INTRO,
    `Tôi đang học chủ đề ngữ pháp: ${t.title_vi}${t.title_fr ? ' (' + t.title_fr + ')' : ''}.`,
    heads ? `Các phần trong bài: ${heads}.` : '',
    'Hãy giải thích lại chủ đề này thật dễ hiểu, nêu lỗi thường gặp của người Việt và cho thêm ví dụ.',
  );
}

// Nhờ AI ra thêm bài tập cho một chủ đề: kèm nội dung ngữ pháp và vài câu mẫu có đáp án của ứng dụng để AI làm theo.
// t: chủ đề ngữ pháp; samples: các bài tập { prompt_vi, text, answers[], explain }.
export function morePracticePrompt(t, samples = []) {
  const rules = (t.sections || []).flatMap((s) => [s.h ? `- ${s.h}` : '', ...(s.p || []).map((x) => `  ${x}`),
    ...(s.table ? [`  ${s.table.head.join(' | ')}`, ...s.table.rows.map((r) => `  ${r.join(' | ')}`)] : [])]).filter(Boolean);
  const demo = samples.slice(0, 3).map((e, i) =>
    `${i + 1}. ${[e.prompt_vi, e.text].filter(Boolean).join(' ')}\n   Đáp án: ${(e.answers || []).join(' / ')}${e.explain ? '\n   Giải thích: ' + e.explain : ''}`);
  return lines(
    INTRO,
    `Tôi đang học chủ đề ngữ pháp: ${t.title_vi}${t.title_fr ? ' (' + t.title_fr + ')' : ''}.`,
    rules.length ? 'Nội dung bài học trong ứng dụng:' : '',
    ...rules,
    demo.length ? 'Các bài tập mẫu trong ứng dụng (hãy ra đề cùng dạng, cùng độ khó):' : '',
    ...demo,
    `Hãy ra thêm 10 bài tập mới về chủ đề này, mỗi câu một dòng đánh số, dạng điền chỗ trống hoặc dịch ngắn. Dùng từ vựng và cấu trúc phù hợp với trình độ của phần đang học trong ứng dụng${t.level ? ' (' + t.level + ')' : ''}, không dùng từ khó hơn.`,
    'Chưa đưa đáp án ngay: đợi tôi trả lời từng câu rồi mới chấm, giải thích bằng tiếng Việt và sửa lỗi cho tôi.',
  );
}

// v: động từ { inf, vi, tenses }. Chỉ gửi bảng chia có trong ứng dụng.
export function verbPrompt(v) {
  const tables = Object.entries(v.tenses || {}).map(([tense, forms]) =>
    `${tense}: ${Object.entries(forms).map(([p, f]) => `${p} ${f}`).join(', ')}`);
  return lines(
    INTRO,
    `Tôi đang học động từ "${v.inf}" (${v.vi}).`,
    ...tables,
    'Hãy giải thích cách dùng, các lỗi hay gặp khi chia và cho thêm ví dụ.',
  );
}

// Sao chép vào clipboard. Trả về true nếu thành công. Phải gọi trong lúc xử lý thao tác bấm của người dùng.
export async function copyText(text) {
  try {
    if (navigator.clipboard && navigator.clipboard.writeText) {
      await navigator.clipboard.writeText(text);
      return true;
    }
  } catch { /* thử cách dự phòng bên dưới */ }
  try {
    const ta = document.createElement('textarea');
    ta.value = text;
    ta.setAttribute('readonly', '');
    ta.style.position = 'fixed';
    ta.style.opacity = '0';
    document.body.append(ta);
    ta.select();
    const ok = document.execCommand('copy');
    ta.remove();
    return ok;
  } catch {
    return false;
  }
}
