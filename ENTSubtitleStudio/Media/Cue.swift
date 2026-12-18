// Phụ đề có thời gian và cách chia từ thành phụ đề dễ đọc (như media/segmenter.py của bản Windows).
import Foundation

/// Một từ có thời gian (từ nhận dạng giọng nói).
struct TimedWord: Hashable {
    var start: Double
    var end: Double
    var text: String
    /// Hết một câu theo bộ nhận dạng: phụ đề phải ngắt sau từ này.
    var breakAfter = false
}

/// Một phụ đề: thời gian tính bằng giây, chữ có thể gồm nhiều dòng.
struct Cue: Identifiable, Hashable {
    var id = UUID()
    var start: Double
    var end: Double
    var text: String
    /// Dòng thứ hai khi bật phụ đề hai thứ tiếng (thường là câu gốc tiếng Anh), vẽ nhỏ hơn phía trên.
    var second = ""
}

/// Giới hạn khi chia phụ đề (mặc định giống bản Windows).
struct SegmentLimits: Codable, Equatable {
    var maxChars = 42
    var maxLines = 2
    var maxDuration = 7.0
    var minDuration = 1.0
    var pauseSplit = 0.6
    var minGap = 0.04
}

enum Segmenter {
    static let sentenceEnds: [Character] = [".", "?", "!", "…"]

    /// Bỏ từ rỗng, gom khoảng trắng, giữ thời gian tăng dần.
    static func clean(_ words: [TimedWord]) -> [TimedWord] {
        var out: [TimedWord] = []
        var last = 0.0
        for w in words {
            let t = w.text.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
            if t.isEmpty { continue }
            let s = max(w.start, last)
            let e = max(w.end, s)
            out.append(TimedWord(start: s, end: e, text: t, breakAfter: w.breakAfter))
            last = s
        }
        return out
    }

    /// Ngắt thành tối đa maxLines dòng, mỗi dòng tối đa maxChars ký tự, các dòng càng đều càng tốt. nil nếu không vừa.
    static func wrap(_ tokens: [String], maxChars: Int, maxLines: Int) -> [String]? {
        let text = tokens.joined(separator: " ")
        if text.count <= maxChars { return [text] }
        if maxLines <= 1 || tokens.count < 2 { return nil }
        var bestScore = Int.max
        var best: [String]? = nil
        for i in 1..<tokens.count {
            let head = Array(tokens[0..<i])
            let tail = Array(tokens[i..<tokens.count])
            let a = head.joined(separator: " ")
            let b = tail.joined(separator: " ")
            if a.count > maxChars { break }
            var rest: [String]? = [b]
            if b.count > maxChars {
                rest = wrap(tail, maxChars: maxChars, maxLines: maxLines - 1)
            }
            guard let restLines = rest else { continue }
            let candidate = [a] + restLines
            let lengths = candidate.map { $0.count }
            let score = (lengths.max() ?? 0) - (lengths.min() ?? 0)
            if score < bestScore {
                bestScore = score
                best = candidate
            }
        }
        return best
    }

    /// Từ dài hơn một dòng (địa chỉ web, chuỗi lạ): cắt cứng, chia đều thời gian.
    static func splitLongToken(_ w: TimedWord, maxChars: Int) -> [TimedWord] {
        let chars = Array(w.text)
        var parts: [String] = []
        var i = 0
        while i < chars.count {
            let j = min(chars.count, i + maxChars)
            parts.append(String(chars[i..<j]))
            i = j
        }
        if parts.isEmpty { return [w] }
        let step = (w.end - w.start) / Double(parts.count)
        var out: [TimedWord] = []
        for (k, p) in parts.enumerated() {
            out.append(TimedWord(start: w.start + Double(k) * step, end: w.start + Double(k + 1) * step, text: p,
                                 breakAfter: w.breakAfter && k == parts.count - 1))
        }
        return out
    }

