// Sinh bài tập từ nội dung. Thêm từ vựng hoặc động từ mới vào content/ là có thêm bài tập,
// không cần viết bài thủ công. Câu hỏi tự soạn (dịch câu) nằm trong content/a1/exercises.json.
const GENDER_VI = { m: 'giống đực', f: 'giống cái' };
const PERSON_LABEL = { je: 'je', tu: 'tu', il: 'il / elle / on', nous: 'nous', vous: 'vous', ils: 'ils / elles' };
const PERSON_PRONOUNS = { je: ['je'], tu: ['tu'], il: ['il', 'elle', 'on'], nous: ['nous'], vous: ['vous'], ils: ['ils', 'elles'] };
export const TENSE_VI = { present: 'hiện tại', futur_proche: 'tương lai gần', passe_compose: 'quá khứ kép', imparfait: 'quá khứ tiếp diễn', futur_simple: 'tương lai đơn' };

export function withArticle(article, word) {
  return article.endsWith("'") ? article + word : article + ' ' + word;
}

export function withPronoun(pronoun, form) {
  return pronoun === 'je' && /^[aeiouhàâéèêëîïôùû]/i.test(form) ? "j'" + form : pronoun + ' ' + form;
}

export function nounsOf(vocab) {
  return vocab.filter((v) => v.pos === 'n' && (v.gender === 'm' || v.gender === 'f'));
}

function definiteWhy(v, wrongArticle) {
  if (v.elision) return `"${v.fr}" bắt đầu bằng nguyên âm hoặc h câm, nên le/la rút gọn thành l'.`;
  if (wrongArticle === "l'") return `l' chỉ dùng trước nguyên âm hoặc h câm. "${v.fr}" bắt đầu bằng phụ âm nên dùng ${v.article}.`;
  return `"${v.fr}" là danh từ ${GENDER_VI[v.gender]} nên dùng ${v.article}, không dùng ${wrongArticle}.`;
}

// Từ không sinh bài mạo từ mới được khai báo trong dữ liệu: vocab.json có `article_drill: false` (hiện là thứ trong tuần, danh xưng).
// Danh sách dưới đây chỉ dùng cho isRetiredArticleId: nhận ra ID bài mạo từ cũ <vocabId>.def/.indef để luyện lại lỗi cũ
// khi không còn vocab gốc. Không dùng để quyết định sinh bài.
export const RETIRED_ARTICLE_VOCAB = new Set([
  'lundi', 'mardi', 'mercredi', 'jeudi', 'vendredi', 'samedi', 'dimanche', 'monsieur', 'madame',
].map((w) => 'a1.vocab.' + w));

export const isRetiredArticleId = (id) => {
  const m = /^(.+)\.(def|indef)$/.exec(String(id));
  return !!m && RETIRED_ARTICLE_VOCAB.has(m[1]);
};

// Bài mạo từ mới: bỏ các từ có article_drill === false (thiếu trường = có tham gia). retired = true: chỉ sinh lại bài của các từ đó (để luyện lại lỗi cũ).
export function articleExercises(vocab, retired = false) {
  const out = [];
  for (const v of nounsOf(vocab)) {
    if ((v.article_drill === false) !== retired) continue;
    const definite = v.elision ? "l'" : v.article;
    const indefinite = v.gender === 'm' ? 'un' : 'une';

    const wrongDef = {};
    for (const a of ['le', 'la', "l'"]) if (a !== definite) wrongDef[a] = { kind: 'grammar', why: definiteWhy(v, a) };
    for (const a of ['un', 'une', 'les', 'des']) wrongDef[a] = { kind: 'grammar', why: "Đây không phải mạo từ xác định. Câu này cần le, la hoặc l'." };
    out.push({
      id: `${v.id}.def`, kind: 'fill', topic: 'articles', level: v.level,
      prompt_vi: "Điền mạo từ xác định (le / la / l')", text: `___ ${v.fr}`, hint_vi: v.vi,
      answers: [definite], wrong: wrongDef,
      explain: `${withArticle(definite, v.fr)}: ${v.vi}, ${GENDER_VI[v.gender]}.`,
      speak: withArticle(definite, v.fr),
    });

    const wrongIndef = {};
    const other = indefinite === 'un' ? 'une' : 'un';
    wrongIndef[other] = { kind: 'grammar', why: `"${v.fr}" là danh từ ${GENDER_VI[v.gender]}, nên dùng ${indefinite}.` };
    for (const a of ['le', 'la', "l'", 'les', 'des']) wrongIndef[a] = { kind: 'grammar', why: 'Đây là mạo từ xác định hoặc số nhiều. Câu này cần un hoặc une.' };
    out.push({
      id: `${v.id}.indef`, kind: 'fill', topic: 'articles', level: v.level,
      prompt_vi: 'Điền mạo từ không xác định (un / une)', text: `___ ${v.fr}`, hint_vi: v.vi,
      answers: [indefinite], wrong: wrongIndef,
      explain: `${indefinite} ${v.fr}: ${v.vi}, ${GENDER_VI[v.gender]}.`,
      speak: `${indefinite} ${v.fr}`,
    });
  }
  return out;
}

