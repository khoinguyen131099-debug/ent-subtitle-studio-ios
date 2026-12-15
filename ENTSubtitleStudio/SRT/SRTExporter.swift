// Xuất file SRT (theo exporter.py).
// PRESERVE (mặc định): giữ đúng bố cục gốc; dòng chưa dịch (dùng tiếng Anh) ghi lại nguyên văn khối gốc,
// dòng đã dịch chỉ thay vùng nội dung. ORIGINAL + PRESERVE + chưa dịch => trùng từng byte với file gốc.
import Foundation

enum UntranslatedPolicy { case english, blank }
enum LayoutMode { case canonical, preserve }
enum ExportEncoding { case utf8, original }

enum ExportError: Error {
    case blocked([Issue])
    case unencodable(UnencodableError)

    var message: String {
        switch self {
        case .blocked(let issues):
            return "Không thể xuất file vì có \(issues.count) lỗi nghiêm trọng trong dữ liệu phụ đề."
        case .unencodable(let e):
            return "Bản dịch có ký tự \"\(e.character)\" mà bảng mã \(e.encoding) của file gốc không biểu diễn được. Hãy chọn xuất bằng UTF-8."
        }
    }
}

enum SRTExporter {
    private static func normalizeNewlines(_ s: String) -> String {
        // làm trên unicodeScalars vì "\r\n" là một Character
        var out = String.UnicodeScalarView()
        let sc = Array(s.unicodeScalars)
        var i = 0
        while i < sc.count {
            if sc[i] == "\r" {
                out.append("\n")
                if i + 1 < sc.count && sc[i + 1] == "\n" { i += 1 }
            } else {
                out.append(sc[i])
            }
            i += 1
        }
        return String(out)
    }

    private static func splitLines(_ s: String) -> [String] {
        let t = normalizeNewlines(s)
        if t.isEmpty { return [] }
        var lines: [String] = []
        var cur = String.UnicodeScalarView()
        for c in t.unicodeScalars {
            if c == "\n" { lines.append(String(cur)); cur = String.UnicodeScalarView() } else { cur.append(c) }
        }
        lines.append(String(cur))
        return lines
    }

    private static func chosenText(_ e: SubtitleEntry, _ policy: UntranslatedPolicy) -> String {
        if e.hasTranslation { return e.translatedText }
        return policy == .english ? e.originalText : ""
    }

    static func buildCanonical(_ doc: SubtitleDocument, _ policy: UntranslatedPolicy) -> String {
        let nl = doc.newline
        var blocks: [String] = []
        for e in doc.entries {
            let lines: [String]
            if e.parseError {
                lines = e.rawBlock
            } else {
                lines = [e.originalID, e.timestampLine] + splitLines(chosenText(e, policy))
            }
            blocks.append(lines.joined(separator: nl))
        }
        var out = blocks.joined(separator: nl + nl)
        if doc.endsWithNewline || blocks.isEmpty { out += nl }
        return out
    }

    private static func editedBlock(_ e: SubtitleEntry, _ doc: SubtitleDocument, _ text: String) -> String {
        let lines = splitLines(text)
        let nl = doc.newline
        var out = ""
        if !e.originalID.isEmpty { out += e.originalID + e.idTerm }
        if lines.isEmpty {
            out += e.timestampLine + e.endTerm
            return out
        }
        let tsTerm = e.tsTerm.isEmpty ? nl : e.tsTerm
        let inner = e.textTerm.isEmpty ? tsTerm : e.textTerm
        out += e.timestampLine + tsTerm
        for (i, ln) in lines.enumerated() {
            out += ln + (i < lines.count - 1 ? inner : e.endTerm)
        }
        return out
    }

    static func buildPreserved(_ doc: SubtitleDocument, _ policy: UntranslatedPolicy) -> String {
        if !doc.entries.isEmpty && !doc.hasRawLayout { return buildCanonical(doc, policy) }
        var parts: [String] = []
        for e in doc.entries {
            parts.append(e.lead)
            if e.parseError || (!e.hasTranslation && policy == .english) {
                parts.append(e.rawText)
            } else {
                parts.append(editedBlock(e, doc, chosenText(e, policy)))
            }
        }
        parts.append(doc.trailer)
        return parts.joined()
    }

    static func buildText(_ doc: SubtitleDocument, policy: UntranslatedPolicy, layout: LayoutMode) -> String {
        layout == .preserve ? buildPreserved(doc, policy) : buildCanonical(doc, policy)
    }

    static func encode(_ doc: SubtitleDocument, _ text: String, _ encoding: ExportEncoding) -> Result<[UInt8], ExportError> {
        if encoding == .utf8 {
            let t = doc.encodingName == "cp1258" ? text.precomposedStringWithCanonicalMapping : text
            return .success(Array(t.utf8))
        }
        switch doc.codec.encode(text) {
        case .success(let body): return .success(doc.bom + body)
        case .failure(let e): return .failure(.unencodable(e))
        }
    }

    /// Dựng byte đầu ra, KHÔNG kiểm tra lỗi dữ liệu.
    static func render(_ doc: SubtitleDocument, policy: UntranslatedPolicy, layout: LayoutMode,
                       encoding: ExportEncoding) -> Result<[UInt8], ExportError> {
        encode(doc, buildText(doc, policy: policy, layout: layout), encoding)
    }

    /// Kiểm tra lại rồi dựng byte để ghi file.
    static func build(_ doc: inout SubtitleDocument, policy: UntranslatedPolicy, layout: LayoutMode = .preserve,
                      encoding: ExportEncoding) -> Result<[UInt8], ExportError> {
        SRTValidator.validate(&doc)
        let errors = doc.errors
        if !errors.isEmpty { return .failure(.blocked(errors)) }
        return render(doc, policy: policy, layout: layout, encoding: encoding)
    }
}
