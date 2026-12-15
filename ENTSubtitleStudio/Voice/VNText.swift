// Chuẩn hóa chữ tiếng Việt trước khi đọc (viết lại theo media/vn_text.py của bản Windows).
// Thứ tự: bỏ từ đệm -> thay cách đọc (khớp nguyên từ, cụm dài trước) -> ngày, giờ, phân số… -> số, đơn vị -> gạch nối.
import Foundation

struct TTSRules: Codable, Equatable {
    var filterWords: [String] = []
    var pronunciation: [String: String] = [:]
    var units: [String: String]? = nil
    var disabled: [String] = []

    enum CodingKeys: String, CodingKey {
        case filterWords = "filter_words", pronunciation, units, disabled
    }

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        filterWords = (try? c.decode([String].self, forKey: .filterWords)) ?? []
        pronunciation = (try? c.decode([String: String].self, forKey: .pronunciation)) ?? [:]
        units = try? c.decode([String: String].self, forKey: .units)
        disabled = (try? c.decode([String].self, forKey: .disabled)) ?? []
    }
}

enum VNText {
    static let forms: [(String, String)] = [
        ("time", "Giờ: 9:30 → chín giờ ba mươi phút"),
        ("date", "Ngày tháng: ngày 14/3 → mười bốn tháng ba"),
        ("fraction", "Phân số: 3/4 → ba phần tư"),
        ("range", "Khoảng: 2-3 → hai đến ba"),
        ("ordinal", "Thứ tự: thứ 1 → thứ nhất"),
        ("roman", "Số La Mã sau giai đoạn / loại / type / độ…: II → hai"),
    ]

    static let defaultUnits: [String: String] = [
        "mg": "mi li gam", "ml": "mi li lít", "mm": "mi li mét", "cm": "xen ti mét", "kg": "ki lô gam",
        "µg": "mic rô gam", "μg": "mic rô gam", "mcg": "mic rô gam", "dB": "đề xi ben", "Hz": "héc", "kHz": "ki lô héc",
        "mmHg": "mi li mét thủy ngân", "ms": "mi li giây", "µm": "mic rô mét", "μm": "mic rô mét",
        "°C": "độ xê", "g": "gam", "m": "mét",
    ]

    private static let digits = ["không", "một", "hai", "ba", "bốn", "năm", "sáu", "bảy", "tám", "chín"]
    private static let roman: [String: Int] = ["I": 1, "II": 2, "III": 3, "IV": 4, "V": 5, "VI": 6, "VII": 7,
                                               "VIII": 8, "IX": 9, "X": 10]
    private static let romanAfter = "giai đoạn|loại|type|độ|bậc|thể|chương|cấp"
    static let letter = "[^\\W\\d_]"

    // MARK: quy tắc lưu trên máy

    static var userRulesURL: URL { AppPaths.support.appendingPathComponent("tts_rules.json") }

    static func bundled(_ name: String) -> [String: Any] {
        guard let url = Bundle.main.url(forResource: name, withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [:] }
        return obj
    }

    /// Quy tắc của người dùng nếu đã sửa, ngược lại quy tắc đi kèm app.
    static func loadRules() -> TTSRules {
        if let data = try? Data(contentsOf: userRulesURL), let r = try? JSONDecoder().decode(TTSRules.self, from: data) {
            return r
        }
        if let url = Bundle.main.url(forResource: "vi_rules", withExtension: "json"),
           let data = try? Data(contentsOf: url), let r = try? JSONDecoder().decode(TTSRules.self, from: data) {
            return r
        }
        return TTSRules()
    }

    static func saveRules(_ rules: TTSRules) throws {
        var doc: [String: Any] = ["format": 1, "filter_words": rules.filterWords, "pronunciation": rules.pronunciation,
                                  "disabled": rules.disabled]
        if let u = rules.units { doc["units"] = u }
        let data = try JSONSerialization.data(withJSONObject: doc, options: [.prettyPrinted, .sortedKeys])
        try FileManager.default.createDirectory(at: AppPaths.support, withIntermediateDirectories: true)
        try data.write(to: userRulesURL, options: .atomic)
    }

