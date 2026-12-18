// Mô hình dữ liệu phụ đề (không phụ thuộc giao diện).
// Nguyên tắc như bản Windows: ID, timestamp, nội dung tiếng Anh được lưu NGUYÊN VĂN và không bị sửa.
// Chỉ translatedText và status được phép thay đổi.
import Foundation

enum TranslationStatus: String, Codable, CaseIterable {
    case pending = "Pending"            // chưa dịch
    case translating = "Translating"
    case completed = "Completed"
    case failed = "Failed"              // thất bại, có thể dịch lại
    case needsReview = "NeedsReview"    // đã có bản dịch, cần người xem lại; vẫn xuất bình thường
    case unknown = "Unknown"

    var label: String {
        switch self {
        case .pending: return "Chờ dịch"
        case .translating: return "Đang dịch"
        case .completed: return "Hoàn thành"
        case .failed: return "Lỗi"
        case .needsReview: return "Cần xem lại"
        case .unknown: return "Không rõ"
        }
    }
}

enum Severity: String, Codable {
    case error      // nghiêm trọng: chặn xuất file
    case warning    // cảnh báo: vẫn làm việc/xuất được
}

struct Issue: Identifiable, Codable, Hashable {
    var id = UUID()
    let code: String
    var position: Int? = nil        // thứ tự khối trong file (1, 2, 3…); nil = lỗi cấp file
    var originalID: String? = nil
    var line: Int? = nil
    var params: [String: String] = [:]

    static let severities: [String: Severity] = [
        "empty_file": .error, "encoding_guessed": .warning, "mixed_newlines": .warning, "contains_null": .warning,
        "invalid_block": .error, "missing_blank_separator": .warning, "missing_id": .error,
        "bad_id": .error, "duplicate_id": .warning, "non_sequential_id": .warning, "bad_timestamp": .error,
        "nonstandard_timestamp": .warning, "end_before_start": .error, "zero_duration": .warning, "overlap": .warning,
        "empty_text": .warning, "translated_blank_line": .error,
    ]

    var severity: Severity { Issue.severities[code] ?? .warning }

    private func p(_ key: String) -> String { params[key] ?? "" }

    var message: String {
        switch code {
        case "empty_file": return "File rỗng hoặc không có nội dung phụ đề."
        case "encoding_guessed": return "Không phải UTF-8; chương trình đoán là bảng mã '\(p("encoding"))' (có thể sai). Nếu chữ có dấu hiển thị sai, dùng \"Mở lại với bảng mã khác\"."
        case "mixed_newlines": return "File trộn nhiều kiểu xuống dòng; khi xuất dạng chuẩn sẽ thống nhất theo kiểu phổ biến nhất."
        case "contains_null": return "File chứa ký tự rỗng (NUL); có thể sai bảng mã hoặc không phải file văn bản."
        case "invalid_block": return "Khối sai cấu trúc SRT (không có dòng timestamp sau ID). Dòng đầu: \"\(p("first_line"))\". Khối được giữ nguyên văn."
        case "missing_blank_separator": return "Thiếu dòng trống giữa phụ đề này và phụ đề kế tiếp; đã tách theo cấu trúc, nội dung không đổi."
        case "missing_id": return "Thiếu số thứ tự (ID) ở đầu khối."
        case "bad_id": return "ID không phải số: \"\(p("value"))\"."
        case "duplicate_id": return "ID trùng với phụ đề ở khối thứ \(p("first"))."
        case "non_sequential_id": return "ID không liên tục (ID trước đó là \(p("previous"))). ID gốc được giữ nguyên."
        case "bad_timestamp": return "Timestamp sai định dạng: \"\(p("value"))\" (cần dạng HH:MM:SS,mmm)."
        case "nonstandard_timestamp": return "Timestamp dùng dấu chấm thay vì dấu phẩy: \"\(p("value"))\". Vẫn đọc được; giữ nguyên khi xuất."
        case "end_before_start": return "Thời gian kết thúc (\(p("end"))) sớm hơn thời gian bắt đầu (\(p("start")))."
        case "zero_duration": return "Thời lượng bằng 0 (bắt đầu = kết thúc tại \(p("start")))."
        case "overlap": return "Thời gian bắt đầu chồng lấn với phụ đề ở khối thứ \(p("previous"))."
        case "empty_text": return "Phụ đề không có nội dung."
        case "translated_blank_line": return "Bản dịch có dòng trống ở giữa; sẽ làm hỏng cấu trúc SRT khi xuất."
        default: return code
        }
    }

    var location: String {
        guard let position = position else { return "Cả file" }
        if let oid = originalID, !oid.isEmpty {
            return "Phụ đề #\(oid) (khối thứ \(position), dòng \(line ?? 0))"
        }
        return "Khối thứ \(position) (dòng \(line ?? 0))"
    }
}

