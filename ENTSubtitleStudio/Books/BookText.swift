// Tab Sách: đọc tệp .txt / .epub / .html, chia câu và chia chương.
// Cách chia giống app "Đọc sách nói" (bản web): câu dài quá 220 ký tự được cắt ở dấu phẩy,
// chương nhận theo dòng "Chương / Hồi / Phần / Quyển / Tập / Chapter / Mục …", chương quá dài được chia nhỏ.
import Foundation
import Compression

/// Một câu đã chia, kèm dấu hết đoạn.
struct BookSentence {
    var text: String
    var paragraphEnd: Bool
}

/// Một phần lớn của sách (chương EPUB hoặc toàn bộ tệp chữ).
struct BookPart {
    var title: String?
    var text: String
}

enum BookText {
    // MARK: - Chia câu

    static func splitSentences(_ text: String, maxLen: Int = 220) -> [BookSentence] {
        var out: [BookSentence] = []
        let normalized = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        for raw in normalized.split(separator: "\n", omittingEmptySubsequences: true) {
            let para = raw.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
            guard !para.isEmpty, para.contains(where: { $0.isLetter || $0.isNumber }) else { continue }
            // Dòng tên chương ("Chương 1. Cây khế") giữ nguyên một câu để làm tên chương.
            if para.count < 120, RegexKit.firstGroups(chapterPattern, in: para, options: [.caseInsensitive]) != nil {
                out.append(BookSentence(text: para, paragraphEnd: true))
                continue
            }
            var pieces = RegexKit.all("[^.!?…]+(?:[.!?…]+[\"'”’)\\]]*|$)", in: para)
            if pieces.isEmpty { pieces = [para] }
            var sents: [String] = []
            for p in pieces {
                var s = p.trimmingCharacters(in: .whitespaces)
                if s.isEmpty { continue }
                if !sents.isEmpty && !s.contains(where: { $0.isLetter || $0.isNumber }) {
                    sents[sents.count - 1] += s
                    continue
                }
                while s.count > maxLen {
                    let cut = cutPoint(s, maxLen)
                    let head = String(s.prefix(cut)).trimmingCharacters(in: .whitespaces)
                    if !head.isEmpty { sents.append(head) }
                    s = String(s.dropFirst(cut)).trimmingCharacters(in: .whitespaces)
                }
                if !s.isEmpty { sents.append(s) }
            }
            for (i, s) in sents.enumerated() { out.append(BookSentence(text: s, paragraphEnd: i == sents.count - 1)) }
        }
        return out
    }

    /// Chỗ cắt câu dài: ưu tiên ", " "; " ": " trong khoảng cho phép, rồi tới khoảng trắng.
    private static func cutPoint(_ s: String, _ maxLen: Int) -> Int {
        let chars = Array(s)
        let limit = min(maxLen, chars.count - 1)
        var best = -1
        var i = limit - 1
        while i > 0 {
            if (chars[i] == "," || chars[i] == ";" || chars[i] == ":") && chars[i + 1] == " " { best = i; break }
            i -= 1
        }
        if best > Int(Double(maxLen) * 0.35) { return best + 1 }
        var j = limit
        while j > 0 { if chars[j] == " " { return j }; j -= 1 }
        return maxLen
    }

    // MARK: - Chia chương

    struct Built {
        var sentences: [BookSentence]
        var chapters: [BookChapter]
    }

    static let chapterPattern = "^\\s*(chương|hồi|phần|quyển|tập|chapter|mục)\\s+([0-9IVXLCivxlc]+|một|hai|ba|bốn|năm|sáu|bảy|tám|chín|mười)(?![\\p{L}\\p{N}])"