    /// Bộ từ y khoa mẫu; mỗi từ thêm bản viết hoa chữ đầu (đầu câu) nếu chưa có.
    static func medicalPack() -> [String: String] {
        let pron = bundled("vi_medical")["pronunciation"] as? [String: String] ?? [:]
        var out: [String: String] = [:]
        for (k, v) in pron {
            let key = k.trimmingCharacters(in: .whitespaces)
            if key.isEmpty { continue }
            out[key] = v.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        }
        for (k, v) in out {
            if let first = k.first, first.isLowercase {
                let cap = first.uppercased() + k.dropFirst()
                if out[cap] == nil { out[cap] = v }
            }
        }
        return out
    }

    // MARK: đọc số

    private static func readTriple(_ n: Int, full: Bool) -> [String] {
        let tr = n / 100, rest = n % 100
        let ch = rest / 10, dv = rest % 10
        var out: [String] = []
        if full || tr > 0 { out += [digits[tr], "trăm"] }
        if ch == 0 {
            if dv > 0 && (full || tr > 0) { out.append("lẻ") }
        } else if ch == 1 {
            out.append("mười")
        } else {
            out += [digits[ch], "mươi"]
        }
        if dv > 0 {
            if dv == 1 && ch >= 2 { out.append("mốt") }
            else if dv == 5 && ch >= 1 { out.append("lăm") }
            else if dv == 4 && ch >= 2 { out.append("tư") }
            else { out.append(digits[dv]) }
        }
        return out
    }

    static func readInt(_ value: Int) -> String {
        if value < 0 { return "âm " + readInt(-value) }
        if value == 0 { return "không" }
        if value >= 1_000_000_000_000 { return String(value).compactMap { $0.wholeNumberValue }.map { digits[$0] }.joined(separator: " ") }
        var n = value
        var groups: [Int] = []
        while n > 0 { groups.append(n % 1000); n /= 1000 }
        let names = ["", "nghìn", "triệu", "tỷ"]
        var out: [String] = []
        for i in stride(from: groups.count - 1, through: 0, by: -1) where groups[i] > 0 {
            out += readTriple(groups[i], full: !out.isEmpty)
            if !names[i].isEmpty { out.append(names[i]) }
        }
        return out.joined(separator: " ")
    }

    /// Số dài quá Int: đọc từng chữ số.
    private static func readDigits(_ s: String) -> String {
        if let v = Int(s), s.count <= 15 { return readInt(v) }
        return s.compactMap { $0.wholeNumberValue }.map { digits[$0] }.joined(separator: " ")
    }

    static func readNumber(_ token: String) -> String {
        if RegexKit.matches("^\\d{1,3}(\\.\\d{3})+$", token) {
            return readDigits(token.replacingOccurrences(of: ".", with: ""))
        }
        if RegexKit.matches("^\\d+[.,]\\d+$", token) {
            let parts = token.split(whereSeparator: { $0 == "." || $0 == "," }).map(String.init)
            let frac = parts[1]
            let fracRead = frac.hasPrefix("0") ? frac.compactMap { $0.wholeNumberValue }.map { digits[$0] }.joined(separator: " ")
                                               : readDigits(frac)
            return "\(readDigits(parts[0])) phẩy \(fracRead)"
        }
        if token.allSatisfy({ $0.isASCII && $0.isNumber }) { return readDigits(token) }
        let parts = token.split(whereSeparator: { $0 == "." || $0 == "," }).map(String.init).filter { !$0.isEmpty }
        let sep = token.contains(",") ? ", " : " chấm "
        return parts.map { readNumber($0) }.joined(separator: sep)
    }

    private static func month(_ m: Int) -> String { m == 4 ? "tư" : readInt(m) }

    // MARK: cách đọc dạng chữ

