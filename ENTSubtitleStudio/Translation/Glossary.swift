// Thuật ngữ (glossary) theo chủ đề, giống glossary.py: mỗi chủ đề một tệp JSON {"format", "name", "terms": [{en, vi, note}]}.
// Tệp đi kèm app được chép sang thư mục Tài liệu lần đầu chạy để người dùng sửa được.
import Foundation

struct GlossaryTerm: Codable, Identifiable, Hashable {
    var id = UUID()
    var en: String
    var vi: String
    var note: String = ""

    enum CodingKeys: String, CodingKey { case en, vi, note }

    init(en: String, vi: String, note: String = "") {
        self.en = en
        self.vi = vi
        self.note = note
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        en = try c.decode(String.self, forKey: .en)
        vi = try c.decode(String.self, forKey: .vi)
        note = (try? c.decode(String.self, forKey: .note)) ?? ""
    }
}

struct GlossaryTopic: Codable {
    var format: Int = 1
    var name: String
    var status: String? = "approved"
    var terms: [GlossaryTerm]

    /// Cặp (en, vi) hợp lệ, bỏ trùng theo tiếng Anh (không phân biệt hoa thường).
    var pairs: [(String, String)] {
        var seen = Set<String>()
        var out: [(String, String)] = []
        for t in terms {
            let en = t.en.trimmingCharacters(in: .whitespacesAndNewlines)
            let vi = t.vi.trimmingCharacters(in: .whitespacesAndNewlines)
            if en.isEmpty || vi.isEmpty { continue }
            let key = en.lowercased().split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
            if seen.insert(key).inserted { out.append((en, vi)) }
        }
        return out
    }
}

enum GlossaryStore {
    static let noneKey = ""

    static var directory: URL {
        let dir = AppPaths.documents.appendingPathComponent("Thuat ngu", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    /// Lần đầu chạy: chép các chủ đề đi kèm app (Mũi xoang, Tai) sang thư mục người dùng.
    static func installBundled() {
        let fm = FileManager.default
        for name in ["mui-xoang", "tai"] {
            let target = directory.appendingPathComponent("\(name).json")
            if fm.fileExists(atPath: target.path) { continue }
            if let src = Bundle.main.url(forResource: name, withExtension: "json") {
                try? fm.copyItem(at: src, to: target)
            }
        }
    }

    /// [(khóa, tên hiển thị)] sắp theo tên.
    static func topics() -> [(String, String)] {
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        var out: [(String, String)] = []
        for f in files where f.pathExtension.lowercased() == "json" {
            let key = f.deletingPathExtension().lastPathComponent
            if let t = load(key) { out.append((key, t.name)) }
        }
        return out.sorted { $0.1.localizedCaseInsensitiveCompare($1.1) == .orderedAscending }
    }

    static func load(_ key: String) -> GlossaryTopic? {
        guard !key.isEmpty else { return nil }
        let url = directory.appendingPathComponent("\(key).json")
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(GlossaryTopic.self, from: data)
    }

    static func save(_ key: String, _ topic: GlossaryTopic) throws {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .withoutEscapingSlashes]
        let data = try enc.encode(topic)
        try data.write(to: directory.appendingPathComponent("\(key).json"), options: .atomic)
    }

    static func delete(_ key: String) {
        try? FileManager.default.removeItem(at: directory.appendingPathComponent("\(key).json"))
    }

    /// Tạo chủ đề mới, trả về khóa.
    static func newTopic(name: String) throws -> String {
        var base = name.lowercased().folding(options: .diacriticInsensitive, locale: Locale(identifier: "vi_VN"))
            .replacingOccurrences(of: "đ", with: "d")
        base = String(base.map { $0.isLetter || $0.isNumber || $0 == "-" ? $0 : "_" }.prefix(60))
        if base.isEmpty { base = "chu_de" }
        var key = base
        var n = 2
        while FileManager.default.fileExists(atPath: directory.appendingPathComponent("\(key).json").path) {
            key = "\(base)_\(n)"
            n += 1
        }
        try save(key, GlossaryTopic(name: name, terms: []))
        return key
    }

    // MARK: chọn thuật ngữ có trong đoạn văn (như select_terms)

    private static func pattern(_ en: String) -> NSRegularExpression? {
        let words = en.trimmingCharacters(in: .whitespacesAndNewlines)
            .components(separatedBy: CharacterSet(charactersIn: " \t\n-")).filter { !$0.isEmpty }
        guard !words.isEmpty else { return nil }
        let body = words.map { NSRegularExpression.escapedPattern(for: $0) }.joined(separator: "[\\s\\-]*")
        return try? NSRegularExpression(pattern: "(?<![\\w])" + body + "(?:s|es|e)?(?![\\w])", options: [.caseInsensitive])
    }

    static func selectTerms(_ topic: GlossaryTopic?, texts: [String]) -> [(String, String)] {
        guard let topic = topic else { return [] }
        let joined = texts.joined(separator: "\n")
        let ns = joined as NSString
        let range = NSRange(location: 0, length: ns.length)
        return topic.pairs.filter { pair in
            guard let r = pattern(pair.0) else { return false }
            return r.firstMatch(in: joined, options: [], range: range) != nil
        }
    }
}

enum AppPaths {
    static var documents: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }

    static var support: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("ENT Subtitle Studio", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }
}
