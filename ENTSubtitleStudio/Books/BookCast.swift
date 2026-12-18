// Mục Sách: đọc lời thoại bằng giọng riêng của từng nhân vật.
// Máy tự tìm lời thoại và người nói ngay trên máy (không cần mạng); câu chưa chắc có thể nhờ AI
// xác định bằng khóa API của bạn. Kết quả lưu theo từng sách (Sách/<mã>.cast.json) để chỉ phân tích một lần.
import Foundation
import AVFoundation

enum CastGender: String, Codable, CaseIterable, Identifiable {
    case male, female, unknown
    var id: String { rawValue }
    var title: String {
        switch self {
        case .male: return "Nam"
        case .female: return "Nữ"
        case .unknown: return "Chưa rõ"
        }
    }
}

/// Một giọng đọc: giọng Piper (rỗng = giọng dẫn chuyện của sách), người đọc, và độ cao giọng (nửa cung).
struct CastVoice: Codable, Hashable {
    var voice: String
    var speaker: Int
    var pitch: Int

    static let narrator = CastVoice(voice: "", speaker: 0, pitch: 0)
}

struct CastCharacter: Codable, Identifiable, Hashable {
    var id: String
    var name: String
    var gender: CastGender
    /// Giọng riêng; nil = theo giọng nam/nữ mặc định.
    var voice: CastVoice? = nil
    var firstSentence: Int
    var lines: Int = 0
    /// Bạn đã tự chọn nam/nữ: phân tích lại không đổi.
    var genderSet = false
    /// Cách gọi khác của cùng người ("cô Lan", "con bé"…), do AI tìm khi đọc cả sách.
    var aliases: [String]? = nil
    /// AI tìm thấy khi đọc cả sách: giữ trong danh sách dù chưa có câu thoại nào.
    var fromScan: Bool? = nil
}

/// Một khúc của câu: lời dẫn chuyện hoặc lời thoại của một người.
struct CastSegment: Codable, Hashable {
    var text: String
    /// Lời thoại (không phải lời dẫn).
    var talk: Bool
    /// Mã nhân vật; nil = chưa biết tên (đọc theo giới tính nếu biết, không thì giọng dẫn chuyện).
    var who: String? = nil
    var gender: CastGender? = nil
    /// Máy chắc chắn về người nói.
    var sure = true
    /// Bạn đã tự chọn người nói.
    var manual = false

    enum CodingKeys: String, CodingKey { case text = "t", talk = "k", who = "w", gender = "g", sure = "s", manual = "m" }
}

struct BookCast: Codable {
    static let currentVersion = 1
    var version = BookCast.currentVersion
    var enabled = true
    /// Nhân vật nam/nữ chưa chọn giọng riêng đọc bằng hai giọng này. Mặc định: giọng dẫn chuyện,
    /// riêng nam hạ 4 nửa cung để nghe khác lời dẫn khi máy chỉ có giọng nữ.
    var maleVoice = CastVoice(voice: "", speaker: 0, pitch: -4)
    var femaleVoice = CastVoice(voice: "", speaker: 0, pitch: 0)
    var characters: [CastCharacter] = []
    /// Chỉ các câu có lời thoại.
    var segments: [Int: [CastSegment]] = [:]
    /// Chương đã nhờ AI xác định.
    var aiChapters: Set<Int> = []
    /// Chỉ dùng hai giọng (nam, nữ) cho cả sách, bỏ qua giọng riêng của từng nhân vật (vẫn giữ để bật lại).
    var twoVoices: Bool? = nil
    /// AI đã đọc cả sách để lập danh sách nhân vật.
    var scanned: Bool? = nil
    /// Mô tả truyện (tên truyện, bối cảnh, nhân vật, quan hệ, cách xưng hô) bạn viết hoặc nhờ AI soạn;
    /// gửi kèm mỗi lần nhờ AI để nhận ra người nói đúng hơn.
    var story: String? = nil
    static let maxStory = 3000
    /// Phần mở đầu gửi kèm cho AI (rỗng nếu chưa có mô tả).
    var storyHeader: String {
        let t = (story ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? "" : "Mô tả truyện do người nghe cung cấp (coi là đúng):\n" + String(t.prefix(BookCast.maxStory)) + "\n\n"
    }
    var onlyTwo: Bool { twoVoices ?? false }

    func character(_ id: String?) -> CastCharacter? {
        guard let id else { return nil }
        return characters.first { $0.id == id }
    }

    /// Giọng cho một khúc; nil = giọng dẫn chuyện.
    func voice(for s: CastSegment) -> CastVoice? {
        guard s.talk else { return nil }
        let g: CastGender
        if let c = character(s.who) {
            if !onlyTwo, let v = c.voice { return v }
            g = c.gender
        } else {
            g = s.gender ?? .unknown
        }
        switch g {
        case .male: return maleVoice
        case .female: return femaleVoice
        case .unknown: return nil
        }
    }

    /// Câu này có khúc nào đọc khác giọng dẫn chuyện không.
    func needsVoices(_ i: Int) -> [CastSegment]? {
        guard enabled, let segs = segments[i] else { return nil }
        return segs.contains { voice(for: $0).map { $0 != .narrator } ?? false } ? segs : nil
    }

    /// Nhân vật nói trong một đoạn câu: mới xuất hiện trước, rồi người đã gặp (nói nhiều trước).
    func cast(in range: Range<Int>) -> (new: [CastCharacter], seen: [CastCharacter], unsure: Int, talk: Int) {
        var count: [String: Int] = [:]
        var unsure = 0, talk = 0
        for i in range {
            guard let segs = segments[i] else { continue }
            for s in segs where s.talk {
                talk += 1
                if !s.sure && !s.manual { unsure += 1 }
                if let w = s.who { count[w, default: 0] += 1 }
            }
        }
        let list = characters.filter { count[$0.id] != nil }
        let new = list.filter { range.contains($0.firstSentence) }.sorted { $0.firstSentence < $1.firstSentence }
        let seen = list.filter { !range.contains($0.firstSentence) }.sorted { count[$0.id]! > count[$1.id]! }
        return (new, seen, unsure, talk)
    }

    /// Lời thoại đầu tiên của nhân vật trong đoạn câu (để nghe thử).
    func firstLine(of id: String, in range: Range<Int>) -> String? {
        for i in range {
            if let s = segments[i]?.first(where: { $0.talk && $0.who == id }) { return s.text }
        }
        return nil
    }

    mutating func recount() {
        var n: [String: Int] = [:]
        var first: [String: Int] = [:]
        for (i, segs) in segments {
            for s in segs where s.talk {
                if let w = s.who {
                    n[w, default: 0] += 1
                    first[w] = min(first[w] ?? Int.max, i)
                }
            }
        }
        for k in characters.indices {
            characters[k].lines = n[characters[k].id] ?? 0
            if let f = first[characters[k].id] { characters[k].firstSentence = f }
        }
        // Bỏ nhân vật không còn câu nào, trừ người bạn đã chọn giọng hay giới tính.
        characters.removeAll { $0.lines == 0 && $0.voice == nil && !$0.genderSet && $0.fromScan != true }
    }

    /// Tìm nhân vật theo tên (không phân biệt hoa thường; "Lan" khớp "Hoàng Lan").
    func find(_ name: String) -> CastCharacter? {
        let n = name.lowercased()
        if let c = characters.first(where: { $0.name.lowercased() == n }) { return c }
        if let c = characters.first(where: { ($0.aliases ?? []).contains { $0.lowercased() == n } }) { return c }
        return characters.first { c in
            let m = c.name.lowercased()
            return m.hasSuffix(" " + n) || n.hasSuffix(" " + m)
        }
    }

    @discardableResult
    mutating func addCharacter(_ name: String, gender: CastGender, at i: Int) -> String {
        if let c = find(name) {
            if let k = characters.firstIndex(where: { $0.id == c.id }), characters[k].gender == .unknown, gender != .unknown,
               !characters[k].genderSet {
                characters[k].gender = gender
            }
            return c.id
        }
        let c = CastCharacter(id: UUID().uuidString, name: String(name.prefix(40)), gender: gender, firstSentence: i)
        characters.append(c)
        return c.id
    }
}

enum BookCastStore {
    static func url(_ id: String) -> URL { BookLibrary.folder.appendingPathComponent(id + ".cast.json") }

