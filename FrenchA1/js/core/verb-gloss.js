// Nghĩa tạm dịch từng dạng chia, ghép từ đại từ + dấu hiệu thì + nghĩa chính của động từ (ví dụ "Tôi đã ăn").
// Chỉ là bản dịch sát từng chữ để dễ nhớ; câu ví dụ tự nhiên nằm riêng trong v.examples.
export const PRONOUN_VI = { je: 'Tôi', tu: 'Bạn', il: 'Anh ấy / cô ấy', nous: 'Chúng tôi', vous: 'Các bạn', ils: 'Họ' };
export const TENSE_MARK = { present: '', futur_proche: 'sắp', passe_compose: 'đã', imparfait: '(khi đó)', futur_simple: 'sẽ' };

// Nghĩa chính: v.gloss nếu có, không thì phần đầu của v.vi (trước dấu , hoặc ;), bỏ phần trong ngoặc.
export function mainMeaning(v) {
  if (v.gloss) return v.gloss;
  return String(v.vi || '').split(/[,;]/)[0].replace(/\s*\(.*?\)\s*/g, ' ').trim();
}

export function glossForm(v, tense, person) {
  return [PRONOUN_VI[person], TENSE_MARK[tense], mainMeaning(v)].filter(Boolean).join(' ');
}
