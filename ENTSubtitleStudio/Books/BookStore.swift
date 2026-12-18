// Thư viện sách: lưu trong thư mục riêng của app (không hiện trong ứng dụng Tệp).
// Mỗi sách gồm một dòng trong index.json (tên, chương, vị trí đang đọc) và một tệp câu <id>.json.
import Foundation

struct BookChapter: Codable, Hashable {
    var title: String
    var start: Int
}

struct BookMeta: Codable, Identifiable, Hashable {
    var id: String
    var title: String
    var added: Date
    var lastRead: Date?
    var count: Int
    var chapters: [BookChapter]
    var position: Int
    /// Giây đã nghe trong câu đang đọc dở (để mở lại nghe tiếp đúng chỗ, không đọc lại từ đầu câu).
    var offset: Double? = nil

    var progress: Double { count > 0 ? Double(min(count, position + 1)) / Double(count) : 0 }

    func chapterIndex(of sentence: Int) -> Int {
        var k = 0
        while k + 1 < chapters.count && chapters[k + 1].start <= sentence { k += 1 }
        return k
    }

    func chapterRange(_ k: Int) -> Range<Int> {
        let from = chapters.indices.contains(k) ? chapters[k].start : 0
        let to = k + 1 < chapters.count ? chapters[k + 1].start : count
        return from..<max(from, to)
    }
}

/// Nội dung một sách: các câu và dấu hết đoạn.
struct BookContent: Codable {
    var sentences: [String]
    var paragraphEnds: String   // "1" nếu câu đó hết đoạn, "0" nếu không
    func paragraphFlags() -> [Bool] { paragraphEnds.utf8.map { $0 == UInt8(ascii: "1") } }
}

@MainActor
final class BookLibrary: ObservableObject {
    static let shared = BookLibrary()
    @Published private(set) var books: [BookMeta] = []

    nonisolated static var folder: URL {
        let u = AppPaths.support.appendingPathComponent("Sách", isDirectory: true)
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }
    private var indexURL: URL { Self.folder.appendingPathComponent("index.json") }

    private init() { load() }

    func load() {
        guard let d = try? Data(contentsOf: indexURL),
              let list = try? JSONDecoder().decode([BookMeta].self, from: d) else { books = []; return }
        books = sorted(list)
    }

    private func sorted(_ list: [BookMeta]) -> [BookMeta] {
        list.sorted { ($0.lastRead ?? $0.added) > ($1.lastRead ?? $1.added) }
    }

    private func saveIndex() {
        if let d = try? JSONEncoder().encode(books) { try? d.write(to: indexURL, options: .atomic) }
    }

    /// Thêm sách từ các phần chữ (chia câu, chia chương). Trả về sách mới.
    @discardableResult
    func add(title: String, parts: [BookPart]) throws -> BookMeta {
        let built = BookText.build(parts)
        return try add(title: title, built: built)
    }

    @discardableResult
    func add(title: String, built: BookText.Built) throws -> BookMeta {
        guard !built.sentences.isEmpty else { throw AudioError.message("Không thấy chữ nào để đọc.") }
        let id = "b" + String(Int(Date().timeIntervalSince1970 * 1000), radix: 36) + String(Int.random(in: 100...999))
        let content = BookContent(sentences: built.sentences.map(\.text),
                                  paragraphEnds: String(built.sentences.map { $0.paragraphEnd ? "1" : "0" }.joined()))
        let data = try JSONEncoder().encode(content)
        try data.write(to: Self.folder.appendingPathComponent(id + ".json"), options: .atomic)
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let meta = BookMeta(id: id, title: name.isEmpty ? "Sách không tên" : name, added: Date(), lastRead: nil,
                            count: built.sentences.count, chapters: built.chapters, position: 0)
        books.insert(meta, at: 0)
        saveIndex()
        return meta
    }

    /// Đọc nội dung sách (chạy ngoài luồng chính vì sách dày có thể vài MB).
    nonisolated func content(_ id: String) async throws -> BookContent {
        let url = Self.folder.appendingPathComponent(id + ".json")
        return try await Task.detached(priority: .userInitiated) {
            let d = try Data(contentsOf: url)
            return try JSONDecoder().decode(BookContent.self, from: d)
        }.value
    }

    func remove(_ id: String) {
        try? FileManager.default.removeItem(at: Self.folder.appendingPathComponent(id + ".json"))
        BookCastStore.remove(id)
        books.removeAll { $0.id == id }
        saveIndex()
    }

    func rename(_ id: String, to title: String) {
        guard let i = books.firstIndex(where: { $0.id == id }) else { return }
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.isEmpty { return }
        books[i].title = t
        saveIndex()
    }

    func meta(_ id: String) -> BookMeta? { books.first { $0.id == id } }

    /// Ghi nhớ câu đang đọc (và chỗ trong câu) xuống máy ngay, để tắt hẳn app vẫn không mất dấu.
    func savePosition(_ id: String, _ position: Int, offset: Double = 0) {
        guard let i = books.firstIndex(where: { $0.id == id }) else { return }
        books[i].position = position
        books[i].offset = offset > 0.3 ? (offset * 10).rounded() / 10 : nil
        books[i].lastRead = Date()
        saveIndex()
    }

    static let demoText = """
    Chương 1. Cây khế
    Ngày xưa, ở một làng nọ có hai anh em mồ côi cha mẹ. Người anh tham lam, lười biếng. Người em hiền lành, chăm chỉ.
    Khi chia gia tài, người anh lấy hết nhà cửa, ruộng vườn, chỉ để lại cho em một túp lều nhỏ và một cây khế ngọt.
    Người em không phàn nàn, ngày ngày chăm sóc cây khế. Đến mùa, cây khế sai trĩu quả.
    Một hôm, có con chim lạ bay đến ăn khế. Người em buồn bã nói: "Chim ơi, nhà tôi chỉ có cây khế này thôi."
    Chim đáp: "Ăn một quả, trả cục vàng, may túi ba gang, mang đi mà đựng."
    Chương 2. Đảo vàng
    Sáng hôm sau, chim đến chở người em bay qua biển rộng, tới một hòn đảo đầy vàng bạc châu báu. Người em chỉ lấy vừa đủ một túi ba gang rồi theo chim trở về.
    Từ đó, người em trở nên khá giả, đem của cải giúp đỡ bà con nghèo trong làng.
    """
}