    static func load(_ id: String) -> BookCast? {
        guard let d = try? Data(contentsOf: url(id)),
              let c = try? JSONDecoder().decode(BookCast.self, from: d),
              c.version == BookCast.currentVersion else { return nil }
        return c
    }

    static func save(_ c: BookCast, id: String) {
        if let d = try? JSONEncoder().encode(c) { try? d.write(to: url(id), options: .atomic) }
    }

    static func remove(_ id: String) { try? FileManager.default.removeItem(at: url(id)) }
}

// MARK: - Tìm lời thoại và người nói (trên máy)

enum DialogueAnalyzer {
    /// Đại từ, danh xưng và giới tính.
    static let titles: [String: CastGender] = [
        "anh": .male, "ông": .male, "chàng": .male, "gã": .male, "lão": .male, "cậu": .male, "thằng": .male,
        "hắn": .male, "y": .male, "ngài": .male, "chú": .male, "he": .male, "mr": .male,
        "cô": .female, "nàng": .female, "bà": .female, "chị": .female, "ả": .female, "mụ": .female, "thị": .female,
        "she": .female, "mrs": .female, "ms": .female, "miss": .female,
        "em": .unknown, "nó": .unknown, "bác": .unknown, "cụ": .unknown, "người": .unknown, "họ": .unknown,
    ]
    /// Người thân gọi thẳng như tên nhân vật.
    static let kin: [String: CastGender] = ["mẹ": .female, "má": .female, "bố": .male, "cha": .male,
                                             "dì": .female, "thím": .female, "mợ": .female]
    /// Từ ghép chỉ người: chữ sau → giới tính (đi sau một danh xưng).
    static let nounTails: [String: CastGender] = ["gái": .female, "trai": .male, "nữ": .female, "bé": .unknown,
                                                   "già": .unknown, "lão": .unknown, "cụ": .unknown, "ông": .male, "bà": .female]
    static let selfWords: Set<String> = ["tôi", "ta", "mình", "tao", "tớ", "i", "we"]
    static let suffixes: Set<String> = ["ta", "ấy", "kia", "này", "nọ"]
    static let verbs1: Set<String> = [
        "nói", "hỏi", "đáp", "bảo", "thưa", "kêu", "hét", "gọi", "quát", "nhắc", "than", "gắt", "rít", "thốt",
        "reo", "la", "nạt", "mắng", "nài", "van", "khóc", "cười", "lẩm", "lầm", "thầm", "cắt", "ngắt",
        "xen", "giục", "dặn", "đề", "khuyên", "chen", "gào", "rên", "hừ", "nhắn", "thì", "trả", "lên", "cất",
        "said", "asked", "replied", "shouted", "whispered", "cried", "answered", "called", "muttered", "added",
    ]
    /// Chữ đầu của động từ hai chữ phải đi cùng chữ sau mới là "nói".
    static let verbPairs: [String: Set<String>] = [
        "lẩm": ["bẩm", "nhẩm"], "lầm": ["bầm"], "thì": ["thầm", "thào"], "trả": ["lời"], "lên": ["tiếng", "giọng"],
        "cất": ["tiếng", "giọng", "lời"], "cắt": ["ngang", "lời"], "ngắt": ["lời"], "xen": ["vào"], "đề": ["nghị"],
        "chen": ["vào"],
    ]
    static let stop: Set<String> = [
        "rồi", "nhưng", "và", "khi", "lúc", "sau", "thì", "còn", "nếu", "vì", "bởi", "tuy", "dù", "mà", "đến", "cho",
        "lại", "cũng", "vẫn", "đã", "đang", "sẽ", "không", "chẳng", "chả", "cả", "mọi", "ai", "gì", "đây", "đó", "này",
        "kia", "thế", "vậy", "ừ", "vâng", "dạ", "ơi", "à", "ồ", "ôi", "trời", "chúng", "các", "những", "một", "hai",
        "bỗng", "chợt", "liền", "bèn", "nghe", "thấy", "xong", "giờ", "nay", "hôm", "trong", "ngoài", "trên", "dưới",
        "then", "but", "and", "the", "a", "they", "you", "it", "this", "that", "when", "so",
    ]

    private struct Token {
        var word: String      // đã bỏ dấu câu
        var lower: String
        var cap: Bool
        var endsClause: Bool  // sau chữ này có dấu , . ; : ! ? …
    }

    private static let trimSet = CharacterSet.punctuationCharacters.union(.symbols)

    private static func tokens(_ text: String) -> [Token] {
        text.split(whereSeparator: { $0.isWhitespace }).compactMap { raw in
            let w = String(raw).trimmingCharacters(in: trimSet)
            guard !w.isEmpty else { return nil }
            let tail = raw.last.map { ",.;:!?…".contains($0) } ?? false
            return Token(word: w, lower: w.lowercased(), cap: w.first?.isUppercase ?? false, endsClause: tail)
        }
    }

