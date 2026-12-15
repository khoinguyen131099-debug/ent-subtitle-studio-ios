// Kiểu tệp và tài liệu dùng cho hộp thoại Mở/Lưu của iPad.
import SwiftUI
import UniformTypeIdentifiers

extension UTType {
    static let srtSubtitle = UTType(filenameExtension: "srt", conformingTo: .plainText) ?? .plainText
    static let entProject = UTType(exportedAs: "vn.ent.subtitlestudio.project", conformingTo: .data)
}

/// Dữ liệu byte đã dựng sẵn để ghi ra tệp.
struct BytesDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.srtSubtitle, .entProject, .plainText, .data] }
    static var writableContentTypes: [UTType] { [.srtSubtitle, .entProject, .plainText, .data] }
    var data: Data

    init(data: Data) { self.data = data }

    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

/// Đọc toàn bộ tệp người dùng chọn (có xin quyền truy cập tạm thời).
func readPicked(_ url: URL) throws -> Data {
    let scoped = url.startAccessingSecurityScopedResource()
    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
    var coordError: NSError?
    var result: Result<Data, Error> = .failure(CocoaError(.fileReadUnknown))
    NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &coordError) { u in
        result = Result { try Data(contentsOf: u) }
    }
    if let e = coordError { throw e }
    return try result.get()
}