    static func cues(from words: [TimedWord], limits: SegmentLimits = SegmentLimits()) -> [Cue] {
        var ws: [TimedWord] = []
        for w in clean(words) {
            if w.text.count > limits.maxChars {
                ws.append(contentsOf: splitLongToken(w, maxChars: limits.maxChars))
            } else {
                ws.append(w)
            }
        }
        var groups: [[TimedWord]] = []
        var cur: [TimedWord] = []
        for w in ws {
            if let first = cur.first, let last = cur.last {
                let pause = w.start - last.end
                let tooLong = w.end - first.start > limits.maxDuration
                let endsSentence = last.breakAfter || (last.text.last.map { sentenceEnds.contains($0) } ?? false)
                let fits = wrap(cur.map { $0.text } + [w.text], maxChars: limits.maxChars, maxLines: limits.maxLines) != nil
                if pause >= limits.pauseSplit || tooLong || endsSentence || !fits {
                    groups.append(cur)
                    cur = []
                }
            }
            cur.append(w)
        }
        if !cur.isEmpty { groups.append(cur) }

        var cues: [Cue] = []
        for (i, g) in groups.enumerated() {
            guard let first = g.first, let last = g.last else { continue }
            var start = first.start
            if let prev = cues.last, start < prev.end + limits.minGap {
                start = prev.end + limits.minGap
            }
            var end = max(last.end, start)
            if end - start < limits.minDuration {
                end = start + limits.minDuration
                if i + 1 < groups.count, let nextFirst = groups[i + 1].first {
                    let next = nextFirst.start - limits.minGap
                    end = max(min(end, next), max(last.end, start))
                }
            }
            let tokens = g.map { $0.text }
            let lines = wrap(tokens, maxChars: limits.maxChars, maxLines: limits.maxLines) ?? [tokens.joined(separator: " ")]
            cues.append(Cue(start: round3(start), end: round3(end), text: lines.joined(separator: "\n")))
        }
        return cues
    }

    static func round3(_ x: Double) -> Double { (x * 1000).rounded() / 1000 }
}

enum SRTText {
    /// 3725.5 -> "01:02:05,500"
    static func timestamp(_ seconds: Double) -> String {
        var ms = max(0, Int((seconds * 1000).rounded()))
        let h = ms / 3_600_000
        ms %= 3_600_000
        let m = ms / 60_000
        ms %= 60_000
        let s = ms / 1000
        ms %= 1000
        return String(format: "%02d:%02d:%02d,%03d", h, m, s, ms)
    }

    static func make(_ cues: [Cue]) -> String {
        var blocks: [String] = []
        for (i, c) in cues.enumerated() {
            blocks.append("\(i + 1)\n\(timestamp(c.start)) --> \(timestamp(c.end))\n\(c.text)\n")
        }
        return blocks.joined(separator: "\n")
    }

    static func data(_ cues: [Cue]) -> Data { Data(make(cues).utf8) }
}

/// Hàm tiện cho biểu thức chính quy (NSRegularExpression) dùng ở nhiều nơi.
enum RegexKit {
    static func make(_ pattern: String, _ options: NSRegularExpression.Options = []) -> NSRegularExpression? {
        try? NSRegularExpression(pattern: pattern, options: options)
    }

    /// Thay từng chỗ khớp bằng kết quả của `transform` (nhận các nhóm; nhóm không khớp là chuỗi rỗng).
    static func replace(_ pattern: String, in text: String, options: NSRegularExpression.Options = [],
                        _ transform: ([String]) -> String) -> String {
        guard let re = make(pattern, options) else { return text }
        let ns = text as NSString
        let matches = re.matches(in: text, range: NSRange(location: 0, length: ns.length))
        if matches.isEmpty { return text }
        var out = ""
        var cursor = 0
        for m in matches {
            out += ns.substring(with: NSRange(location: cursor, length: m.range.location - cursor))
            var groups: [String] = []
            for g in 0..<m.numberOfRanges {
                let r = m.range(at: g)
                groups.append(r.location == NSNotFound ? "" : ns.substring(with: r))
            }
            out += transform(groups)
            cursor = m.range.location + m.range.length
        }
        out += ns.substring(from: cursor)
        return out
    }

    static func matches(_ pattern: String, _ text: String) -> Bool {
        guard let re = make(pattern) else { return false }
        return re.firstMatch(in: text, range: NSRange(location: 0, length: (text as NSString).length)) != nil
    }

    static func escape(_ s: String) -> String { NSRegularExpression.escapedPattern(for: s) }
}