    private static func isNameWord(_ t: Token) -> Bool {
        t.cap && !stop.contains(t.lower) && titles[t.lower] == nil && kin[t.lower] == nil && !selfWords.contains(t.lower)
            && t.word.count <= 12 && t.word.allSatisfy { $0.isLetter }
    }

    /// Người nói tìm được trong lời dẫn.
    struct Attribution {
        var name: String?
        var gender: CastGender
        var narratorSelf = false
        /// "cô gái", "ông lão", "bà mẹ": một người chưa tên, không phải đại từ chỉ người vừa nhắc.
        var noun = false
    }

    /// Tìm "Lan nói", "cô gái hỏi", "anh ta đáp", "mẹ bảo"… trong một đoạn lời dẫn.
    static func attribution(in text: String, votes: [String: CastGender]) -> Attribution? {
        let t = tokens(text)
        guard !t.isEmpty else { return nil }
        for j in t.indices {
            guard verbs1.contains(t[j].lower) else { continue }
            if let need = verbPairs[t[j].lower] {
                guard j + 1 < t.count, need.contains(t[j + 1].lower) else { continue }
            }
            // Lùi qua tối đa 3 chữ viết thường (khẽ, vội, quay sang…), không vượt dấu câu.
            var p = j - 1
            var skipped = 0
            while p >= 0, !t[p].endsClause, !t[p].cap, titles[t[p].lower] == nil, kin[t[p].lower] == nil,
                  !selfWords.contains(t[p].lower), suffixes.contains(t[p].lower) == false, nounTails[t[p].lower] == nil,
                  skipped < 3 {
                p -= 1; skipped += 1
            }
            guard p >= 0 else { continue }
            if let a = subject(endingAt: p, in: t, votes: votes) { return a }
        }
        return nil
    }

    /// Chủ ngữ kết thúc ở chữ p.
    private static func subject(endingAt p: Int, in t: [Token], votes: [String: CastGender]) -> Attribution? {
        let w = t[p]
        // "anh ta", "cô ấy"… (trước khi xét "ta" là người kể chuyện xưng "ta")
        if suffixes.contains(w.lower), p > 0, let g = titles[t[p - 1].lower] {
            return Attribution(name: nil, gender: g)
        }
        if selfWords.contains(w.lower) { return Attribution(name: nil, gender: .unknown, narratorSelf: true) }
        if let g = kin[w.lower] {
            // "Mẹ bảo" → nhân vật Mẹ; "bà mẹ nói" → một người nữ chưa rõ tên.
            if p == 0 || titles[t[p - 1].lower] == nil {
                return Attribution(name: String(w.word.prefix(1)).uppercased() + w.word.dropFirst(), gender: g)
            }
            return Attribution(name: nil, gender: g, noun: true)
        }
        if isNameWord(w) {
            var s = p
            while s - 1 >= 0, isNameWord(t[s - 1]), p - s < 3, !t[s - 1].endsClause { s -= 1 }
            let name = t[s...p].map(\.word).joined(separator: " ")
            var g: CastGender = .unknown
            if s > 0, let tg = titles[t[s - 1].lower] { g = tg }
            if g == .unknown { g = votes[name] ?? .unknown }
            if g == .unknown { g = middleNameGender(t[s...p].map(\.lower)) }
            return Attribution(name: name, gender: g)
        }
        // "cô gái", "chàng trai", "người phụ nữ", "ông lão"…
        if let tg = nounTails[w.lower], p > 0, let g0 = titles[t[p - 1].lower] {
            let g = tg != .unknown ? tg : g0
            return Attribution(name: nil, gender: g, noun: true)
        }
        if let g = titles[w.lower] { return Attribution(name: nil, gender: g) }
        return nil
    }

    static func middleNameGender(_ parts: [String]) -> CastGender {
        guard parts.count >= 3 else { return .unknown }
        if parts.dropLast().contains("thị") { return .female }
        if parts.dropLast().contains("văn") { return .male }
        return .unknown
    }

    /// Đếm cả sách: "anh Tuấn", "cô Lan"… để biết giới tính của tên.
    static func votes(_ sentences: [String]) -> [String: CastGender] {
        var m: [String: Int] = [:], f: [String: Int] = [:]
        for s in sentences {
            let t = tokens(s)
            guard t.count > 1 else { continue }
            for k in 0..<(t.count - 1) {
                guard !t[k].endsClause, let g = titles[t[k].lower], g != .unknown, isNameWord(t[k + 1]) else { continue }
                var e = k + 1
                while e + 1 < t.count, isNameWord(t[e + 1]), e - k < 3, !t[e].endsClause { e += 1 }
                let name = t[(k + 1)...e].map(\.word).joined(separator: " ")
                if g == .male { m[name, default: 0] += 1 } else { f[name, default: 0] += 1 }
            }
        }
        var out: [String: CastGender] = [:]
        for n in Set(m.keys).union(f.keys) {
            let a = m[n] ?? 0, b = f[n] ?? 0
            if b == 0, a > 0 { out[n] = .male } else if a == 0, b > 0 { out[n] = .female }
            else if a >= 2 * b { out[n] = .male } else if b >= 2 * a { out[n] = .female }
        }
        return out
    }

