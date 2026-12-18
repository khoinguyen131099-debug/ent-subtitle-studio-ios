// Dữ liệu dùng chung cho các phần luyện thêm của mục 8: từ vựng, động từ của Taxi 1! và Taxi 2!,
// mốc giờ từng câu trong audio sách (Nghe.json) và chủ đề (Chude.json).
// Chỉ đọc FrenchA1/ và Taxi2/ trong gói app, không sửa gì.
import Foundation

struct FWord: Identifiable, Hashable {
    let id: String
    let fr: String
    let article: String?
    let gender: String?
    let elision: Bool
    let pos: String
    let vi: String
    let exFr: String
    let exVi: String
    let book: Int
    let module: String

    /// "la carte", "l'adresse", "bonjour".
    var withArticle: String {
        guard pos == "n", let g = gender else { return fr }
        if elision || article == "l'" { return "l'" + fr }
        return (g == "f" ? "la " : "le ") + fr
    }

    var genderVi: String? {
        switch gender {
        case "m": return "Giống đực (le, un)"
        case "f": return "Giống cái (la, une)"
        default: return nil
        }
    }

    var posVi: String {
        switch pos {
        case "n": return "danh từ"
        case "adj": return "tính từ"
        case "adv": return "trạng từ"
        case "expr": return "cụm từ"
        case "num": return "số"
        case "interj": return "thán từ"
        case "prep": return "giới từ"
        case "pron": return "đại từ"
        case "verb": return "động từ"
        default: return pos
        }
    }

    var bookTag: String { "Taxi \(book)!" }
}

struct FVerb: Identifiable {
    let id: String
    let inf: String
    let vi: String
    let aux: String
    let pp: String
    /// thì -> ngôi -> dạng chia
    let tenses: [String: [String: String]]
    let examples: [String: (fr: String, vi: String)]
    let book: Int

    static let tenseOrder = ["present", "passe_compose", "imparfait", "futur_proche", "futur_simple"]
    static let persons = ["je", "tu", "il", "nous", "vous", "ils"]

    static func tenseVi(_ t: String) -> String {
        switch t {
        case "present": return "Présent (hiện tại)"
        case "passe_compose": return "Passé composé (quá khứ kép)"
        case "imparfait": return "Imparfait (quá khứ chưa hoàn thành)"
        case "futur_proche": return "Futur proche (tương lai gần)"
        case "futur_simple": return "Futur simple (tương lai đơn)"
        default: return t
        }
    }

    static func tenseShort(_ t: String) -> String {
        switch t {
        case "present": return "Présent"
        case "passe_compose": return "Passé composé"
        case "imparfait": return "Imparfait"
        case "futur_proche": return "Futur proche"
        case "futur_simple": return "Futur simple"
        default: return t
        }
    }

    /// Đại từ đứng trước dạng chia: je → j' trước nguyên âm, il → il/elle/on, ils → ils/elles.
    static func subject(_ p: String, before form: String) -> String {
        if p == "je", let c = form.first, "aeiouyéèêhàâîôû".contains(c.lowercased()) { return "j'" }
        if p == "il" { return "il/elle " }
        if p == "ils" { return "ils/elles " }
        return p + " "
    }
}

struct FLine: Hashable {
    let who: String
    let fr: String
    let vi: String
    /// (thứ tự audio, giây bắt đầu, giây kết thúc)
    let segs: [Seg]
    struct Seg: Hashable { let audio: Int; let t0: Double; let t1: Double }
}

struct FTrack: Identifiable {
    let id: String
    let book: Int
    let lesson: String
    let tag: String
    let lessonVi: String
    let title: String
    let audios: [String]
    let labels: [String]
    let lines: [FLine]

    var timed: Int { lines.filter { !$0.segs.isEmpty }.count }
    func audioURL(_ i: Int) -> URL? {
        guard audios.indices.contains(i), let base = Bundle.main.resourceURL else { return nil }
        return base.appendingPathComponent(audios[i])
    }
    /// Thứ tự audio bản "Chậm" của sách nếu có.
    var slowIndex: Int? { labels.firstIndex(of: "Chậm") }
}

struct FTopic: Identifiable {
    let id: String
    let name: String
    let icon: String
    let words: [String]
    let sentences: [Sentence]
    struct Sentence: Hashable { let fr: String; let vi: String; let tag: String; let book: Int; let words: [String] }
}

@MainActor
enum FrenchData {
    // MARK: Nạp