    static func build(_ parts: [BookPart]) -> Built {
        var items: [BookSentence] = []
        var chapters: [BookChapter] = []
        for part in parts {
            let s = splitSentences(part.text)
            if s.isEmpty { continue }
            if let t = part.title { chapters.append(BookChapter(title: t, start: items.count)) }
            items.append(contentsOf: s)
        }
        if chapters.isEmpty {
            let re = RegexKit.make(chapterPattern, [.caseInsensitive])
            for (i, s) in items.enumerated() where s.text.count < 120 {
                let ns = s.text as NSString
                if let re, re.firstMatch(in: s.text, range: NSRange(location: 0, length: ns.length)) != nil {
                    var t = s.text
                    while let last = t.last, last == "." || last == ":" { t.removeLast() }
                    chapters.append(BookChapter(title: t, start: i))
                }
            }
            if chapters.isEmpty || chapters[0].start > 0 {
                chapters.insert(BookChapter(title: chapters.isEmpty ? "Phần 1" : "Mở đầu", start: 0), at: 0)
            }
        }
        // Chương quá dài (trên 600 câu) chia thành từng phần 400 câu để trang nhẹ.
        var split: [BookChapter] = []
        for (k, c) in chapters.enumerated() {
            let end = k + 1 < chapters.count ? chapters[k + 1].start : items.count
            if end - c.start <= 600 { split.append(c); continue }
            var i = c.start, n = 1
            while i < end {
                split.append(BookChapter(title: n == 1 ? c.title : "\(c.title) (tiếp \(n))", start: i))
                i += 400; n += 1
            }
        }
        return Built(sentences: items, chapters: split)
    }

    // MARK: - Đọc tệp

