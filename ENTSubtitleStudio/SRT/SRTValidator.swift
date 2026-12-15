// Kiểm tra lỗi phụ đề (theo validator.py). Chỉ báo lỗi, không sửa và không xóa phụ đề nào.
import Foundation

enum SRTValidator {
    static let validatorCodes: Set<String> = [
        "bad_id", "duplicate_id", "non_sequential_id", "bad_timestamp", "nonstandard_timestamp",
        "end_before_start", "zero_duration", "overlap", "empty_text", "translated_blank_line",
    ]

    private static let ts = try! NSRegularExpression(pattern: "^(\\d{2,}):([0-5]\\d):([0-5]\\d)([,.])(\\d{3})$")

    /// (mili-giây, dùng dấu chấm) hoặc nil nếu sai định dạng HH:MM:SS,mmm.
    static func parseTimestamp(_ value: String) -> (ms: Int, dot: Bool)? {
        let ns = value as NSString
        guard let m = ts.firstMatch(in: value, options: [], range: NSRange(location: 0, length: ns.length)) else { return nil }
        func g(_ i: Int) -> String { ns.substring(with: m.range(at: i)) }
        guard let h = Int(g(1)), let mi = Int(g(2)), let s = Int(g(3)), let ms = Int(g(5)) else { return nil }
        return (((h * 60 + mi) * 60 + s) * 1000 + ms, g(4) == ".")
    }

    static func formatTimestamp(_ ms: Int) -> String {
        let h = ms / 3_600_000, m = (ms / 60_000) % 60, s = (ms / 1000) % 60, r = ms % 1000
        return String(format: "%02d:%02d:%02d,%03d", h, m, s, r)
    }

    static func findIssues(_ doc: SubtitleDocument) -> [Issue] {
        var found: [Issue] = []
        func add(_ code: String, _ e: SubtitleEntry, _ params: [String: String] = [:]) {
            found.append(Issue(code: code, position: e.position, originalID: e.displayID, line: e.sourceLine, params: params))
        }
        var firstSeen: [String: Int] = [:]
        var prevID: Int? = nil
        var prevEnd: Int? = nil
        var prevPos = 0

        for e in doc.entries {
            if e.parseError { continue }
            let rid = e.displayID
            if !e.originalID.isEmpty {
                if !SRTParser.isDigits(rid) {
                    add("bad_id", e, ["value": String(rid.prefix(40))])
                } else if let first = firstSeen[rid] {
                    add("duplicate_id", e, ["first": String(first)])
                } else {
                    firstSeen[rid] = e.position
                    let value = Int(rid) ?? 0
                    if let p = prevID, value != p + 1 { add("non_sequential_id", e, ["previous": String(p)]) }
                    prevID = value
                }
            }
            let s = parseTimestamp(e.startTimestamp)
            let t = parseTimestamp(e.endTimestamp)
            if s == nil { add("bad_timestamp", e, ["value": String(e.startTimestamp.prefix(40)), "which": "start"]) }
            if t == nil { add("bad_timestamp", e, ["value": String(e.endTimestamp.prefix(40)), "which": "end"]) }
            if let s = s, s.dot { add("nonstandard_timestamp", e, ["value": e.startTimestamp]) }
            if let t = t, t.dot { add("nonstandard_timestamp", e, ["value": e.endTimestamp]) }
            if let s = s, let t = t {
                if t.ms < s.ms {
                    add("end_before_start", e, ["start": e.startTimestamp, "end": e.endTimestamp])
                } else if t.ms == s.ms {
                    add("zero_duration", e, ["start": e.startTimestamp])
                }
                if let pe = prevEnd, s.ms < pe { add("overlap", e, ["previous": String(prevPos)]) }
                prevEnd = t.ms
                prevPos = e.position
            }
            if SRTParser.isBlank(e.originalText) { add("empty_text", e) }
            let tt = Validation.canonical(e.translatedText)
            if !SRTParser.isBlank(tt) && tt.components(separatedBy: "\n").contains(where: { SRTParser.isBlank($0) }) {
                add("translated_blank_line", e)
            }
        }
        return found
    }

    /// Chạy lại toàn bộ kiểm tra nội dung và cập nhật doc.issues.
    @discardableResult
    static func validate(_ doc: inout SubtitleDocument) -> [Issue] {
        doc.issues.removeAll { validatorCodes.contains($0.code) }
        let found = findIssues(doc)
        doc.issues.append(contentsOf: found)
        return found
    }
}