    /// Tách các câu của một đoạn thành khúc lời dẫn / lời thoại.
    static func pieces(_ idx: [Int], _ sentences: [String]) -> [(Int, String, Bool)] {
        let texts = idx.map { sentences[$0] }
        let quoteChars: Set<Character> = ["“", "”", "«", "»", "\""]
        let hasQuote = texts.contains { $0.contains(where: { quoteChars.contains($0) }) }
        let first = texts.first?.trimmingCharacters(in: .whitespaces) ?? ""
        let dashStart = ["-", "–", "—"].contains { first.hasPrefix($0) }
        guard hasQuote || dashStart else { return [] }
        var out: [(Int, String, Bool)] = []
        var inQuote = false
        for (n, i) in idx.enumerated() {
            var cur = ""
            let s = Array(texts[n])
            func flush(_ q: Bool) {
                if !cur.trimmingCharacters(in: .whitespaces).isEmpty { out.append((i, cur, q)) }
                cur = ""
            }
            for (k, ch) in s.enumerated() {
                if hasQuote {
                    switch ch {
                    case "“", "«": flush(inQuote); inQuote = true; cur.append(ch)
                    case "”", "»": cur.append(ch); flush(true); inQuote = false
                    case "\"":
                        if inQuote { cur.append(ch); flush(true); inQuote = false } else { flush(false); inQuote = true; cur.append(ch) }
                    default: cur.append(ch)
                    }
                } else {
                    // Gạch đầu dòng: mỗi gạch ở đầu câu hoặc giữa hai khoảng trắng đổi lời thoại ↔ lời dẫn.
                    let isDash = ch == "-" || ch == "–" || ch == "—"
                    let atStart = s[..<k].allSatisfy { $0.isWhitespace }
                    let spaced = k > 0 && s[k - 1].isWhitespace && (k + 1 >= s.count || s[k + 1].isWhitespace)
                    if isDash && (atStart || spaced) {
                        flush(inQuote)
                        inQuote.toggle()
                    } else {
                        cur.append(ch)
                    }
                }
            }
            flush(inQuote)
        }
        // Khúc chỉ có dấu câu: gộp vào khúc trước cùng câu.
        var merged: [(Int, String, Bool)] = []
        for p in out {
            let hasWord = p.1.contains { $0.isLetter || $0.isNumber }
            if !hasWord, let last = merged.last, last.0 == p.0 {
                merged[merged.count - 1].1 += p.1
            } else if hasWord {
                merged.append(p)
            } else if let last = merged.last, last.0 == p.0 {
                merged[merged.count - 1].1 += p.1
            }
        }
        return merged.map { ($0.0, $0.1.trimmingCharacters(in: .whitespaces), $0.2) }
    }

    private struct Spk: Equatable { var who: String?; var gender: CastGender?; var narratorSelf = false }

    /// Phân tích một đoạn câu (cả sách hoặc một chương), giữ nhân vật và các câu bạn đã tự chọn.
    static func analyze(sentences: [String], paragraphEnds: [Bool], range: Range<Int>, into cast: BookCast) -> BookCast {
        var c = cast
        let votes = votes(sentences)
        // Giữ câu bạn đã tự chọn; bỏ kết quả cũ trong đoạn.
        var keep: [Int: [CastSegment]] = [:]
        for i in range { if let s = c.segments[i], s.contains(where: { $0.manual }) { keep[i] = s } }
        for i in range { c.segments[i] = nil }

        // Các đoạn văn.
        var paras: [[Int]] = []
        var cur: [Int] = []
        for i in range {
            cur.append(i)
            if paragraphEnds.indices.contains(i) && paragraphEnds[i] { paras.append(cur); cur = [] }
        }
        if !cur.isEmpty { paras.append(cur) }

        var recent: [(id: String, gender: CastGender, at: Int)] = []
        var history: [Spk] = []
        var prevWasTalk = false
        var prevLast = ""
        /// Nhân vật đứng đầu đoạn lời dẫn ngay trước ("Mẹ đứng dậy, …").
        var prevActor: String?
        let kinNames = Set(kin.keys)
        func isKin(_ id: String) -> Bool { kinNames.contains(c.character(id)?.name.lowercased() ?? "") }

        func remember(_ id: String, _ i: Int) {
            let g = c.character(id)?.gender ?? .unknown
            recent.removeAll { $0.id == id }
            recent.append((id, g, i))
            if recent.count > 12 { recent.removeFirst() }
        }

        for para in paras {
            if let kept = para.first(where: { keep[$0] != nil }) {
                for i in para where keep[i] != nil { c.segments[i] = keep[i] }
                prevWasTalk = true
                prevLast = sentences[para.last!]
                if let w = keep[kept]?.first(where: { $0.talk })?.who { remember(w, kept) }
                continue
            }
            let ps = pieces(para, sentences)
            let talk = ps.contains { $0.2 }
            guard talk else {
                prevWasTalk = false
                prevLast = sentences[para.last!]
                prevActor = nil
                if let a = introSubject(sentences[para.first!], votes: votes) ?? kinIntro(sentences[para.first!]),
                   let n = a.name, let ch = c.find(n) {
                    prevActor = ch.id
                }
                // Nhắc tên nhân vật đã biết trong lời dẫn: cập nhật người vừa xuất hiện.
                if !c.characters.isEmpty {
                    var byWord: [Substring: String] = [:]
                    for ch in c.characters { if let w = ch.name.split(separator: " ").last { byWord[w] = ch.id } }
                    for i in para {
                        for w in sentences[i].split(whereSeparator: { !$0.isLetter }) {
                            if let id = byWord[w] { remember(id, i) }
                        }
                    }
                }
                continue
            }
            let narration = ps.filter { !$0.2 }.map { $0.1 }.joined(separator: " ")
            var a = attribution(in: narration, votes: votes)
            if a == nil, prevLast.trimmingCharacters(in: .whitespaces).hasSuffix(":") {
                a = attribution(in: prevLast, votes: votes) ?? introSubject(prevLast, votes: votes)
            }
            // "Minh đưa tiền qua ô cửa: “…”": người làm việc ngay trong đoạn có lời thoại.
            var beat = false
            if a == nil, !narration.isEmpty, let b = introSubject(narration, votes: votes) ?? kinIntro(narration),
               let n = b.name {
                let colon = narration.trimmingCharacters(in: .whitespaces).hasSuffix(":")
                // Không có dấu hai chấm: chỉ nhận tên đã biết, tránh coi chữ đầu câu ("Tiếng chuông…") là nhân vật.
                if colon || c.find(n) != nil || kin[n.lowercased()] != nil {
                    a = b
                    beat = !colon
                }
            }
            let at = para.first!
            var spk = Spk(who: nil, gender: nil)
            var sure = false
            if let a {
                if a.narratorSelf {
                    spk = Spk(who: nil, gender: nil, narratorSelf: true); sure = true
                } else if let n = a.name {
                    let id = c.addCharacter(n, gender: a.gender, at: at)
                    spk = Spk(who: id, gender: nil); sure = !beat
                } else if a.noun {
                    // "cô gái hỏi": một người chưa tên, chỉ biết giới tính.
                    spk = Spk(who: nil, gender: a.gender); sure = true
                } else if a.gender != .unknown {
                    // Đại từ "cô", "anh"…: người gần nhất cùng giới tính (hoặc chưa rõ), ưu tiên người không phải
                    // người thân (mẹ, bố…), vì người thân thường được gọi thẳng.
                    let near = recent.filter { at - $0.at < 60 && ($0.gender == a.gender || $0.gender == .unknown) }
                    let pick = near.last(where: { !isKin($0.id) }) ?? near.last(where: { $0.gender == a.gender })
                    if let pick {
                        spk = Spk(who: pick.id, gender: nil)
                        sure = Set(near.filter { $0.gender == a.gender }.map { $0.id }).subtracting([pick.id]).isEmpty
                        // Đại từ cho biết giới tính của nhân vật chưa rõ.
                        if pick.gender == .unknown, let k = c.characters.firstIndex(where: { $0.id == pick.id }),
                           !c.characters[k].genderSet {
                            c.characters[k].gender = a.gender
                        }
                    } else {
                        spk = Spk(who: nil, gender: a.gender); sure = true
                    }
                } else if let last = recent.last, at - last.at < 30 {
                    spk = Spk(who: last.id, gender: nil); sure = false
                }
            } else if !prevWasTalk, let actor = prevActor {
                // "Mẹ đứng dậy, …" rồi một câu thoại: đoán là người vừa làm.
                spk = Spk(who: actor, gender: nil); sure = false
            } else if prevWasTalk, history.count >= 2, history[history.count - 2] != history[history.count - 1] {
                // Hai người nói xen kẽ: đoán người nói trước đó.
                spk = history[history.count - 2]; sure = false
            }
            var segsByIndex: [Int: [CastSegment]] = [:]
            for p in ps {
                var s = CastSegment(text: p.1, talk: p.2)
                if p.2 {
                    if spk.narratorSelf { s.who = nil; s.gender = nil } else { s.who = spk.who; s.gender = spk.gender }
                    s.sure = sure
                }
                segsByIndex[p.0, default: []].append(s)
            }
            for i in para {
                guard let segs = segsByIndex[i] else { continue }
                if segs.contains(where: { $0.talk }) { c.segments[i] = segs }
            }
            if let w = spk.who { remember(w, at) }
            history.append(spk)
            if history.count > 4 { history.removeFirst() }
            prevWasTalk = true
            prevLast = sentences[para.last!]
            prevActor = nil
        }
        c.recount()
        return c
    }