    /// Đọc tệp chữ: UTF-16 có BOM, UTF-8, rồi bảng mã Windows tiếng Việt (1258) cho tệp cũ.
    static func decodeText(_ data: Data) -> String {
        let b = [UInt8](data.prefix(3))
        if b.count >= 2, b[0] == 0xFF, b[1] == 0xFE { return String(data: data, encoding: .utf16LittleEndian) ?? "" }
        if b.count >= 2, b[0] == 0xFE, b[1] == 0xFF { return String(data: data, encoding: .utf16BigEndian) ?? "" }
        if let s = String(data: data, encoding: .utf8) {
            return s.hasPrefix("\u{FEFF}") ? String(s.dropFirst()) : s
        }
        let cp1258 = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(
            CFStringEncoding(CFStringEncodings.windowsVietnamese.rawValue)))
        if let s = String(data: data, encoding: cp1258) { return s }
        return String(decoding: data, as: UTF8.self)
    }

    /// Đọc một tệp người dùng chọn thành tên sách và các phần.
    static func read(_ url: URL) throws -> (title: String, parts: [BookPart]) {
        let ok = url.startAccessingSecurityScopedResource()
        defer { if ok { url.stopAccessingSecurityScopedResource() } }
        let data = try Data(contentsOf: url)
        let ext = url.pathExtension.lowercased()
        let name = url.deletingPathExtension().lastPathComponent
        if ext == "epub" { return try readEpub(data, fallbackTitle: name) }
        var text = decodeText(data)
        if ext == "html" || ext == "htm" || ext == "xhtml" { text = htmlToText(text).text }
        return (name, [BookPart(title: nil, text: text)])
    }

    // MARK: - HTML

    static func htmlToText(_ html: String) -> (text: String, heading: String?) {
        var t = html
        t = RegexKit.replace("(?is)<(head|script|style|rt|rp)\\b.*?</\\1>", in: t) { _ in " " }
        t = RegexKit.replace("(?is)<sup\\b[^>]*class=\"[^\"]*footnote[^\"]*\"[^>]*>.*?</sup>", in: t) { _ in "" }
        var heading: String? = nil
        if let m = RegexKit.firstGroups("(?is)<h[1-3]\\b[^>]*>(.*?)</h[1-3]>", in: t), m.count > 1 {
            let h = decodeEntities(RegexKit.replace("(?s)<[^>]+>", in: m[1]) { _ in " " })
                .split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
            if !h.isEmpty { heading = h }
        }
        t = RegexKit.replace("(?i)</?(p|div|h[1-6]|li|blockquote|br|tr|section|article|dd|dt|pre|hr|figcaption)\\b[^>]*>", in: t) { _ in "\n" }
        t = RegexKit.replace("(?s)<[^>]+>", in: t) { _ in "" }
        t = decodeEntities(t)
        t = RegexKit.replace("[ \\t\\u00A0]+", in: t) { _ in " " }
        t = RegexKit.replace("\\n\\s*\\n+", in: t) { _ in "\n" }
        return (t, heading)
    }

    static func decodeEntities(_ s: String) -> String {
        guard s.contains("&") else { return s }
        let named = ["amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": " ",
                     "hellip": "…", "mdash": "—", "ndash": "–", "lsquo": "‘", "rsquo": "’",
                     "ldquo": "“", "rdquo": "”", "laquo": "«", "raquo": "»"]
        return RegexKit.replace("&(#x[0-9a-fA-F]+|#[0-9]+|[a-zA-Z]+);", in: s) { g in
            let k = g[1]
            if k.hasPrefix("#x") || k.hasPrefix("#X"), let v = UInt32(k.dropFirst(2), radix: 16), let u = Unicode.Scalar(v) { return String(Character(u)) }
            if k.hasPrefix("#"), let v = UInt32(k.dropFirst()), let u = Unicode.Scalar(v) { return String(Character(u)) }
            return named[k.lowercased()] ?? g[0]
        }
    }

    // MARK: - EPUB

    static func readEpub(_ data: Data, fallbackTitle: String) throws -> (title: String, parts: [BookPart]) {
        let zip = try ZipReader(data)
        let container = zip.text("META-INF/container.xml") ?? ""
        let opfPath = RegexKit.firstGroups("full-path=\"([^\"]+)\"", in: container)?[1]
            ?? zip.names.first(where: { $0.lowercased().hasSuffix(".opf") })
        guard let opfPath, let opf = zip.text(opfPath) else {
            throw AudioError.message("Tệp EPUB này thiếu mục lục (tệp .opf), không mở được.")
        }
        let dir = opfPath.contains("/") ? String(opfPath[...opfPath.lastIndex(of: "/")!]) : ""
        var title = fallbackTitle
        if let g = RegexKit.firstGroups("(?is)<dc:title\\b[^>]*>(.*?)</dc:title>", in: opf) {
            let t = decodeEntities(g[1]).trimmingCharacters(in: .whitespacesAndNewlines)
            if !t.isEmpty { title = t }
        }
        var hrefs: [String: String] = [:]
        for tag in RegexKit.all("(?is)<(?:opf:)?item\\b[^>]*>", in: opf) {
            if let id = attribute("id", in: tag), let href = attribute("href", in: tag) { hrefs[id] = href }
        }
        var parts: [BookPart] = []
        var n = 0
        for tag in RegexKit.all("(?is)<(?:opf:)?itemref\\b[^>]*>", in: opf) {
            guard let idref = attribute("idref", in: tag), let href = hrefs[idref] else { continue }
            let rel = String(href.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false).first ?? "")
            let path = resolve(dir + (rel.removingPercentEncoding ?? rel))
            guard let html = zip.text(path) else { continue }
            let r = htmlToText(html)
            if r.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { continue }
            n += 1
            parts.append(BookPart(title: String((r.heading ?? "Phần \(n)").prefix(100)), text: r.text))
        }
        if parts.isEmpty { throw AudioError.message("Không thấy chữ nào trong tệp EPUB này.") }
        return (title, parts)
    }

    private static func attribute(_ name: String, in tag: String) -> String? {
        guard let g = RegexKit.firstGroups("(?i)\\s\(name)\\s*=\\s*[\"']([^\"']*)[\"']", in: tag) else { return nil }
        return decodeEntities(g[1])
    }

    /// Bỏ các đoạn "thư-mục/../" trong đường dẫn.
    private static func resolve(_ path: String) -> String {
        var out: [Substring] = []
        for c in path.split(separator: "/", omittingEmptySubsequences: true) {
            if c == "." { continue }
            if c == "..", !out.isEmpty { out.removeLast(); continue }
            out.append(c)
        }
        return out.joined(separator: "/")
    }
}