struct SubtitleEntry: Identifiable, Codable, Hashable {
    var id: Int { position }

    let position: Int               // thứ tự khối trong file, bắt đầu từ 1
    let originalID: String          // ID gốc, nguyên văn
    var startTimestamp: String
    var endTimestamp: String
    var timestampLine: String       // nguyên dòng timestamp gốc
    let originalText: String        // nội dung gốc (tiếng Anh), nhiều dòng nối bằng "\n"
    var translatedText: String
    var status: TranslationStatus
    let sourceLine: Int             // dòng đầu của khối trong file gốc (1-based)
    let parseError: Bool            // khối sai cấu trúc, được giữ lại nguyên văn
    let rawBlock: [String]
    // --- bố cục gốc (để xuất lại đúng từng byte) ---
    let lead: String
    let rawText: String
    let idTerm: String
    let tsTerm: String
    let textTerm: String
    let endTerm: String
    // --- định danh nội bộ để ghép bản dịch; không bao giờ xuất ra SRT ---
    let uid: String
    var reviewFlags: [String]

    init(position: Int, originalID: String, startTimestamp: String, endTimestamp: String, timestampLine: String,
         originalText: String, translatedText: String = "", status: TranslationStatus = .pending, sourceLine: Int,
         parseError: Bool = false, rawBlock: [String] = [], lead: String = "", rawText: String = "",
         idTerm: String = "", tsTerm: String = "", textTerm: String = "", endTerm: String = "") {
        self.position = position
        self.originalID = originalID
        self.startTimestamp = startTimestamp
        self.endTimestamp = endTimestamp
        self.timestampLine = timestampLine
        self.originalText = originalText
        self.translatedText = translatedText
        self.status = status
        self.sourceLine = sourceLine
        self.parseError = parseError
        self.rawBlock = rawBlock
        self.lead = lead
        self.rawText = rawText
        self.idTerm = idTerm
        self.tsTerm = tsTerm
        self.textTerm = textTerm
        self.endTerm = endTerm
        self.uid = UUID().uuidString.lowercased()
        self.reviewFlags = []
    }

    var displayID: String { originalID.trimmingCharacters(in: .whitespacesAndNewlines) }

    var hasTranslation: Bool { !translatedText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    /// Nguồn đúng như sẽ gửi và đối chiếu: chỉ đưa xuống dòng về "\n".
    var sourceText: String {
        originalText.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
    }

    /// Dòng này có thể gửi đi dịch không.
    var isTranslatable: Bool {
        !parseError && !sourceText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var startSeconds: Double? { SRTValidator.parseTimestamp(startTimestamp).map { Double($0.ms) / 1000 } }
    var endSeconds: Double? { SRTValidator.parseTimestamp(endTimestamp).map { Double($0.ms) / 1000 } }
}

struct SubtitleDocument: Codable {
    var entries: [SubtitleEntry] = []
    var issues: [Issue] = []
    var sourceName: String? = nil
    var encodingName: String = "utf-8"
    var encodingGuessed = false
    var encodingForced = false
    var newline = "\n"
    var endsWithNewline = true
    var codec: TextCodec = .utf8
    var bom: [UInt8] = []
    var trailer = ""
    var byteExact = false

    var hasRawLayout: Bool { entries.allSatisfy { !$0.rawText.isEmpty } }
    var errors: [Issue] { issues.filter { $0.severity == .error } }
    var warnings: [Issue] { issues.filter { $0.severity == .warning } }
    var hasErrors: Bool { issues.contains { $0.severity == .error } }
    var untranslatedCount: Int { entries.filter { !$0.hasTranslation }.count }

    /// File gốc không phải UTF-8 thuần (có BOM hoặc bảng mã khác) -> khi xuất hỏi giữ bảng mã hay chuyển UTF-8.
    var isPlainUTF8: Bool { codec == .utf8 && bom.isEmpty }

    /// Dấu vân tay nguồn, dùng để nhớ yêu cầu dịch riêng của từng file.
    var fingerprint: String {
        var hasher = FNV1a()
        for e in entries {
            hasher.add(e.originalID)
            hasher.add(e.timestampLine)
            hasher.add(e.originalText)
        }
        return hasher.hex
    }
}

/// Băm FNV-1a 64-bit (ổn định giữa các lần chạy, khác Hasher của Swift).
struct FNV1a {
    private(set) var value: UInt64 = 0xcbf29ce484222325

    mutating func add(_ text: String) {
        for b in text.utf8 {
            value ^= UInt64(b)
            value = value &* 0x100000001b3
        }
        value ^= 0xff
        value = value &* 0x100000001b3
    }

    var hex: String { String(format: "%016llx", value) }
}