    private static func items(_ book: Int, _ name: String) -> [[String: Any]] {
        let folder = book == 2 ? "Taxi2/content/a2" : "FrenchA1/content/a1"
        guard let base = Bundle.main.resourceURL,
              let data = try? Data(contentsOf: base.appendingPathComponent("\(folder)/\(name)")),
              let obj = try? JSONSerialization.jsonObject(with: data) else { return [] }
        if let d = obj as? [String: Any], let it = d["items"] as? [[String: Any]] { return it }
        return obj as? [[String: Any]] ?? []
    }

    static let words: [FWord] = {
        var out: [FWord] = []
        for b in [1, 2] {
            for x in items(b, "vocab.json") {
                guard let id = x["id"] as? String, let fr = x["fr"] as? String, let vi = x["vi"] as? String else { continue }
                let ex = x["example"] as? [String: Any]
                out.append(FWord(id: id, fr: fr, article: x["article"] as? String, gender: x["gender"] as? String,
                                 elision: (x["elision"] as? Bool) ?? false, pos: (x["pos"] as? String) ?? "",
                                 vi: vi, exFr: (ex?["fr"] as? String) ?? "", exVi: (ex?["vi"] as? String) ?? "",
                                 book: b, module: (x["module"] as? String) ?? ""))
            }
        }
        return out
    }()

