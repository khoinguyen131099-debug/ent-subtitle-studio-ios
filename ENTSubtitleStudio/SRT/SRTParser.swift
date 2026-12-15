// Đọc file SRT (theo parser.py của bản Windows).
// Parser KHÔNG sửa, KHÔNG bỏ sót dữ liệu. Bố cục gốc được lưu để xuất lại đúng từng byte.
// Lưu ý Swift: "\r\n" là MỘT Character, nên mọi thao tác tách dòng đều làm trên unicodeScalars.
import Foundation

enum SRTParser {
    /// Bảng mã người dùng có thể chọn lại khi chữ hiển thị sai.
    static let selectableEncodings: [TextCodec] = [.utf8, .cp1258, .cp1252, .latin1]

    struct Decoded {
        let text: String
        let name: String
        let guessed: Bool
        let codec: TextCodec
        let bom: [UInt8]
    }

    // Byte "dấu tổ hợp" của cp1258 (huyền, sắc, hỏi, ngã, nặng)
    private static let viMarkBytes: Set<UInt8> = [0xcc, 0xec, 0xd2, 0xde, 0xf2]

    static func looksVietnameseCP1258(_ data: [UInt8]) -> Bool {
        var letters = 0, marks = 0, dSigns = 0
        var prevLetter = false
        func ascii(_ x: UInt8) -> Bool { (65...90).contains(x) || (97...122).contains(x) }
        func letterish(_ x: UInt8) -> Bool { ascii(x) || (x >= 0xC0 && !viMarkBytes.contains(x)) }
        let n = data.count
        for (i, b) in data.enumerated() {
            if ascii(b) { letters += 1 }
            if viMarkBytes.contains(b) {
                if prevLetter { marks += 1 }
            } else if (b == 0xF0 || b == 0xD0) && (prevLetter || (i + 1 < n && letterish(data[i + 1]))) {
                dSigns += 1
            }
            prevLetter = letterish(b)
        }
        if letters == 0 { return false }
        return dSigns >= 1 || (marks >= 1 && Double(marks) / Double(letters) >= 0.10)
    }

    enum DecodeError: Error { case failed(String) }