    /// "Mẹ đứng dậy, …" → người thân đứng đầu câu.
    private static func kinIntro(_ text: String) -> Attribution? {
        guard let first = tokens(text).first, let g = kin[first.lower], first.cap else { return nil }
        return Attribution(name: String(first.word.prefix(1)).uppercased() + first.word.dropFirst(), gender: g)
    }

    /// "Lan quay sang Minh:" → chủ ngữ đứng đầu câu.
    private static func introSubject(_ text: String, votes: [String: CastGender]) -> Attribution? {
        let t = tokens(text)
        guard !t.isEmpty else { return nil }
        if t.count > 1, let g = titles[t[0].lower], isNameWord(t[1]) {
            var e = 1
            while e + 1 < t.count, isNameWord(t[e + 1]), e < 3 { e += 1 }
            return Attribution(name: t[1...e].map(\.word).joined(separator: " "), gender: g)
        }
        if isNameWord(t[0]) {
            var e = 0
            while e + 1 < t.count, isNameWord(t[e + 1]), e < 2 { e += 1 }
            let name = t[0...e].map(\.word).joined(separator: " ")
            return Attribution(name: name, gender: votes[name] ?? middleNameGender(t[0...e].map(\.lower)))
        }
        return nil
    }
}

// MARK: - Nhờ AI xác định câu chưa chắc

enum CastAI {
    struct Item { let id: Int; let sentence: Int; let segment: Int }
    struct Batch { let payload: String; let items: [Item] }
    struct Plan {
        let chapter: Int
        let batches: [Batch]
        var lines: Int { batches.reduce(0) { $0 + $1.items.count } }
        let tokens: Int
    }

    static let system = """
    Bạn xác định người nói của từng lời thoại trong một đoạn truyện. Các lời thoại cần xác định được đánh dấu [số] ngay trước lời thoại. \
    Dựa vào lời dẫn xung quanh, cách xưng hô (anh/em, mẹ/con, ông/cháu…) và mạch hội thoại; hai người nói xen kẽ thì theo lượt. \
    Nếu có mô tả truyện của người nghe, coi đó là thông tin đúng về nhân vật, quan hệ và cách xưng hô. \
    Danh sách nhân vật chỉ là gợi ý do máy đoán, có thể sai. Dùng đúng tên trong danh sách nếu khớp, tên mới thì viết như trong truyện; \
    nếu là nhân vật chưa có tên thì để speaker rỗng và cho biết giới tính nếu đoán được; \
    nếu là người kể chuyện xưng "tôi" thì speaker là "tôi". \
    Chỉ trả về JSON dạng {"lines":[{"id":1,"speaker":"Lan","gender":"female"}]}, gender là male, female hoặc unknown.
    """

    static let schema: [String: Any] = [
        "type": "object",
        "properties": [
            "lines": [
                "type": "array",
                "items": [
                    "type": "object",
                    "properties": [
                        "id": ["type": "integer"],
                        "speaker": ["type": "string"],
                        "gender": ["type": "string", "enum": ["male", "female", "unknown"]],
                    ],
                    "required": ["id", "speaker", "gender"],
                    "additionalProperties": false,
                ],
            ],
        ],
        "required": ["lines"],
        "additionalProperties": false,
    ]