// Động từ phản thân (s'appeler): dạng chia gồm cả đại từ phản thân (m'appelle, nous appelons, vais m'appeler).
// Bỏ đại từ phản thân để tạo "lỗi thiếu me/te/se" và để so sánh gốc chia.
export function stripReflexive(form) {
  return form.replace(/(^|\s)(?:me|te|se|nous|vous)\s/, '$1').replace(/(^|\s)[mts]'/, '$1');
}
const infBase = (inf) => inf.replace(/^(?:se |s')/, '');

// Động từ chia với être: participe passé hợp giống/số với chủ ngữ (allé, allée, allés, allées).
const AGREE = { je: [['je', ''], ['je', 'e']], tu: [['tu', ''], ['tu', 'e']], il: [['il', ''], ['on', ''], ['elle', 'e']],
  nous: [['nous', 's'], ['nous', 'es']], vous: [['vous', ''], ['vous', 'e'], ['vous', 's'], ['vous', 'es']], ils: [['ils', 's'], ['elles', 'es']] };

export function verbExercises(verbs, tense = 'present') {
  const out = [];
  for (const v of verbs) {
    const forms = v.tenses && v.tenses[tense];
    if (!forms) continue;
    const people = Object.keys(forms);
    for (const p of people) {
      const form = forms[p];
      const alts = (v.alt && v.alt[tense] && v.alt[tense][p]) || []; // dạng viết thay thế cũng đúng (essaie / essaye)
      const wrong = {};
      for (const q of people) {
        if (forms[q] !== form) {
          wrong[forms[q]] = { kind: 'conjugation', why: `"${forms[q]}" là dạng của ${PERSON_LABEL[q]}. Với ${PERSON_LABEL[p]} phải dùng "${form}".` };
        }
      }
      if (v.reflexive) {
        const bareForm = stripReflexive(form);
        if (bareForm !== form) wrong[bareForm] = { kind: 'grammar', why: `Động từ phản thân cần đại từ phản thân (me, te, se, nous, vous): "${form}".` };
      }
      if (tense === 'futur_proche') {
        const bare = v.tenses.present && v.tenses.present[p];
        if (bare && bare !== form) wrong[bare] = { kind: 'grammar', why: `"${bare}" là thì hiện tại. Tương lai gần = aller chia theo ngôi + động từ nguyên mẫu: "${form}".` };
      }
      if (tense === 'imparfait') {
        const pres = v.tenses.present && v.tenses.present[p];
        if (pres && pres !== form) wrong[pres] = { kind: 'grammar', why: `"${pres}" là thì hiện tại. Imparfait: lấy dạng nous của thì hiện tại, bỏ -ons, thêm đuôi (-ais, -ais, -ait, -ions, -iez, -aient): "${form}".` };
      }
      if (tense === 'futur_simple') {
        const ending = { je: 'ai', tu: 'as', il: 'a', nous: 'ons', vous: 'ez', ils: 'ont' }[p];
        const base = infBase(v.inf);
        const core = v.reflexive ? stripReflexive(form) : form; // dạng chia không kể đại từ phản thân
        const regular = (base.endsWith('e') ? base.slice(0, -1) : base) + ending;
        const pres = v.tenses.present && v.tenses.present[p];
        if (pres && pres !== form) wrong[pres] = { kind: 'grammar', why: `"${pres}" là thì hiện tại. Futur simple = nguyên mẫu (hoặc gốc bất quy tắc) + đuôi -ai, -as, -a, -ons, -ez, -ont: "${form}".` };
        if (base !== core) wrong[base] = { kind: 'grammar', why: `Futur simple không dùng nguyên mẫu trơn. Thêm đuôi -ai, -as, -a, -ons, -ez, -ont: "${form}".` };
        if (regular !== core && !alts.includes(regular)) wrong[regular] = { kind: 'grammar', why: `${v.inf} có gốc bất quy tắc ở futur simple: "${core.slice(0, core.length - ending.length)}-" + ${ending} = "${form}".` };
      }
      let accepted = [form, ...PERSON_PRONOUNS[p].map((pr) => withPronoun(pr, form))];
      if (tense === 'passe_compose' && v.pp) {
        const pres = v.tenses.present && v.tenses.present[p];
        if (pres && pres !== form) wrong[pres] = { kind: 'grammar', why: `"${pres}" là thì hiện tại. Quá khứ kép = ${v.aux === 'etre' ? 'être' : 'avoir'} chia theo ngôi + participe passé: "${form}".` };
        wrong[v.pp] = { kind: 'grammar', why: `Participe passé "${v.pp}" cần có trợ động từ ${v.aux === 'etre' ? 'être' : 'avoir'} đi trước: "${form}".` };
        if (v.aux === 'etre') {
          const prefix = form.slice(0, form.length - v.pp.length); // phần trước participe passé: "suis ", "me suis "
          const avoirForm = { je: 'ai', tu: 'as', il: 'a', nous: 'avons', vous: 'avez', ils: 'ont' }[p];
          if (!v.reflexive) wrong[`${avoirForm} ${v.pp}`] = { kind: 'grammar', why: `${v.inf} chia với être, không phải avoir: "${form}".` };
          accepted = AGREE[p].map(([pr, suf]) => withPronoun(pr, `${prefix}${v.pp}${suf}`));
          accepted = [form, ...AGREE[p].map(([, suf]) => `${prefix}${v.pp}${suf}`), ...accepted];
        }
        for (const [k, info] of Object.entries({ ...wrong })) if (info.kind === 'grammar') wrong[withPronoun(PERSON_PRONOUNS[p][0], k)] = info;
      }
      for (const alt of alts) accepted.push(alt, ...PERSON_PRONOUNS[p].map((pr) => withPronoun(pr, alt)));
      const spoken = withPronoun(PERSON_PRONOUNS[p][0], form);
      out.push({
        id: `${v.id}.${tense}.${p}`, verbId: v.id, tense, kind: 'fill', topic: 'verbs', level: v.level,
        prompt_vi: `Chia động từ ${v.inf} (${TENSE_VI[tense]}) với "${PERSON_LABEL[p]}"`,
        text: `${PERSON_LABEL[p]} ___`, hint_vi: v.vi + (v.reflexive ? ' (phản thân: viết cả me/te/se/nous/vous)' : ''),
        answers: [...new Set(accepted)],
        wrong, explain: spoken, speak: spoken,
      });
    }
  }
  return out;
}

// Dựng bài tối thiểu từ bản ghi sổ lỗi (khi không còn vocab gốc). Trả về null nếu bản ghi thiếu dữ liệu.
export function exerciseFromMistake(m) {
  if (!m || typeof m.itemId !== 'string' || !Array.isArray(m.expected) || !m.expected.length) return null;
  return {
    id: m.itemId, kind: 'fill', topic: m.type || 'articles', prompt_vi: m.prompt_vi || '', text: m.text || '',
    answers: [...m.expected], wrong: {}, explain: m.explain || '', speak: m.expected[0],
  };
}

// Ví dụ mẫu (demo: true) chỉ để xem đáp án trong trang ngữ pháp, không vào bài tập hay lịch ôn.
export function sentenceExercises(items) {
  return items.filter((e) => !e.demo).map((e) => ({ kind: 'sentence', ...e, speak: e.speak || e.answers[0], wrong: e.wrong || {} }));
}

// { article: [...], verb: [...], sentence: [...], retired: [...] }
export function buildExercises(content) {
  return {
    article: articleExercises(content.items({ type: 'vocab' })),
    verb: ['present', 'passe_compose', 'imparfait', 'futur_simple', 'futur_proche'].flatMap((t) => verbExercises(content.items({ type: 'verbs' }), t)),
    sentence: sentenceExercises(content.items({ type: 'exercises' })),
    retired: articleExercises(content.items({ type: 'vocab' }), true), // chỉ để luyện lại lỗi cũ, không vào bài mới, lịch ôn
  };
}