    private static func spokenForms(_ input: String, off: [String]) -> String {
        var t = input
        if !off.contains("time") {
            t = RegexKit.replace("(?<![\\d/])(\\d{1,2}):(\\d{2})(?::(\\d{2}))?(?![\\d:])", in: t) { g in
                guard let h = Int(g[1]), let mi = Int(g[2]), h <= 23, mi <= 59 else { return g[0] }
                var s = "\(readInt(h)) giờ"
                if mi > 0 { s += " \(readInt(mi)) phút" }
                if let sec = Int(g[3]) { s += " \(readInt(sec)) giây" }
                return s
            }
        }
        if !off.contains("date") {
            let date: ([String]) -> String = { g in
                guard let day = Int(g[2]), let mon = Int(g[3]), (1...31).contains(day), (1...12).contains(mon) else { return g[0] }
                var s = "\(g[1])\(readInt(day)) tháng \(month(mon))"
                if !g[4].isEmpty, let y = Int(g[4]) { s += " năm \(readInt(y + (g[4].count == 2 ? 2000 : 0)))" }
                return s
            }
            t = RegexKit.replace("(?<!\\w)([Nn]gày\\s+)(\\d{1,2})/(\\d{1,2})(?:/(\\d{2,4}))?(?![\\d/])", in: t, date)
            t = RegexKit.replace("(?<![\\d/])()(\\d{1,2})/(\\d{1,2})/(\\d{2,4})(?![\\d/])", in: t, date)
        }
        if !off.contains("fraction") {
            t = RegexKit.replace("(?<![\\d/.,])(\\d{1,3})/(\\d{1,3})(?![\\d/])", in: t) { g in
                guard let a = Int(g[1]), let b = Int(g[2]), b != 0 else { return g[0] }
                return "\(readInt(a)) phần \(b == 4 ? "tư" : readInt(b))"
            }
        }
        if !off.contains("range") {
            t = RegexKit.replace("(?<![\\d\\-–])(\\d+(?:[.,]\\d+)?)\\s*[-–]\\s*(?=\\d+(?:[.,]\\d+)?(?![\\d\\-–]))", in: t) { g in
                "\(g[1]) đến "
            }
        }
        if !off.contains("ordinal") {
            t = RegexKit.replace("(?<!\\w)([Tt]hứ)\\s+(\\d{1,2})(?!\\d)", in: t) { g in
                guard let n = Int(g[2]) else { return g[0] }
                let word = n == 1 ? "nhất" : (n == 4 ? "tư" : readInt(n))
                return "\(g[1]) \(word)"
            }
        }
        if !off.contains("roman") {
            t = RegexKit.replace("(?<!\\w)((?i:\(romanAfter)))\\s+(I{1,3}|IV|VI{0,3}|IX|X)(?!\\w)", in: t) { g in
                guard let n = roman[g[2]] else { return g[0] }
                return "\(g[1]) \(readInt(n))"
            }
        }
        return t
    }

    private static func replaceWords(_ text: String, _ mapping: [String: String]) -> String {
        var t = text
        for k in mapping.keys.sorted(by: { $0.count > $1.count }) {
            guard let v = mapping[k] else { continue }
            t = RegexKit.replace("(?<!\\w)\(RegexKit.escape(k))(?!\\w)", in: t) { _ in v }
        }
        return t
    }

    static func dropFillers(_ text: String, _ words: [String]) -> String {
        let clean = words.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        if clean.isEmpty { return text }
        let alt = clean.sorted { $0.count > $1.count }.map { RegexKit.escape($0) }.joined(separator: "|")
        let pattern = "(?<!\\w)(?:\(alt))(?!\\w)(?:\\s*,)?"
        guard RegexKit.make(pattern, .caseInsensitive)?.firstMatch(in: text, range: NSRange(location: 0, length: (text as NSString).length)) != nil else {
            return text
        }
        var t = RegexKit.replace(pattern, in: text, options: .caseInsensitive) { _ in " " }
        t = RegexKit.replace(",(?=\\s*[,.?!;:…])", in: t) { _ in "" }
        t = RegexKit.replace("^[\\s,.?!;:…]+", in: t) { _ in "" }
        return t.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }

    static func normalize(_ text: String, _ rules: TTSRules) -> String {
        var t = text.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        t = dropFillers(t, rules.filterWords)
        t = replaceWords(t, rules.pronunciation)
        t = spokenForms(t, off: rules.disabled)
        t = RegexKit.replace("(\\d+(?:[.,]\\d+)*)\\s*%", in: t) { g in readNumber(g[1]) + " phần trăm" }
        let units = rules.units ?? defaultUnits
        if !units.isEmpty {
            let alt = units.keys.sorted { $0.count > $1.count }.map { RegexKit.escape($0) }.joined(separator: "|")
            t = RegexKit.replace("(\\d+(?:[.,]\\d+)*)\\s*(\(alt))(?!\\w)", in: t) { g in
                "\(readNumber(g[1])) \(units[g[2]] ?? g[2])"
            }
        }
        t = RegexKit.replace("\\d+(?:[.,]\\d+)*", in: t) { g in readNumber(g[0]) }
        t = RegexKit.replace("(?<=\(letter))-(?=\(letter))", in: t) { _ in " " }
        t = RegexKit.replace("\\s+([,.?!;:])", in: t) { g in g[1] }
        t = t.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        return t.trimmingCharacters(in: CharacterSet(charactersIn: " ,"))
    }
}
