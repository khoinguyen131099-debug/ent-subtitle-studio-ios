// Trạng thái dự án đang mở: phụ đề, bản dịch, nhật ký, hoàn tác. Tự lưu sau mỗi thay đổi.
import Foundation
import SwiftUI

struct LogLine: Identifiable, Codable {
    var id = UUID()
    let time: Date
    let text: String
    var isError = false
}

/// Tệp dự án (.entproj): phụ đề + bản dịch + byte file gốc để xuất lại đúng bảng mã.
struct ProjectFile: Codable {
    var format = 1
    var app = "ENT Subtitle Studio iOS"
    var savedAt = Date()
    var document: SubtitleDocument
    var sourceBytes: Data?
    var tokensIn = 0
    var tokensOut = 0
    var asSource: Bool? = nil   // tệp SRT đã là tiếng Việt: bước 3, 4 đọc thẳng nội dung tệp
}

@MainActor
final class ProjectModel: ObservableObject {
    @Published var doc = SubtitleDocument()
    @Published var isEmpty = true
    @Published var log: [LogLine] = []
    @Published var tokensIn = 0
    @Published var tokensOut = 0
    @Published var videoURL: URL? = nil
    @Published var lastMessage: String? = nil
    /// "File SRT này đã là tiếng Việt": bước 3 đọc và bước 4 in thẳng nội dung tệp, không cần dịch (như bản Windows).
    @Published var sourceIsVietnamese = false { didSet { if oldValue != sourceIsVietnamese { autosave() } } }

    private(set) var sourceBytes: Data? = nil
    private var undoStack: [(Int, String, TranslationStatus)] = []
    private var redoStack: [(Int, String, TranslationStatus)] = []
    @Published var canUndo = false
    @Published var canRedo = false

    private static var autosaveURL: URL { AppPaths.support.appendingPathComponent("phien-hien-tai.entproj") }

    /// false: dự án tạm (quy trình làm nhiều video), không ghi đè phiên đang mở của bạn.
    private let persist: Bool

    init(restore: Bool = true) {
        persist = restore
        if restore { restoreAutosave() }
    }

    // MARK: nhật ký

    func addLog(_ text: String, error: Bool = false) {
        log.append(LogLine(time: Date(), text: text, isError: error))
        if log.count > 2000 { log.removeFirst(log.count - 2000) }
    }

    var errorLines: [LogLine] { log.filter { $0.isError } }

    // MARK: mở / lưu

    func openSRT(data: Data, name: String, forced: TextCodec? = nil) throws {
        let parsed = try SRTParser.parse(bytes: [UInt8](data), sourceName: name, forced: forced)
        doc = parsed
        sourceBytes = data
        isEmpty = false
        tokensIn = 0
        tokensOut = 0
        sourceIsVietnamese = parsed.entries.allSatisfy { $0.translatedText.isEmpty }
            && ProjectModel.looksVietnamese(parsed.entries.map { $0.originalText })
        clearUndo()
        if sourceIsVietnamese { addLog("Tệp này đã là tiếng Việt: bước 3 và 4 dùng thẳng nội dung tệp, không cần dịch.") }
        addLog("Đã mở \(name): \(parsed.entries.count) phụ đề, bảng mã \(parsed.encodingName)"
               + (parsed.byteExact ? "" : " (lưu ý: xuất lại không trùng từng byte)"))
        if !parsed.issues.isEmpty {
            addLog("File có \(parsed.errors.count) lỗi nghiêm trọng và \(parsed.warnings.count) cảnh báo.", error: parsed.hasErrors)
        }
        autosave()
    }

    /// Đọc lại file SRT hiện tại bằng bảng mã khác (giữ bản dịch nếu số phụ đề không đổi).
    func reopen(with codec: TextCodec) throws {
        guard let data = sourceBytes else { return }
        let old = doc
        var parsed = try SRTParser.parse(bytes: [UInt8](data), sourceName: old.sourceName, forced: codec)
        if parsed.entries.count == old.entries.count {
            for i in parsed.entries.indices {
                parsed.entries[i].translatedText = old.entries[i].translatedText
                parsed.entries[i].status = old.entries[i].status
                parsed.entries[i].reviewFlags = old.entries[i].reviewFlags
            }
        }
        doc = parsed
        addLog("Đã đọc lại với bảng mã \(codec.rawValue).")
        autosave()
    }

    func projectData() throws -> Data {
        let file = ProjectFile(document: doc, sourceBytes: sourceBytes, tokensIn: tokensIn, tokensOut: tokensOut,
                               asSource: sourceIsVietnamese)
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        return try enc.encode(file)
    }

    func openProject(data: Data) throws {
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        let file = try dec.decode(ProjectFile.self, from: data)
        doc = file.document
        sourceBytes = file.sourceBytes
        tokensIn = file.tokensIn
        tokensOut = file.tokensOut
        sourceIsVietnamese = file.asSource ?? false
        isEmpty = doc.entries.isEmpty
        // dòng đang dịch dở khi đóng app -> trở về chờ dịch
        for i in doc.entries.indices where doc.entries[i].status == .translating { doc.entries[i].status = .pending }
        clearUndo()
        addLog("Đã mở dự án \(doc.sourceName ?? ""): \(doc.entries.count) phụ đề.")
        autosave()
    }

    func newProject() {
        doc = SubtitleDocument()
        sourceBytes = nil
        isEmpty = true
        tokensIn = 0
        tokensOut = 0
        sourceIsVietnamese = false
        videoURL = nil
        clearUndo()
        addLog("Dự án mới.")
        try? FileManager.default.removeItem(at: ProjectModel.autosaveURL)
    }

