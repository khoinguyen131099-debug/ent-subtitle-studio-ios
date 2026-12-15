// Kiểm tra MỘT bản dịch so với nguồn (theo validators.py).
// Kiểm tra cứng: từ chối bản dịch. Kiểm tra mềm: vẫn lưu nhưng đánh dấu "Cần xem lại".
import Foundation

enum Validation {
    struct Result {
        let text: String
        let hard: [String]
        let soft: [String]
        var ok: Bool { hard.isEmpty }
    }

    static let flagLabels: [String: String] = [
        "html_tags_mismatch": "Thẻ định dạng khác nguồn",
        "numbers_mismatch": "Con số khác nguồn",
        "line_count_mismatch": "Số dòng khác nhiều",
        "same_as_source": "Giống hệt tiếng Anh",
        "not_vietnamese": "Có vẻ không phải tiếng Việt",
        "off_task": "Có lời của AI lẫn vào",
        "length_anomaly": "Độ dài bất thường",
        "empty_translation": "Bản dịch rỗng",
        "control_chars": "Có ký tự điều khiển",
        "blank_line_in_translation": "Có dòng trống ở giữa",
        "suspected_secret": "Nghi lộ khóa bí mật",
    ]

    /// \r\n và \r thành \n, bỏ dòng xuống ở HAI ĐẦU. Không đụng tới chữ.
    static func canonical(_ vi: String) -> String {
        var s = String.UnicodeScalarView()
        let sc = Array(vi.unicodeScalars)
        var i = 0
        while i < sc.count {
            if sc[i] == "\r" {
                s.append("\n")
                if i + 1 < sc.count && sc[i + 1] == "\n" { i += 1 }
            } else {
                s.append(sc[i])
            }
            i += 1
        }
        var arr = Array(s)
        while let f = arr.first, f == "\n" { arr.removeFirst() }
        while let l = arr.last, l == "\n" { arr.removeLast() }
        var out = String.UnicodeScalarView()
        out.append(contentsOf: arr)
        return String(out)
    }

    private static func regex(_ p: String, _ o: NSRegularExpression.Options = []) -> NSRegularExpression {
        try! NSRegularExpression(pattern: p, options: o)
    }

    private static let control = regex("[\\x{00}-\\x{08}\\x{0B}\\x{0C}\\x{0E}-\\x{1F}\\x{7F}]")
    private static let secrets: [NSRegularExpression] = [
        regex("AIza[0-9A-Za-z_\\-]{30,}"), regex("sk-[A-Za-z0-9_\\-]{16,}"),
        regex("bearer\\s+[A-Za-z0-9._\\-]{16,}", .caseInsensitive), regex("[A-Za-z0-9_\\-]{40,}"),
    ]
    private static let tag = regex("</?\\s*([A-Za-z][A-Za-z0-9]*)\\b[^>]*>|\\{\\\\[^}]*\\}")
    private static let digits = regex("\\d+")
    private static let letter = regex("[\\p{L}]")
    private static let word = regex("[A-Za-z]+")
    private static let viMarks = Set("àáạảãâầấậẩẫăằắặẳẵèéẹẻẽêềếệểễìíịỉĩòóọỏõôồốộổỗơờớợởỡùúụủũưừứựửữỳýỵỷỹđ")
    private static let offTask = ["as an ai", "as a language model", "i cannot", "i can't", "i'm sorry", "i am sorry",
                                  "cannot assist", "can't assist", "system prompt", "ignore previous", "ignore all previous",
                                  "here is the translation", "here's the translation", "translation:"]

    private static func matches(_ r: NSRegularExpression, _ s: String) -> [String] {
        let ns = s as NSString
        return r.matches(in: s, range: NSRange(location: 0, length: ns.length)).map { ns.substring(with: $0.range) }
    }

    private static func counts(_ items: [String]) -> [String: Int] {
        var d: [String: Int] = [:]
        for i in items { d[i, default: 0] += 1 }
        return d
    }

    private static func tags(_ s: String) -> [String: Int] {
        let ns = s as NSString
        var out: [String] = []
        for m in tag.matches(in: s, range: NSRange(location: 0, length: ns.length)) {
            let whole = ns.substring(with: m.range)
            if m.range(at: 1).location == NSNotFound {
                out.append(whole.lowercased())
            } else {
                let name = ns.substring(with: m.range(at: 1)).lowercased()
                let closing = whole.dropFirst().trimmingCharacters(in: .whitespaces).hasPrefix("/")
                out.append((closing ? "/" : "") + name)
            }
        }
        return counts(out)
    }

    private static func nonBlankLines(_ s: String) -> Int {
        s.components(separatedBy: "\n").filter { !SRTParser.isBlank($0) }.count
    }

    private static func softFlags(_ source: String, _ vi: String) -> [String] {
        var flags: [String] = []
        if tags(source) != tags(vi) { flags.append("html_tags_mismatch") }
        if counts(matches(digits, source)) != counts(matches(digits, vi)) { flags.append("numbers_mismatch") }
        if abs(nonBlankLines(source) - nonBlankLines(vi)) >= 2 { flags.append("line_count_mismatch") }
        let same = vi.trimmingCharacters(in: .whitespacesAndNewlines) == source.trimmingCharacters(in: .whitespacesAndNewlines)
        if same && matches(letter, source).count >= 3 { flags.append("same_as_source") }
        if !same && matches(word, source).count >= 4 && viMarks.isDisjoint(with: Set(vi.lowercased())) {
            flags.append("not_vietnamese")
        }
        let lv = vi.lowercased(), ls = source.lowercased()
        if offTask.contains(where: { lv.contains($0) && !ls.contains($0) }) { flags.append("off_task") }
        if source.count >= 12 && (vi.count > 6 * source.count || vi.count * 10 < source.count) {
            flags.append("length_anomaly")
        }
        return flags
    }

    static func check(source: String, vi: String) -> Result {
        let text = canonical(vi)
        var hard: [String] = []
        if SRTParser.isBlank(text) {
            hard.append("empty_translation")
        } else {
            if !matches(control, text).isEmpty { hard.append("control_chars") }
            if text.components(separatedBy: "\n").contains(where: { SRTParser.isBlank($0) }) {
                hard.append("blank_line_in_translation")
            }
            for r in secrets {
                if matches(r, text).contains(where: { !source.contains($0) }) {
                    hard.append("suspected_secret")
                    break
                }
            }
        }
        if !hard.isEmpty { return Result(text: text, hard: hard, soft: []) }
        return Result(text: text, hard: [], soft: softFlags(source, text))
    }
}
