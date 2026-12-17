// Sắp xếp theo bảng chữ cái tiếng Pháp: không phân biệt hoa thường, dấu chỉ dùng khi hai từ giống hệt nhau về chữ cái
// (être đứng giữa etre và étudier theo chữ cái, không đứng cuối danh sách).
const collator = new Intl.Collator('fr', { sensitivity: 'variant', ignorePunctuation: true });

export function compareFr(a, b) {
  return collator.compare(String(a), String(b));
}

// Trả về bản sao đã xếp theo khóa `key` (tên trường hoặc hàm); khi trùng khóa giữ thứ tự theo id để kết quả ổn định.
export function sortAlpha(items, key) {
  const get = typeof key === 'function' ? key : (x) => x[key];
  return [...items].sort((a, b) => compareFr(get(a), get(b)) || compareFr(a.id, b.id));
}