    /// Chuẩn bị gửi. all = true: mọi lời thoại của chương (trừ câu bạn đã tự chọn), gửi kèm cả chương làm ngữ cảnh.
    /// all = false: chỉ các lời thoại chưa chắc, kèm đoạn văn trước đó.
    static func plan(chapter k: Int, range: Range<Int>, sentences: [String], paragraphEnds: [Bool], cast: BookCast,
                     all: Bool = false) -> Plan {
        var paras: [[Int]] = []
        var cur: [Int] = []
        for i in range {
            cur.append(i)
            if paragraphEnds.indices.contains(i) && paragraphEnds[i] { paras.append(cur); cur = [] }
        }
        if !cur.isEmpty { paras.append(cur) }

        let known = cast.cast(in: range)
        var people = known.new + known.seen
        if cast.scanned == true {
            // Đã đọc cả sách: gửi cả danh sách chung để tên và giới tính thống nhất giữa các chương.
            for ch in cast.characters where !people.contains(where: { $0.id == ch.id }) { people.append(ch) }
        }
        let names = people.prefix(80).map { ch -> String in
            var t = "\(ch.name) (\(ch.gender.title.lowercased())"
            if let a = ch.aliases, !a.isEmpty { t += "; còn gọi: " + a.prefix(6).joined(separator: ", ") }
            return t + ")"
        }
        let header = cast.storyHeader + (names.isEmpty ? "Chưa có nhân vật nào." :
            (cast.scanned == true ? "Danh sách nhân vật của cả sách (đã kiểm tra): " : "Nhân vật máy đoán: ") + names.joined(separator: "; ") + ".")

        var batches: [Batch] = []
        var body = ""
        var items: [Item] = []
        var nextID = 1
        var lastAdded = -1
        func close() {
            if !items.isEmpty { batches.append(Batch(payload: header + "\n\n" + body, items: items)) }
            body = ""; items = []; lastAdded = -1
        }
        for (pi, para) in paras.enumerated() {
            func ask(_ s: CastSegment) -> Bool { s.talk && !s.manual && (all || !s.sure) }
            let needs = para.contains { i in cast.segments[i]?.contains(where: ask) ?? false }
            guard needs || all else { continue }
            var text = ""
            if pi > 0 && lastAdded != pi - 1 {
                let prev = paras[pi - 1].map { sentences[$0] }.joined(separator: " ")
                text += String(prev.suffix(400)) + "\n"
            }
            for i in para {
                if let segs = cast.segments[i] {
                    for (n, s) in segs.enumerated() {
                        if ask(s) {
                            text += "[\(nextID)]"
                            items.append(Item(id: nextID, sentence: i, segment: n))
                            nextID += 1
                        }
                        text += s.text + " "
                    }
                } else {
                    text += sentences[i] + " "
                }
            }
            body += text + "\n"
            lastAdded = pi
            if items.count >= 60 || body.count > (all ? 12000 : 9000) { close() }
        }
        close()
        // Tiếng Việt khoảng 3 ký tự một token; trả lời khoảng 20 token một câu.
        let input = batches.reduce(0) { $0 + ($1.payload.count + system.count) / 3 }
        let output = batches.reduce(0) { $0 + $1.items.count * 20 }
        return Plan(chapter: k, batches: batches, tokens: input + output)
    }

    // MARK: Đọc cả sách để lập danh sách nhân vật

    struct ScanPlan { let batches: [String]; let tokens: Int }

    static let scanSystem = """
    Bạn đọc các đoạn có lời thoại của một cuốn truyện (lời thoại dài đã được rút gọn) và lập danh sách nhân vật có nói. \
    Với mỗi nhân vật: name là tên chính (tên riêng nếu có, không thì cách gọi hay dùng nhất như "Mẹ", "ông lão"), \
    gender là male, female hoặc unknown, aliases là các cách khác truyện dùng để chỉ đúng người đó \
    (ví dụ "cô Lan", "con bé", "Hoàng Lan"); không đưa đại từ chung chung như "cô", "anh", "nó" vào aliases. \
    Nếu có mô tả truyện của người nghe, dựa vào đó. Gộp các tên cùng một người. Giữ nhân vật đã có trong danh sách, chỉ sửa giới tính nếu chắc chắn và thêm aliases. \
    Chỉ trả về JSON {"characters":[{"name":"Lan","gender":"female","aliases":["cô Lan"]}]}.
    """

    static let scanSchema: [String: Any] = [
        "type": "object",
        "properties": [
            "characters": [
                "type": "array",
                "items": [
                    "type": "object",
                    "properties": [
                        "name": ["type": "string"],
                        "gender": ["type": "string", "enum": ["male", "female", "unknown"]],
                        "aliases": ["type": "array", "items": ["type": "string"]],
                    ],
                    "required": ["name", "gender", "aliases"],
                    "additionalProperties": false,
                ],
            ],
        ],
        "required": ["characters"],
        "additionalProperties": false,
    ]

    /// Chuẩn bị đọc cả sách: các đoạn có lời thoại (kèm câu dẫn trước đó), lời thoại dài rút gọn để đỡ tốn token.
    static func scanPlan(sentences: [String], paragraphEnds: [Bool], cast: BookCast) -> ScanPlan {
        var paras: [[Int]] = []
        var cur: [Int] = []
        for i in sentences.indices {
            cur.append(i)
            if paragraphEnds.indices.contains(i) && paragraphEnds[i] { paras.append(cur); cur = [] }
        }
        if !cur.isEmpty { paras.append(cur) }
        var batches: [String] = []
        var body = ""
        var lastAdded = -1
        for (pi, para) in paras.enumerated() {
            let talk = para.contains { cast.segments[$0]?.contains { $0.talk } ?? false }
            guard talk else { continue }
            var text = ""
            if pi > 0 && lastAdded != pi - 1 {
                let prev = paras[pi - 1].map { sentences[$0] }.joined(separator: " ")
                text += String(prev.suffix(200)) + "\n"
            }
            for i in para {
                if let segs = cast.segments[i] {
                    for seg in segs {
                        text += (seg.talk && seg.text.count > 90 ? String(seg.text.prefix(80)) + "…”" : seg.text) + " "
                    }
                } else {
                    text += sentences[i] + " "
                }
            }
            body += text + "\n"
            lastAdded = pi
            if body.count > 14000 { batches.append(body); body = "" }
        }
        if !body.isEmpty { batches.append(body) }
        let input = batches.reduce(0) { $0 + ($1.count + scanSystem.count + cast.storyHeader.count + 1500) / 3 }
        let output = batches.count * 600
        return ScanPlan(batches: batches, tokens: input + output)
    }

    // MARK: Nhờ AI soạn mô tả truyện

    static let storySystem = """
    Bạn đọc phần đầu và vài đoạn rải rác của một cuốn truyện, rồi viết bằng tiếng Việt một mô tả ngắn (dưới 1500 ký tự) \
    để giúp một AI khác nhận ra ai đang nói mỗi lời thoại. Gồm: tên truyện nếu biết, thể loại, bối cảnh; \
    truyện kể ở ngôi nào (người kể xưng "tôi" là ai, nam hay nữ); các nhân vật chính, mỗi người một dòng: \
    tên, nam hay nữ, tuổi hoặc vai (trẻ con, người già…), quan hệ với người khác, các cách gọi khác, \
    cách xưng hô thường dùng (ví dụ Lan gọi Minh là "anh", xưng "em"). Chỉ viết điều đọc được trong truyện, \
    không đoán phần chưa đọc. Chỉ trả về JSON {"story":"…"}.
    """

    struct StoryPlan { let payload: String; let tokens: Int }