    static let wordById: [String: FWord] = Dictionary(words.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })

    static let verbs: [FVerb] = {
        var out: [FVerb] = []
        var seen = Set<String>()
        for b in [1, 2] {
            for x in items(b, "verbs.json") {
                guard let id = x["id"] as? String, let inf = x["inf"] as? String,
                      let t = x["tenses"] as? [String: [String: String]] else { continue }
                var ex: [String: (fr: String, vi: String)] = [:]
                for (k, v) in (x["examples"] as? [String: [String: String]]) ?? [:] {
                    if let f = v["fr"], let vv = v["vi"] { ex[k] = (f, vv) }
                }
                // Động từ có ở cả hai quyển: giữ bản Taxi 1!.
                if seen.contains(inf) { continue }
                seen.insert(inf)
                out.append(FVerb(id: id, inf: inf, vi: (x["vi"] as? String) ?? "", aux: (x["aux"] as? String) ?? "avoir",
                                 pp: (x["pp"] as? String) ?? "", tenses: t, examples: ex, book: b))
            }
        }
        return out
    }()

    static let tracks: [FTrack] = {
        guard let url = Bundle.main.url(forResource: "Nghe", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let arr = obj["tracks"] as? [[String: Any]] else { return [] }
        return arr.compactMap { t in
            guard let id = t["id"] as? String, let audios = t["audios"] as? [String] else { return nil }
            let lines: [FLine] = ((t["lines"] as? [[String: Any]]) ?? []).map { l in
                let s = ((l["s"] as? [[Double]]) ?? []).compactMap { a -> FLine.Seg? in
                    a.count == 3 ? FLine.Seg(audio: Int(a[0]), t0: a[1], t1: a[2]) : nil
                }
                return FLine(who: (l["who"] as? String) ?? "", fr: (l["fr"] as? String) ?? "",
                             vi: (l["vi"] as? String) ?? "", segs: s)
            }
            return FTrack(id: id, book: (t["book"] as? Int) ?? 1, lesson: (t["lesson"] as? String) ?? "",
                          tag: (t["tag"] as? String) ?? "", lessonVi: (t["lessonVi"] as? String) ?? "",
                          title: (t["title"] as? String) ?? "", audios: audios,
                          labels: (t["labels"] as? [String]) ?? [], lines: lines)
        }
    }()

    static let topics: [FTopic] = {
        guard let url = Bundle.main.url(forResource: "Chude", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let arr = obj["topics"] as? [[String: Any]] else { return [] }
        return arr.compactMap { t in
            guard let id = t["id"] as? String else { return nil }
            let ss = ((t["sentences"] as? [[String: Any]]) ?? []).map {
                FTopic.Sentence(fr: ($0["fr"] as? String) ?? "", vi: ($0["vi"] as? String) ?? "",
                                tag: ($0["tag"] as? String) ?? "", book: ($0["book"] as? Int) ?? 1,
                                words: ($0["words"] as? [String]) ?? [])
            }
            return FTopic(id: id, name: (t["name"] as? String) ?? id, icon: (t["icon"] as? String) ?? "book",
                          words: (t["words"] as? [String]) ?? [], sentences: ss)
        }
    }()

    /// Câu thoại trong sách có chứa từ (để làm câu ví dụ thêm, #27).
    static func lessonSentences(for w: FWord, limit: Int = 2) -> [(fr: String, vi: String, tag: String)] {
        let key = norm(w.fr)
        guard key.count >= 2 else { return [] }
        var out: [(fr: String, vi: String, tag: String)] = []
        var seen = Set<String>([norm(w.exFr)])
        for t in tracks {
            for l in t.lines where !l.vi.isEmpty {
                let n = " " + norm(l.fr) + " "
                if n.contains(" " + key + " ") || n.contains("'" + key + " ") || n.contains(" " + key + "s ") {
                    let k = norm(l.fr)
                    if seen.contains(k) || l.fr.count > 120 { continue }
                    seen.insert(k)
                    out.append((fr: l.fr, vi: l.vi, tag: t.tag))
                    if out.count >= limit { return out }
                }
            }
        }
        return out
    }

    // MARK: Tra từ

    /// Chữ thường, bỏ dấu câu, ’ thành '.
    static func norm(_ s: String) -> String {
        TuLuyen.base(s)
    }

    struct Hit {
        var word: FWord?
        var verb: FVerb?
        /// Mô tả dạng chia khi từ chạm vào là một dạng chia của động từ.
        var form: String?
    }

    private static let index: (words: [String: [FWord]], forms: [String: (FVerb, String)]) = {
        var w: [String: [FWord]] = [:]
        for x in words {
            w[norm(x.fr), default: []].append(x)
            let f = TuLuyen.fold(norm(x.fr))
            if f != norm(x.fr) { w[f, default: []].append(x) }
        }
        var f: [String: (FVerb, String)] = [:]
        for v in verbs {
            f[norm(v.inf)] = (v, "Nguyên mẫu")
            if !v.pp.isEmpty, f[norm(v.pp)] == nil { f[norm(v.pp)] = (v, "Phân từ quá khứ của \(v.inf)") }
            for t in ["present", "imparfait", "futur_simple"] {
                for p in FVerb.persons {
                    guard let form = v.tenses[t]?[p] else { continue }
                    let k = norm(form)
                    if f[k] == nil { f[k] = (v, "\(p) · \(FVerb.tenseShort(t)) của \(v.inf)") }
                }
            }
        }
        return (w, f)
    }()

    static func lookup(_ raw: String, sentence: String = "") -> Hit? {
        var t = norm(raw).trimmingCharacters(in: CharacterSet(charactersIn: "-' "))
        // l'hôtel → hôtel, qu'il → il, j'ai → ai
        if let r = t.range(of: "'"), t.distance(from: t.startIndex, to: r.lowerBound) <= 3 {
            t = String(t[r.upperBound...])
        }
        guard !t.isEmpty else { return nil }
        // Ưu tiên cụm 2-3 chữ trong câu (vd. "tout droit", "pomme de terre").
        if !sentence.isEmpty {
            let ws = norm(sentence).replacingOccurrences(of: "'", with: "' ").split(separator: " ").map(String.init)
            if let i = ws.firstIndex(where: { $0 == t || $0.hasSuffix("'" + t) }) {
                for n in [3, 2] {
                    for start in max(0, i - n + 1)...i where start + n <= ws.count {
                        let phrase = ws[start..<(start + n)].joined(separator: " ").replacingOccurrences(of: "' ", with: "'")
                        if let w = index.words[phrase]?.first { return Hit(word: w) }
                    }
                }
            }
        }
        var cands = [t]
        if t.hasSuffix("s") || t.hasSuffix("x") { cands.append(String(t.dropLast())) }
        if t.hasSuffix("es") { cands.append(String(t.dropLast(2))) }
        if t.hasSuffix("e") { cands.append(String(t.dropLast())) }
        if t.hasSuffix("aux") { cands.append(String(t.dropLast(3)) + "al") }
        if t.hasSuffix("euse") { cands.append(String(t.dropLast(4)) + "eur") }
        if t.hasSuffix("trice") { cands.append(String(t.dropLast(5)) + "teur") }
        if t.hasSuffix("enne") { cands.append(String(t.dropLast(2))) }
        if t.hasSuffix("ive") { cands.append(String(t.dropLast(3)) + "if") }
        for c in cands {
            if let f = index.forms[c] { return Hit(word: index.words[c]?.first, verb: f.0, form: f.1) }
            if let w = index.words[c]?.first { return Hit(word: w) }
        }
        for c in cands {
            if let w = index.words[TuLuyen.fold(c)]?.first { return Hit(word: w) }
        }
        return nil
    }
}