    /// Giống looks_vietnamese của bản Windows: quá nửa số câu (xét 50 câu đầu) có chữ cái riêng của tiếng Việt.
    static func looksVietnamese(_ texts: [String]) -> Bool {
        let marks = Set("ăâđêôơưạảấầẩẫậắằẳẵặẹẻẽếềểễệỉịọỏốồổỗộớờởỡợụủứừửữựỳỵỷỹ")
        let sample = texts.filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }.prefix(50)
        guard !sample.isEmpty else { return false }
        let hits = sample.filter { $0.lowercased().contains(where: { marks.contains($0) }) }.count
        return Double(hits) > Double(sample.count) / 2
    }

    /// Chữ dùng ở bước 3 và 4: bản dịch; nếu tệp đã là tiếng Việt thì nội dung tệp (câu đã sửa ở bước 3 vẫn được ưu tiên).
    func spokenText(_ e: SubtitleEntry) -> String { ProjectModel.spoken(e, asSource: sourceIsVietnamese) }

    nonisolated static func spoken(_ e: SubtitleEntry, asSource: Bool) -> String {
        if asSource && e.translatedText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return e.originalText
        }
        return e.translatedText
    }

    /// Phụ đề để in lên hình hay xem thử: bản dịch (hoặc nội dung tệp nếu đã là tiếng Việt).
    /// bilingual: kèm câu gốc ở dòng phụ khi câu gốc khác bản dịch.
    func renderCues(bilingual: Bool) -> [Cue] {
        doc.entries.compactMap { e in
            guard !e.parseError, let s = e.startSeconds, let end = e.endSeconds else { return nil }
            let text = spokenText(e).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { return nil }
            var c = Cue(start: s, end: end, text: text)
            if bilingual {
                let orig = e.sourceText.trimmingCharacters(in: .whitespacesAndNewlines)
                if !orig.isEmpty && orig != text { c.second = orig }
            }
            return c
        }
    }

    func autosave() {
        guard persist, !isEmpty, let data = try? projectData() else { return }
        try? data.write(to: ProjectModel.autosaveURL, options: .atomic)
    }

    private func restoreAutosave() {
        guard let data = try? Data(contentsOf: ProjectModel.autosaveURL) else { return }
        try? openProject(data: data)
    }

    // MARK: sửa bản dịch + hoàn tác

    func index(of position: Int) -> Int? {
        let i = position - 1
        if i >= 0 && i < doc.entries.count && doc.entries[i].position == position { return i }
        return doc.entries.firstIndex { $0.position == position }
    }

    func canEdit(_ position: Int) -> Bool {
        guard let i = index(of: position) else { return false }
        return !doc.entries[i].parseError && doc.entries[i].status != .translating
    }

    func edit(position: Int, text: String) {
        guard let i = index(of: position), canEdit(position) else { return }
        let e = doc.entries[i]
        let newText = Validation.canonical(text)
        if newText == e.translatedText { return }
        undoStack.append((position, e.translatedText, e.status))
        redoStack.removeAll()
        apply(i, newText, SRTParser.isBlank(newText) ? .pending : .completed)
        doc.entries[i].reviewFlags = []
        addLog("Đã sửa bản dịch phụ đề #\(e.displayID).")
        refreshUndo()
        autosave()
    }

    /// Đổi thời gian một phụ đề (sửa ở mục 6. Xem thử). Ghi lại dòng thời gian khi xuất SRT.
    func retime(position: Int, start: Double, end: Double) {
        guard let i = index(of: position), !doc.entries[i].parseError else { return }
        let s = max(0, start), e = max(s + 0.05, end)
        let a = SRTText.timestamp(s), b = SRTText.timestamp(e)
        if a == doc.entries[i].startTimestamp && b == doc.entries[i].endTimestamp { return }
        doc.entries[i].startTimestamp = a
        doc.entries[i].endTimestamp = b
        doc.entries[i].timestampLine = a + " --> " + b
        addLog("Đã chỉnh thời gian phụ đề #\(doc.entries[i].displayID): \(a) → \(b).")
        autosave()
    }

    private func apply(_ i: Int, _ text: String, _ status: TranslationStatus) {
        doc.entries[i].translatedText = text
        doc.entries[i].status = status
    }

    func undo() {
        guard let item = undoStack.popLast() else { return }
        let (pos, text, status) = item
        guard let i = index(of: pos) else { return }
        redoStack.append((pos, doc.entries[i].translatedText, doc.entries[i].status))
        apply(i, text, status)
        refreshUndo()
        autosave()
    }

    func redo() {
        guard let item = redoStack.popLast() else { return }
        let (pos, text, status) = item
        guard let i = index(of: pos) else { return }
        undoStack.append((pos, doc.entries[i].translatedText, doc.entries[i].status))
        apply(i, text, status)
        refreshUndo()
        autosave()
    }

    private func clearUndo() {
        undoStack.removeAll()
        redoStack.removeAll()
        refreshUndo()
    }

    private func refreshUndo() {
        canUndo = !undoStack.isEmpty
        canRedo = !redoStack.isEmpty
    }

    // MARK: thống kê

    func count(_ s: TranslationStatus) -> Int { doc.entries.filter { $0.status == s }.count }

    var translatedCount: Int { count(.completed) + count(.needsReview) }

    /// Đặt lại các dòng lỗi/cần xem lại về chờ dịch để dịch lại.
    func resetForRetranslate(_ statuses: Set<TranslationStatus>) {
        for i in doc.entries.indices where statuses.contains(doc.entries[i].status) && doc.entries[i].isTranslatable {
            doc.entries[i].status = .pending
        }
        autosave()
    }
}
