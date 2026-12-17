// Trang "Từ mới" (#/words), vào từ Cài đặt: người học tự thêm từ vựng hoặc động từ (lưu trên máy, có trong file sao lưu).
// Từ vựng vào tab Thẻ từ vựng, động từ vào tab Bảng chia động từ; cả hai nằm trong nhóm trình độ JSON.
import { h } from '../ui/dom.js';
import { TENSE_CATALOG } from '../core/verb-filter.js';
import {
  POS_OPTIONS, PERSONS, buildUserVocab, buildUserVerb, itemToForm, suggestCompound, USER_LEVEL,
  ADJ_FORMS, ADJ_FORM_LABEL, POSITIONS, NUM_KINDS, REGISTERS,
} from '../core/user-content.js';
import { exportBackup, exportWordList } from '../core/backup.js';
import { allUserItems, saveUserItem, saveUserItems, removeUserItem, refreshUserContent } from '../core/user-items.js';
import { parseWordFile, WORD_FILE_TEMPLATE, MAX_FILE_BYTES, buildWordFileText } from '../core/user-import.js';

const PERSON_LABEL = { je: 'je', tu: 'tu', il: 'il / elle / on', nous: 'nous', vous: 'vous', ils: 'ils / elles' };

function field(label, control, hint) {
  return h('label', { class: 'field' }, h('span', { class: 'field-label' }, label), control, hint && h('span', { class: 'muted' }, hint));
}

const input = (attrs) => h('input', { type: 'text', class: 'answer-input', autocomplete: 'off', autocapitalize: 'off', autocorrect: 'off', spellcheck: 'false', lang: 'fr', ...attrs });