    /// Lấy tên sách, mục lục, đầu sách và ba đoạn ở giữa sách (có lời thoại) để AI soạn mô tả.
    static func storyPlan(title: String, chapters: [String], sentences: [String], cast: BookCast) -> StoryPlan {
        var out = "Tên sách: \(title)\n"
        if !chapters.isEmpty { out += "Mục lục: " + chapters.prefix(40).joined(separator: " | ") + "\n" }
        var head = ""
        for t in sentences { if head.count > 7000 { break }; head += t + " " }
        out += "\nĐầu sách:\n" + head + "\n"
        let n = sentences.count
        for f in [0.3, 0.55, 0.8] where n > 400 {
            var i = Int(Double(n) * f)
            // Bắt đầu ở câu có lời thoại gần đó.
            if let k = (i..<min(n, i + 300)).first(where: { cast.segments[$0]?.contains { $0.talk } ?? false }) { i = max(0, k - 3) }
            var part = ""
            while i < n && part.count < 2200 { part += sentences[i] + " "; i += 1 }
            out += "\nĐoạn ở khoảng \(Int(f * 100))% sách:\n" + part + "\n"
        }
        return StoryPlan(payload: out, tokens: (out.count + storySystem.count) / 3 + 700)
    }

    @MainActor
    static func draftStory(_ plan: StoryPlan) async throws -> String {
        let s = TranslateSettings.shared
        let kind = s.provider
        let key = KeyStore.shared.keys(for: kind).filter(\.enabled).compactMap { KeyStore.shared.secret(for: $0) }.first
        guard key != nil || kind == .openaiCompatible else {
            throw AudioError.message("Chưa có khóa API cho \(kind.title). Thêm khóa ở bước 2 (Dịch) trước.")
        }
        let schema: [String: Any] = ["type": "object", "properties": ["story": ["type": "string"]],
                                     "required": ["story"], "additionalProperties": false]
        let req = ProviderRequest(systemPrompt: storySystem, payload: plan.payload,
                                  schema: kind == .openaiCompatible ? nil : schema, maxOutputTokens: 3000)
        let r = try await Providers.send(kind: kind, model: s.model, key: key ?? "", baseURL: s.baseURL, req: req)
        var text = r.text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let a = text.firstIndex(of: "{"), let z = text.lastIndex(of: "}"), a < z,
           let data = String(text[a...z]).data(using: .utf8),
           let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let st = obj["story"] as? String {
            text = st
        }
        text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw AudioError.message("AI trả lời rỗng. Thử lại, hoặc đổi model ở bước 2.") }
        return String(text.prefix(BookCast.maxStory))
    }

    struct ScanChar: Codable { let name: String; let gender: String; let aliases: [String] }
    struct ScanReply: Decodable { let characters: [ScanChar] }

    /// Gửi lần lượt từng phần, mỗi phần kèm danh sách đã có. progress(n): đã xong n phần.
    @MainActor
    static func scan(_ plan: ScanPlan, start: [ScanChar], story: String, progress: @MainActor (Int) -> Void) async throws -> [ScanChar] {
        let s = TranslateSettings.shared
        let kind = s.provider
        let key = KeyStore.shared.keys(for: kind).filter(\.enabled).compactMap { KeyStore.shared.secret(for: $0) }.first
        guard key != nil || kind == .openaiCompatible else {
            throw AudioError.message("Chưa có khóa API cho \(kind.title). Thêm khóa ở bước 2 (Dịch) trước.")
        }
        var list = start
        var ok = 0
        for (n, b) in plan.batches.enumerated() {
            let known = list.isEmpty ? "Chưa có nhân vật nào." :
                "Danh sách hiện có: " + list.map { "\($0.name) (\($0.gender); \($0.aliases.joined(separator: ", ")))" }.joined(separator: "; ")
            let req = ProviderRequest(systemPrompt: scanSystem, payload: story + known + "\n\n" + b,
                                      schema: kind == .openaiCompatible ? nil : scanSchema,
                                      maxOutputTokens: 4096)
            let r = try await Providers.send(kind: kind, model: s.model, key: key ?? "", baseURL: s.baseURL, req: req)
            var text = r.text.trimmingCharacters(in: .whitespacesAndNewlines)
            if let a = text.firstIndex(of: "{"), let z = text.lastIndex(of: "}"), a < z { text = String(text[a...z]) }
            if let data = text.data(using: .utf8), let reply = try? JSONDecoder().decode(ScanReply.self, from: data) {
                list = merge(list, reply.characters)
                ok += 1
            }
            progress(n + 1)
        }
        if ok == 0 && !plan.batches.isEmpty {
            throw AudioError.message("AI trả lời không đúng dạng. Thử lại, hoặc đổi model ở bước 2.")
        }
        return list
    }

    /// Gộp danh sách mới vào danh sách cũ theo tên hoặc cách gọi khác.
    static func merge(_ old: [ScanChar], _ new: [ScanChar]) -> [ScanChar] {
        var out = old
        for c in new {
            let name = c.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty, name.count <= 40 else { continue }
            let keys = Set(([name] + c.aliases).map { $0.lowercased() })
            if let k = out.firstIndex(where: { o in !keys.isDisjoint(with: Set(([o.name] + o.aliases).map { $0.lowercased() })) }) {
                let o = out[k]
                var al = o.aliases
                for a in [name] + c.aliases where a.lowercased() != o.name.lowercased() && !al.contains(where: { $0.lowercased() == a.lowercased() }) {
                    al.append(a)
                }
                let g = c.gender != "unknown" ? c.gender : o.gender
                out[k] = ScanChar(name: o.name, gender: g, aliases: Array(al.prefix(12)))
            } else {
                out.append(ScanChar(name: name, gender: c.gender, aliases: Array(c.aliases.filter { $0.count <= 40 }.prefix(12))))
            }
        }
        return out
    }

    /// Ghi danh sách nhân vật cả sách vào cast (giữ giọng và giới tính bạn đã chọn).
    static func applyScan(_ list: [ScanChar], sentences: [String], cast: inout BookCast) {
        for sc in list {
            let g = CastGender(rawValue: sc.gender) ?? .unknown
            var hit: Int? = cast.characters.firstIndex { $0.name.lowercased() == sc.name.lowercased() }
            if hit == nil {
                for a in [sc.name] + sc.aliases {
                    if let c = cast.find(a), let k = cast.characters.firstIndex(where: { $0.id == c.id }) { hit = k; break }
                }
            }
            if let k = hit {
                if g != .unknown, !cast.characters[k].genderSet { cast.characters[k].gender = g }
                var al = cast.characters[k].aliases ?? []
                for a in [sc.name] + sc.aliases where a.lowercased() != cast.characters[k].name.lowercased()
                    && !al.contains(where: { $0.lowercased() == a.lowercased() }) { al.append(a) }
                cast.characters[k].aliases = al
                cast.characters[k].fromScan = true
            } else {
                let first = sentences.firstIndex { $0.contains(sc.name) } ?? 0
                var c = CastCharacter(id: UUID().uuidString, name: sc.name, gender: g, firstSentence: first)
                c.aliases = sc.aliases
                c.fromScan = true
                cast.characters.append(c)
            }
        }
        // Gộp nhân vật máy đoán trùng với cách gọi khác của người AI tìm thấy.
        for k in cast.characters.indices.reversed() where cast.characters[k].fromScan != true {
            let n = cast.characters[k].name.lowercased()
            guard let t = cast.characters.first(where: { $0.fromScan == true && ($0.aliases ?? []).contains { $0.lowercased() == n } }) else { continue }
            let from = cast.characters[k].id
            for (i, segs) in cast.segments {
                var s = segs
                for j in s.indices where s[j].who == from { s[j].who = t.id }
                cast.segments[i] = s
            }
            cast.characters.remove(at: k)
        }
        cast.scanned = true
        cast.recount()
    }