    static func decodeRaw(_ data: [UInt8], forced: TextCodec? = nil) throws -> Decoded {
        if let forced = forced {
            if forced == .utf8 {
                if data.starts(with: [0xEF, 0xBB, 0xBF]), let t = TextCodec.decodeUTF8(Array(data.dropFirst(3))) {
                    return Decoded(text: t, name: "utf-8-sig", guessed: false, codec: .utf8, bom: [0xEF, 0xBB, 0xBF])
                }
                guard let t = TextCodec.decodeUTF8(data) else { throw DecodeError.failed("utf-8") }
                return Decoded(text: t, name: "utf-8", guessed: false, codec: .utf8, bom: [])
            }
            guard let t = forced.decode(data) else { throw DecodeError.failed(forced.rawValue) }
            return Decoded(text: t, name: forced.rawValue, guessed: false, codec: forced, bom: [])
        }
        if data.starts(with: [0xEF, 0xBB, 0xBF]) {
            if let t = TextCodec.decodeUTF8(Array(data.dropFirst(3))) {
                return Decoded(text: t, name: "utf-8-sig", guessed: false, codec: .utf8, bom: [0xEF, 0xBB, 0xBF])
            }
        } else if data.starts(with: [0xFF, 0xFE, 0x00, 0x00]) || data.starts(with: [0x00, 0x00, 0xFE, 0xFF]) {
            let codec: TextCodec = data[0] == 0xFF ? .utf32le : .utf32be
            if let t = codec.decode(Array(data.dropFirst(4))) {
                return Decoded(text: t, name: "utf-32", guessed: false, codec: codec, bom: Array(data.prefix(4)))
            }
        } else if data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF]) {
            let codec: TextCodec = data[0] == 0xFF ? .utf16le : .utf16be
            if let t = codec.decode(Array(data.dropFirst(2))) {
                return Decoded(text: t, name: "utf-16", guessed: false, codec: codec, bom: Array(data.prefix(2)))
            }
        } else if let t = TextCodec.decodeUTF8(data) {
            return Decoded(text: t, name: "utf-8", guessed: false, codec: .utf8, bom: [])
        }
        let order: [TextCodec] = looksVietnameseCP1258(data) ? [.cp1258, .cp1252] : [.cp1252, .cp1258]
        for codec in order {
            if let t = codec.decode(data) {
                return Decoded(text: t, name: codec.rawValue, guessed: true, codec: codec, bom: [])
            }
        }
        return Decoded(text: TextCodec.latin1.decode(data) ?? "", name: "latin-1", guessed: true, codec: .latin1, bom: [])
    }

    /// cp1258 lưu dấu tiếng Việt dạng tổ hợp -> hiển thị/dịch dạng chuẩn NFC. Văn bản gốc vẫn giữ ở rawText.
    static func display(_ text: String, encoding: String) -> String {
        encoding == "cp1258" ? text.precomposedStringWithCanonicalMapping : text
    }

    /// Tách thành các (nội dung dòng, ký tự xuống dòng). Dòng cuối không có xuống dòng -> "".
    static func tokenize(_ text: String) -> [(String, String)] {
        var out: [(String, String)] = []
        var current = String.UnicodeScalarView()
        let scalars = Array(text.unicodeScalars)
        var i = 0
        while i < scalars.count {
            let s = scalars[i]
            if s == "\r" {
                if i + 1 < scalars.count && scalars[i + 1] == "\n" {
                    out.append((String(current), "\r\n"))
                    i += 2
                } else {
                    out.append((String(current), "\r"))
                    i += 1
                }
                current = String.UnicodeScalarView()
            } else if s == "\n" {
                out.append((String(current), "\n"))
                current = String.UnicodeScalarView()
                i += 1
            } else {
                current.append(s)
                i += 1
            }
        }
        if !current.isEmpty { out.append((String(current), "")) }
        return out
    }

    static func detectNewline(_ lines: [(String, String)]) -> (String, Bool) {
        var counts: [String: Int] = ["\r\n": 0, "\n": 0, "\r": 0]
        for (_, t) in lines where !t.isEmpty { counts[t, default: 0] += 1 }
        let kinds = counts.filter { $0.value > 0 }
        if kinds.isEmpty { return ("\n", false) }
        // giống max() của Python: khi bằng nhau lấy theo thứ tự \r\n, \n, \r
        var best = "\r\n"
        for k in ["\r\n", "\n", "\r"] where counts[k]! > counts[best]! { best = k }
        return (best, kinds.count > 1)
    }

    static func isBlank(_ s: String) -> Bool { s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    static func isDigits(_ s: String) -> Bool { !s.isEmpty && s.unicodeScalars.allSatisfy { $0.value >= 48 && $0.value <= 57 } }

    static func parse(bytes: [UInt8], sourceName: String?, forced: TextCodec? = nil) throws -> SubtitleDocument {
        let dec = try decodeRaw(bytes, forced: forced)
        var doc = SubtitleDocument()
        doc.sourceName = sourceName
        doc.encodingName = dec.name
        doc.encodingGuessed = dec.guessed
        doc.encodingForced = forced != nil
        doc.codec = dec.codec
        doc.bom = dec.bom
        if dec.guessed { doc.issues.append(Issue(code: "encoding_guessed", params: ["encoding": dec.name])) }
        if dec.text.unicodeScalars.contains("\u{0}") { doc.issues.append(Issue(code: "contains_null")) }

        let lines = tokenize(dec.text)
        let (nl, mixed) = detectNewline(lines)
        doc.newline = nl
        if mixed { doc.issues.append(Issue(code: "mixed_newlines")) }
        doc.endsWithNewline = !lines.isEmpty && !lines[lines.count - 1].1.isEmpty

        if !lines.contains(where: { !isBlank($0.0) }) {
            doc.issues.append(Issue(code: "empty_file"))
            doc.trailer = dec.text
        } else {
            splitBlocks(lines, &doc)
            SRTValidator.validate(&doc)
        }
        // Tự kiểm tra: xuất lại nguyên bản có trùng từng byte với file gốc không
        if case .success(let again) = SRTExporter.render(doc, policy: .english, layout: .preserve, encoding: .original) {
            doc.byteExact = again == bytes
        }
        return doc
    }

    private static func splitBlocks(_ lines: [(String, String)], _ doc: inout SubtitleDocument) {
        let n = lines.count
        var i = 0
        var pending: [String] = []
        while i < n {
            let (content, term) = lines[i]
            if isBlank(content) {
                pending.append(content + term)
                i += 1
                continue
            }
            let start = i
            var block = [lines[i]]
            i += 1
            while i < n && !isBlank(lines[i].0) {
                if block.count >= 2 && isDigits(lines[i].0.trimmingCharacters(in: .whitespaces))
                    && i + 1 < n && lines[i + 1].0.contains("-->") {
                    doc.issues.append(Issue(code: "missing_blank_separator", position: doc.entries.count + 1,
                                            originalID: block[0].0.trimmingCharacters(in: .whitespacesAndNewlines), line: start + 1))
                    break
                }
                block.append(lines[i])
                i += 1
            }
            addEntry(block, lineNo: start + 1, &doc, lead: pending.joined())
            pending = []
        }
        doc.trailer = pending.joined()
    }

    private static let tsLine = try! NSRegularExpression(pattern: "^\\s*(.*?)\\s*-->\\s*(\\S*)(.*)$", options: [.dotMatchesLineSeparators])

    private static func addEntry(_ block: [(String, String)], lineNo: Int, _ doc: inout SubtitleDocument, lead: String) {
        let pos = doc.entries.count + 1
        let texts = block.map { $0.0 }
        let raw = block.map { $0.0 + $0.1 }.joined()
        let endTerm = block[block.count - 1].1

        var idRaw = "", ts = "", textLines: [String] = []
        var idTerm = "", tsTerm = "", textTerm = ""
        if block.count >= 2 && texts[1].contains("-->") && !texts[0].contains("-->") {
            idRaw = texts[0]; ts = texts[1]; textLines = Array(texts.dropFirst(2))
            idTerm = block[0].1; tsTerm = block[1].1; textTerm = block.count > 2 ? block[2].1 : ""
        } else if texts[0].contains("-->") {
            idRaw = ""; ts = texts[0]; textLines = Array(texts.dropFirst(1))
            tsTerm = block[0].1; textTerm = block.count > 1 ? block[1].1 : ""
            doc.issues.append(Issue(code: "missing_id", position: pos, originalID: "", line: lineNo))
        } else {
            // Sai cấu trúc: giữ nguyên khối, không đoán
            doc.entries.append(SubtitleEntry(
                position: pos, originalID: texts[0], startTimestamp: "", endTimestamp: "", timestampLine: "",
                originalText: display(texts.dropFirst().joined(separator: "\n"), encoding: doc.encodingName),
                status: .failed, sourceLine: lineNo, parseError: true, rawBlock: texts,
                lead: lead, rawText: raw, endTerm: endTerm))
            doc.issues.append(Issue(code: "invalid_block", position: pos, line: lineNo,
                                    params: ["first_line": String(texts[0].prefix(60))]))
            return
        }
        var startTS = ts, endTS = ""
        let ns = ts as NSString
        if let m = tsLine.firstMatch(in: ts, options: [], range: NSRange(location: 0, length: ns.length)) {
            startTS = ns.substring(with: m.range(at: 1))
            endTS = ns.substring(with: m.range(at: 2))
        }
        doc.entries.append(SubtitleEntry(
            position: pos, originalID: idRaw, startTimestamp: startTS, endTimestamp: endTS, timestampLine: ts,
            originalText: display(textLines.joined(separator: "\n"), encoding: doc.encodingName),
            sourceLine: lineNo, lead: lead, rawText: raw, idTerm: idTerm, tsTerm: tsTerm, textTerm: textTerm, endTerm: endTerm))
    }
}