export function userWordsCard(state, onChange = () => {}) {
  const card = h('section', { class: 'card', 'data-testid': 'user-words' });
  let items = [];
  let editing = null; // { id, createdAt }
  const message = h('div', { role: 'status', 'aria-live': 'polite', 'data-testid': 'user-msg' });
  const say = (kind, ...nodes) => message.replaceChildren(h('div', { class: 'notice ' + kind }, ...nodes));

  // ---- các ô nhập ----
  const pos = h('select', { 'data-testid': 'user-pos', 'aria-label': 'Loại từ', onchange: () => sync() },
    POS_OPTIONS.map(([id, text]) => h('option', { value: id }, text)));
  const word = input({ 'data-testid': 'user-word', 'aria-label': 'Từ tiếng Pháp', oninput: () => sync() });
  const vi = input({ 'data-testid': 'user-vi', 'aria-label': 'Nghĩa tiếng Việt', lang: 'vi' });
  const article = h('select', { 'data-testid': 'user-article', 'aria-label': 'Mạo từ' },
    h('option', { value: '' }, '— chọn —'), h('option', { value: 'le' }, 'le (giống đực)'), h('option', { value: 'la' }, 'la (giống cái)'));
  const hMute = h('input', { type: 'checkbox', 'data-testid': 'user-hmute' });
  const exFr = input({ 'data-testid': 'user-ex-fr', 'aria-label': 'Câu ví dụ tiếng Pháp' });
  const exVi = input({ 'data-testid': 'user-ex-vi', 'aria-label': 'Dịch câu ví dụ', lang: 'vi' });
  const aux = h('select', { 'data-testid': 'user-aux', 'aria-label': 'Trợ động từ' },
    h('option', { value: 'avoir' }, 'avoir'), h('option', { value: 'etre' }, 'être'));
  const pp = input({ 'data-testid': 'user-pp', 'aria-label': 'Participe passé' });

  // Ô riêng theo loại từ
  const plural = input({ 'data-testid': 'user-plural', 'aria-label': 'Số nhiều' });
  const feminine = input({ 'data-testid': 'user-feminine', 'aria-label': 'Dạng giống cái' });
  const adjForms = Object.fromEntries(ADJ_FORMS.map((k) => [k, input({ 'data-testid': 'user-adj-' + k, 'aria-label': 'Tính từ ' + ADJ_FORM_LABEL[k] })]));
  const options = (map) => [h('option', { value: '' }, '— không chọn —'), ...Object.entries(map).map(([v, t]) => h('option', { value: v }, t))];
  const position = h('select', { 'data-testid': 'user-position', 'aria-label': 'Vị trí của tính từ' }, options(POSITIONS));
  const digit = input({ 'data-testid': 'user-digit', 'aria-label': 'Chữ số', inputmode: 'numeric' });
  const numKind = h('select', { 'data-testid': 'user-numkind', 'aria-label': 'Loại số từ' }, options(NUM_KINDS));
  const register = h('select', { 'data-testid': 'user-register', 'aria-label': 'Mức độ trang trọng' }, options(REGISTERS));
  const note = input({ 'data-testid': 'user-note', 'aria-label': 'Ghi chú cách dùng', lang: 'vi' });
  const extraBox = (pos_, ...kids) => h('div', { 'data-testid': 'user-extra-' + pos_, 'data-pos': pos_ }, ...kids);
  const extras = [
    extraBox('n', field('Số nhiều (tùy chọn)', plural, 'ví dụ chevaux; để trống nếu chỉ thêm s'), field('Dạng giống cái (tùy chọn)', feminine, 'ví dụ étudiante')),
    extraBox('adj', h('p', { class: 'muted' }, 'Bốn dạng của tính từ: nhập đủ cả 4 hoặc để trống.'),
      h('div', { class: 'form-grid' }, ADJ_FORMS.map((k) => field(ADJ_FORM_LABEL[k], adjForms[k]))), field('Vị trí so với danh từ', position)),
    extraBox('num', field('Chữ số (tùy chọn)', digit, 'ví dụ 5'), field('Loại số từ', numKind)),
    extraBox('expr', field('Mức độ trang trọng', register)),
  ];
  const noteField = field('Ghi chú cách dùng (tùy chọn)', note);

  const tenseInputs = {}; // tense -> { je: input... }
  const tenseExamples = {}; // tense -> { fr, vi }
  const tenseBlocks = TENSE_CATALOG.map((t, i) => {
    tenseInputs[t.id] = {};
    const rows = PERSONS.map((p) => {
      const el = input({ 'data-t': t.id, 'data-p': p, 'aria-label': `${t.label}, ${PERSON_LABEL[p]}` });
      tenseInputs[t.id][p] = el;
      return field(PERSON_LABEL[p], el);
    });
    tenseExamples[t.id] = { fr: input({ 'data-testid': 'user-tense-ex-fr', 'data-t': t.id, 'aria-label': `Ví dụ ${t.label}` }), vi: input({ 'data-testid': 'user-tense-ex-vi', 'data-t': t.id, lang: 'vi', 'aria-label': `Dịch ví dụ ${t.label}` }) };
    return h('details', { class: 'tense-block', open: i === 0 }, h('summary', {}, t.label),
      h('div', { class: 'form-grid' }, rows),
      field('Ví dụ (tùy chọn)', tenseExamples[t.id].fr), field('Dịch ví dụ', tenseExamples[t.id].vi));
  });
  const suggest = h('button', { type: 'button', 'data-testid': 'user-suggest', onclick: () => {
    if (!word.value.trim() || !pp.value.trim()) return say('warn', 'Hãy nhập động từ nguyên mẫu và participe passé trước.');
    const s = suggestCompound(word.value, aux.value, pp.value);
    for (const t of ['futur_proche', 'passe_compose']) for (const p of PERSONS) tenseInputs[t][p].value = s[t][p];
    say('good', 'Đã điền futur proche và passé composé. Hãy điền các thì còn lại và kiểm tra lại.');
  } }, 'Tự điền futur proche và passé composé');

  const nounFields = h('div', { 'data-testid': 'user-noun-fields' }, field('Mạo từ (cho danh từ)', article),
    h('label', { class: 'field', 'data-testid': 'user-hmute-row' }, hMute, ' Từ bắt đầu bằng h câm (dùng l\')'));
  const vocabFields = h('div', { 'data-testid': 'user-vocab-fields' }, nounFields, extras, noteField, field('Câu ví dụ (tùy chọn)', exFr), field('Dịch câu ví dụ', exVi));
  const verbFields = h('div', { 'data-testid': 'user-verb-fields' },
    h('p', { class: 'muted' }, 'Động từ phản thân gõ cả se / s\' (ví dụ se lever, s\'appeler). Mỗi thì cần điền đủ 6 ngôi hoặc để trống cả thì; cần ít nhất một thì.'),
    field('Trợ động từ ở passé composé', aux), field('Participe passé', pp, 'ví dụ mangé, fini, allé'),
    h('div', { class: 'row' }, suggest), tenseBlocks);
  const wordLabel = h('span', { class: 'field-label' });
  const save = h('button', { class: 'primary', type: 'button', 'data-testid': 'user-save', onclick: () => onSave() }, 'Lưu');
  const cancel = h('button', { type: 'button', 'data-testid': 'user-cancel', hidden: true, onclick: () => reset() }, 'Hủy sửa');

  function isVerb() { return pos.value === 'verb'; }
  function sync() {
    const verb = isVerb();
    wordLabel.textContent = verb ? 'Động từ nguyên mẫu' : 'Từ tiếng Pháp';
    vocabFields.hidden = verb; verbFields.hidden = !verb;
    nounFields.hidden = verb || pos.value !== 'n';
    hMute.closest('label').hidden = !/^h/i.test(word.value.trim());
    for (const box of extras) box.hidden = box.dataset.pos !== pos.value;
  }

  function reset() {
    editing = null;
    for (const el of [word, vi, exFr, exVi, pp, plural, feminine, digit, note, ...Object.values(adjForms)]) el.value = '';
    for (const el of [position, numKind, register]) el.value = '';
    article.value = ''; hMute.checked = false; aux.value = 'avoir';
    for (const t of Object.values(tenseInputs)) for (const el of Object.values(t)) el.value = '';
    for (const e of Object.values(tenseExamples)) { e.fr.value = ''; e.vi.value = ''; }
    pos.disabled = false; pos.value = 'n';
    save.textContent = 'Lưu'; cancel.hidden = true;
    sync();
  }

  function collect() {
    if (isVerb()) {
      const tenses = {}, examples = {};
      for (const t of TENSE_CATALOG.map((x) => x.id)) {
        tenses[t] = Object.fromEntries(PERSONS.map((p) => [p, tenseInputs[t][p].value]));
        examples[t] = { fr: tenseExamples[t].fr.value, vi: tenseExamples[t].vi.value };
      }
      return { inf: word.value, vi: vi.value, aux: aux.value, pp: pp.value, tenses, examples };
    }
    return {
      fr: word.value, vi: vi.value, pos: pos.value, article: article.value, hMute: hMute.checked, exampleFr: exFr.value, exampleVi: exVi.value,
      plural: plural.value, feminine: feminine.value, forms: Object.fromEntries(ADJ_FORMS.map((k) => [k, adjForms[k].value])),
      position: position.value, digit: digit.value, numKind: numKind.value, register: register.value, note: note.value,
    };
  }

  async function onSave() {
    const opts = { takenIds: items.map((x) => x.id), ownId: editing && editing.id, createdAt: editing && editing.createdAt };
    const r = isVerb() ? buildUserVerb(collect(), opts) : buildUserVocab(collect(), opts);
    if (!r.ok) return say('bad', h('strong', {}, 'Chưa lưu được.'), h('ul', {}, r.errors.map((e) => h('li', {}, e))));
    r.item.createdAt = r.item.createdAt || r.item.updatedAt;
    try {
      await saveUserItem(r.item);
      await refreshUserContent(state);
      const label = r.item.inf || r.item.fr;
      say('good', `Đã lưu "${label}" vào ${isVerb() ? 'tab Bảng chia động từ' : 'tab Thẻ từ vựng'}, nhóm trình độ ${USER_LEVEL}.`);
      reset();
      await load();
      onChange();
    } catch (e) { say('bad', 'Không lưu được: ' + e.message); }
  }

  function startEdit(it) {
    const f = itemToForm(it);
    editing = { id: it.id, createdAt: it.createdAt };
    reset(); editing = { id: it.id, createdAt: it.createdAt };
    if (f.kind === 'verb') {
      pos.value = 'verb'; pos.disabled = true;
      word.value = f.inf; vi.value = f.vi; aux.value = f.aux; pp.value = f.pp;
      for (const [t, forms] of Object.entries(f.tenses)) for (const p of PERSONS) tenseInputs[t][p].value = forms[p];
      for (const [t, e] of Object.entries(f.examples)) { tenseExamples[t].fr.value = e.fr; tenseExamples[t].vi.value = e.vi; }
    } else {
      pos.value = f.pos; word.value = f.fr; vi.value = f.vi; article.value = f.article; hMute.checked = f.hMute; exFr.value = f.exampleFr; exVi.value = f.exampleVi;
      plural.value = f.plural; feminine.value = f.feminine; for (const k of ADJ_FORMS) adjForms[k].value = f.forms[k] || '';
      position.value = f.position; digit.value = f.digit; numKind.value = f.numKind; register.value = f.register; note.value = f.note;
      for (const o of pos.options) if (o.value === 'verb') o.disabled = true;
    }
    save.textContent = 'Lưu thay đổi'; cancel.hidden = false;
    sync();
    card.scrollIntoView();
  }

  async function onDelete(it) {
    if (!confirm(`Xóa "${it.inf || it.fr}" khỏi từ của tôi? Tiến độ học của từ này sẽ không còn hiện.`)) return;
    try { await removeUserItem(it.id); await refreshUserContent(state); say('good', `Đã xóa "${it.inf || it.fr}".`); if (editing && editing.id === it.id) reset(); await load(); onChange(); }
    catch (e) { say('bad', 'Không xóa được: ' + e.message); }
  }

  const listBox = h('div', { 'data-testid': 'user-list' });
  function drawList() {
    const sorted = [...items].sort((a, b) => (a.inf || a.fr).localeCompare(b.inf || b.fr, 'fr'));
    listBox.replaceChildren(sorted.length
      ? h('ul', { class: 'vlist' }, sorted.map((it) => h('li', { class: 'vitem', 'data-user-id': it.id },
        h('p', {}, h('strong', {}, it.inf || it.fr), ' · ', it.vi),
        h('p', { class: 'muted' }, it.inf ? 'Động từ' : 'Từ vựng'),
        h('div', { class: 'row' },
          h('button', { type: 'button', 'data-testid': 'user-edit', onclick: () => startEdit(it) }, 'Sửa'),
          h('button', { type: 'button', class: 'danger', 'data-testid': 'user-delete', onclick: () => onDelete(it) }, 'Xóa')))))
      : h('p', { class: 'muted' }, 'Chưa có từ nào của bạn.'));
  }
  async function load() { items = await allUserItems(); drawList(); }

  async function onExportWords() {
    if (!items.length) return say('warn', 'Chưa có từ nào của bạn để sao lưu.');
    try {
      const r = await exportBackup({ wordsOnly: true });
      if (r.ok) say('good', `Đã xuất ${items.length} từ của bạn (không kèm tiến độ học) thành file ${r.name}.`);
    } catch (e) { say('bad', 'Không xuất được: ' + e.message); }
  }

  // Xuất toàn bộ từ vựng và động từ (có sẵn + của tôi) ra file JSON đúng dạng file nhập.
  async function onExportAll() {
    try {
      const content = state.content;
      const vocab = content ? content.items({ type: 'vocab' }) : [];
      const verbs = content ? content.items({ type: 'verbs' }) : [];
      const r = await exportWordList(buildWordFileText(vocab, verbs));
      if (r.ok) say('good', `Đã xuất ${vocab.length} từ vựng và ${verbs.length} động từ (gồm cả từ có sẵn trong app) thành file ${r.name}.`);
    } catch (e) { say('bad', 'Không xuất được: ' + e.message); }
  }

  function downloadTemplate() {
    const blob = new Blob([JSON.stringify(WORD_FILE_TEMPLATE, null, 2)], { type: 'application/json' });
    const a = h('a', { href: URL.createObjectURL(blob), download: 'french-a1-tu-mau.json' });
    document.body.append(a); a.click(); a.remove();
    setTimeout(() => URL.revokeObjectURL(a.href), 1000);
  }

  // Nhập một hoặc nhiều file JSON lần lượt; mỗi file xử lý riêng, từ trùng giữa các file được gộp.
  async function onImportFiles(ev) {
    const files = [...(ev.target.files || [])];
    ev.target.value = '';
    if (!files.length) return;
    const rows = [];
    let total = 0;
    try {
      let current = await allUserItems();
      for (const file of files) {
        if (file.size > MAX_FILE_BYTES) { rows.push({ name: file.name, fatal: 'File quá lớn (tối đa 2 MB).' }); continue; }
        const r = parseWordFile(await file.text(), current);
        if (r.fatal) { rows.push({ name: file.name, fatal: r.fatal }); continue; }
        if (r.items.length) {
          await saveUserItems(r.items);
          const ids = new Set(r.items.map((x) => x.id));
          current = [...current.filter((x) => !ids.has(x.id)), ...r.items];
        }
        total += r.added + r.updated;
        rows.push({ name: file.name, ...r });
      }
      await refreshUserContent(state);
      await load();
      onChange();
    } catch (e) { return say('bad', 'Nhập thất bại: ' + e.message); }
    const kind = rows.every((r) => r.fatal || r.errors.length) ? (total ? 'warn' : 'bad') : 'good';
    say(kind, h('strong', {}, `Đã xử lý ${files.length} file, thêm hoặc cập nhật ${total} từ vào nhóm ${USER_LEVEL}.`),
      h('ul', { 'data-testid': 'user-import-report' }, rows.map((r) => h('li', {}, h('strong', {}, r.name), ': ',
        r.fatal ? 'không nhập được. ' + r.fatal : `thêm ${r.added}, cập nhật ${r.updated}` + (r.errors.length ? `, bỏ qua ${r.errors.length} mục lỗi` : ''),
        r.errors && r.errors.length ? h('ul', {}, r.errors.slice(0, 5).map((e) => h('li', {}, `${e.where}: ${e.message}`)),
          r.errors.length > 5 ? h('li', {}, `… và ${r.errors.length - 5} lỗi khác`) : null) : null))));
  }

  sync();
  card.replaceChildren(
    h('h2', {}, 'Thêm từ của tôi'),
    h('p', { class: 'muted' }, `Tự thêm từ vựng hoặc động từ. Từ được lưu trên máy này, có trong file sao lưu, và nằm ở nhóm trình độ "${USER_LEVEL}" cùng với từ có sẵn trong các tab học.`),
    field('Loại từ', pos), h('label', { class: 'field' }, wordLabel, word), field('Nghĩa tiếng Việt', vi),
    vocabFields, verbFields,
    h('div', { class: 'row' }, save, cancel), message,
    h('h3', {}, 'Từ của tôi'), listBox,
    h('p', { class: 'muted' }, 'Sao lưu riêng từ của tôi: file chỉ có từ vựng và động từ anh đã thêm, không có tiến độ học. Dùng nút "Nhập sao lưu" ở mục bên dưới để nhập lại (app chỉ gộp, không xóa).'),
    h('div', { class: 'row' }, h('button', { type: 'button', 'data-testid': 'user-export-words', onclick: onExportWords }, 'Xuất chỉ từ của tôi'),
      h('button', { type: 'button', 'data-testid': 'user-export-all', onclick: onExportAll }, 'Xuất tất cả (cả từ có sẵn)')),
    h('p', { class: 'muted' }, 'Xuất tất cả: file JSON gồm mọi từ vựng và động từ đang có trong app (có sẵn lẫn của tôi), cùng dạng với file nhập nên có thể dùng làm mẫu hoặc đưa cho AI. Không có tiến độ học và không phải file sao lưu. Nếu nhập lại file này, các từ có sẵn sẽ thành bản sao trong nhóm JSON.'),
    h('h3', {}, 'Thêm từ từ file JSON'),
    h('p', { class: 'muted' }, 'Chọn một hoặc nhiều file JSON tự soạn (hoặc nhờ AI soạn theo file mẫu). Mỗi file có "words" và/hoặc "verbs". Từ đã có thì được cập nhật, không bị nhân đôi; mục lỗi được bỏ qua và báo lại, các mục đúng vẫn được thêm.'),
    h('div', { class: 'row' },
      h('label', { class: 'btn', for: 'user-import-files' }, 'Chọn file JSON…'),
      h('input', { id: 'user-import-files', class: 'file-input', type: 'file', multiple: true, accept: '.json,application/json', 'data-testid': 'user-import-files', onchange: onImportFiles }),
      h('button', { type: 'button', 'data-testid': 'user-template', onclick: downloadTemplate }, 'Tải file mẫu')),
    h('p', { class: 'muted' }, 'Nhờ AI soạn file: bấm "Prompt từ mới" ở trang Cài đặt để tải prompt kèm danh sách từ đã có.'));
  sync();

  load().catch((e) => say('bad', 'Không đọc được danh sách: ' + e.message));
  return card;
}

// Trang riêng: Cài đặt > Từ mới.
export function renderUserWords(root, state) {
  if (state.dbError) {
    root.replaceChildren(h('div', { class: 'content' }, h('a', { href: '#/settings' }, '← Cài đặt'), h('h1', {}, 'Từ mới'),
      h('div', { class: 'notice bad', role: 'alert' }, 'Không mở được kho lưu dữ liệu: ' + state.dbError.message)));
    return;
  }
  root.replaceChildren(h('div', { class: 'content' }, h('a', { href: '#/settings' }, '← Cài đặt'), h('h1', {}, 'Từ mới'), userWordsCard(state)));
}