    struct Line: Decodable { let id: Int; let speaker: String; let gender: String }
    struct Reply: Decodable { let lines: [Line] }

    /// Có khóa API cho nhà cung cấp đang chọn ở bước 2 không.
    @MainActor
    static var hasKey: Bool {
        let kind = TranslateSettings.shared.provider
        return kind == .openaiCompatible || !KeyStore.shared.keys(for: kind).filter(\.enabled).isEmpty
    }

    /// Gửi từng phần, trả về câu trả lời của AI (chưa ghi vào cast).
    @MainActor
    static func fetch(_ plan: Plan) async throws -> [(Batch, Reply)] {
        let s = TranslateSettings.shared
        let kind = s.provider
        let key = KeyStore.shared.keys(for: kind).filter(\.enabled).compactMap { KeyStore.shared.secret(for: $0) }.first
        guard key != nil || kind == .openaiCompatible else {
            throw AudioError.message("Chưa có khóa API cho \(kind.title). Thêm khóa ở bước 2 (Dịch) trước.")
        }
        var out: [(Batch, Reply)] = []
        for b in plan.batches {
            let req = ProviderRequest(systemPrompt: system, payload: b.payload,
                                      schema: kind == .openaiCompatible ? nil : schema,
                                      maxOutputTokens: max(1024, b.items.count * 40))
            let r = try await Providers.send(kind: kind, model: s.model, key: key ?? "", baseURL: s.baseURL, req: req)
            var text = r.text.trimmingCharacters(in: .whitespacesAndNewlines)
            if let a = text.firstIndex(of: "{"), let z = text.lastIndex(of: "}"), a < z { text = String(text[a...z]) }
            guard let data = text.data(using: .utf8), let reply = try? JSONDecoder().decode(Reply.self, from: data) else { continue }
            out.append((b, reply))
        }
        return out
    }

    /// Ghi câu trả lời của AI vào cast (trên bản cast mới nhất). Trả về số câu đã xác định.
    static func apply(_ results: [(Batch, Reply)], chapter: Int, cast: inout BookCast) -> Int {
        var done = 0
        for (b, reply) in results {
            let byID = Dictionary(b.items.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
            for l in reply.lines {
                guard let it = byID[l.id], var segs = cast.segments[it.sentence], segs.indices.contains(it.segment) else { continue }
                let g = CastGender(rawValue: l.gender) ?? .unknown
                let name = l.speaker.trimmingCharacters(in: .whitespacesAndNewlines)
                let low = name.lowercased()
                if ["tôi", "ta", "người kể chuyện", "narrator"].contains(low) {
                    segs[it.segment].who = nil; segs[it.segment].gender = nil
                } else if !name.isEmpty, name.count <= 40, !name.contains("\n"), let ch = cast.find(name),
                          let k = cast.characters.firstIndex(where: { $0.id == ch.id }) {
                    // AI biết giới tính: sửa giới tính máy đoán (giữ nếu bạn đã tự chọn).
                    if g != .unknown, !cast.characters[k].genderSet { cast.characters[k].gender = g }
                    segs[it.segment].who = ch.id
                    segs[it.segment].gender = nil
                } else if !name.isEmpty, name.count <= 40, !name.contains("\n") {
                    segs[it.segment].who = cast.addCharacter(name, gender: g, at: it.sentence)
                    segs[it.segment].gender = nil
                } else {
                    segs[it.segment].who = nil; segs[it.segment].gender = g == .unknown ? nil : g
                }
                segs[it.segment].sure = true
                cast.segments[it.sentence] = segs
                done += 1
            }
        }
        cast.aiChapters.insert(chapter)
        cast.recount()
        return done
    }
}

// MARK: - Đổi độ cao giọng (để một giọng nữ đọc được vai nam)

enum PitchShift {
    static func apply(_ pcm: [Float], semitones: Int) throws -> [Float] {
        guard semitones != 0, !pcm.isEmpty else { return pcm }
        let fmt = AudioTools.monoFormat
        let engine = AVAudioEngine()
        let player = AVAudioPlayerNode()
        let tp = AVAudioUnitTimePitch()
        tp.pitch = Float(semitones * 100)
        engine.attach(player)
        engine.attach(tp)
        engine.connect(player, to: tp, format: fmt)
        engine.connect(tp, to: engine.mainMixerNode, format: fmt)
        let chunk: AVAudioFrameCount = 4096
        try engine.enableManualRenderingMode(.offline, format: fmt, maximumFrameCount: chunk)
        try engine.start()
        defer { player.stop(); engine.stop() }
        let n = pcm.count
        guard let inBuf = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: AVAudioFrameCount(n)),
              let out = AVAudioPCMBuffer(pcmFormat: engine.manualRenderingFormat, frameCapacity: chunk) else { return pcm }
        inBuf.frameLength = AVAudioFrameCount(n)
        pcm.withUnsafeBufferPointer { inBuf.floatChannelData![0].update(from: $0.baseAddress!, count: n) }
        player.scheduleBuffer(inBuf, completionHandler: nil)
        player.play()
        let lag = Int(max(0, tp.latency + engine.mainMixerNode.latency) * fmt.sampleRate)
        let total = n + lag + Int(fmt.sampleRate * 0.05)
        var result: [Float] = []
        result.reserveCapacity(total)
        while result.count < total {
            let want = AVAudioFrameCount(min(Int(chunk), total - result.count))
            let st = try engine.renderOffline(want, to: out)
            guard st == .success, out.frameLength > 0 else { break }
            result.append(contentsOf: UnsafeBufferPointer(start: out.floatChannelData![0], count: Int(out.frameLength)))
        }
        guard result.count > lag else { return pcm }
        return Array(result.dropFirst(lag))
    }
}