// MARK: - Đọc tệp ZIP (EPUB là tệp ZIP)

/// Bộ đọc ZIP tối thiểu: thư mục trung tâm + nén deflate (thư viện Compression của Apple).
struct ZipReader {
    private struct Entry { let method: UInt16; let compressed: Int; let size: Int; let offset: Int }
    private let data: [UInt8]
    private var entries: [String: Entry] = [:]
    var names: [String] { Array(entries.keys) }

    init(_ d: Data) throws {
        data = [UInt8](d)
        func u16(_ o: Int) -> Int { Int(data[o]) | Int(data[o + 1]) << 8 }
        func u32(_ o: Int) -> Int { u16(o) | u16(o + 2) << 16 }
        let bad = AudioError.message("Tệp EPUB bị hỏng hoặc không phải EPUB.")
        guard data.count >= 22 else { throw bad }
        var eocd = -1
        var i = data.count - 22
        let stop = max(0, data.count - 65557)
        while i >= stop {
            if u32(i) == 0x06054b50 { eocd = i; break }
            i -= 1
        }
        guard eocd >= 0 else { throw bad }
        let count = u16(eocd + 10)
        var p = u32(eocd + 16)
        for _ in 0..<count {
            guard p + 46 <= data.count, u32(p) == 0x02014b50 else { throw bad }
            let method = UInt16(u16(p + 10))
            let csize = u32(p + 20), usize = u32(p + 24)
            let nl = u16(p + 28), xl = u16(p + 30), cl = u16(p + 32)
            let off = u32(p + 42)
            guard p + 46 + nl <= data.count else { throw bad }
            let name = String(decoding: data[(p + 46)..<(p + 46 + nl)], as: UTF8.self)
            entries[name] = Entry(method: method, compressed: csize, size: usize, offset: off)
            p += 46 + nl + xl + cl
        }
    }

    func bytes(_ name: String) -> [UInt8]? {
        guard let e = entries[name] ?? entries.first(where: { $0.key.lowercased() == name.lowercased() })?.value else { return nil }
        func u16(_ o: Int) -> Int { Int(data[o]) | Int(data[o + 1]) << 8 }
        guard e.offset + 30 <= data.count else { return nil }
        let start = e.offset + 30 + u16(e.offset + 26) + u16(e.offset + 28)
        guard start + e.compressed <= data.count else { return nil }
        let src = Array(data[start..<(start + e.compressed)])
        if e.method == 0 { return src }
        guard e.method == 8, e.size > 0 else { return e.size == 0 ? [] : nil }
        var dst = [UInt8](repeating: 0, count: e.size)
        let n = dst.withUnsafeMutableBufferPointer { d in
            src.withUnsafeBufferPointer { s in
                compression_decode_buffer(d.baseAddress!, e.size, s.baseAddress!, src.count, nil, COMPRESSION_ZLIB)
            }
        }
        return n > 0 ? Array(dst.prefix(n)) : nil
    }

    func text(_ name: String) -> String? {
        guard let b = bytes(name) else { return nil }
        return BookText.decodeText(Data(b))
    }
}

extension RegexKit {
    /// Tất cả đoạn khớp (cả chuỗi khớp).
    static func all(_ pattern: String, in text: String) -> [String] {
        guard let re = make(pattern) else { return [] }
        let ns = text as NSString
        return re.matches(in: text, range: NSRange(location: 0, length: ns.length)).map { ns.substring(with: $0.range) }
    }

    /// Các nhóm của chỗ khớp đầu tiên (nhóm 0 là cả chuỗi), nil nếu không khớp.
    static func firstGroups(_ pattern: String, in text: String, options: NSRegularExpression.Options = []) -> [String]? {
        guard let re = make(pattern, options) else { return nil }
        let ns = text as NSString
        guard let m = re.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)) else { return nil }
        return (0..<m.numberOfRanges).map { g in
            let r = m.range(at: g)
            return r.location == NSNotFound ? "" : ns.substring(with: r)
        }
    }
}
