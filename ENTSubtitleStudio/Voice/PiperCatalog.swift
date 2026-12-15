// Giọng Piper có sẵn để tải thẳng trong app (cần mạng một lần, sau đó đọc không cần mạng).
// Nguồn: kho công khai EPub-voices (nhánh "web" chứa tệp .onnx + .onnx.json gốc của các giọng
// NGHI-TTS, cùng nhóm với giọng chieuthanh của bản Windows). Địa chỉ ghim theo một bản cố định
// của kho, và tệp .onnx tải về được kiểm tra mã MD5 trước khi nhập.
import Foundation
import CryptoKit

struct PiperCatalogVoice: Identifiable, Hashable {
    let id: String        // tên tệp, ví dụ "vi_VN-banmai-medium"
    let title: String     // tên hiển thị
    let md5: String       // mã kiểm tra của tệp .onnx
    let sizeMB: Int
}

enum PiperCatalog {
    static let base = "https://raw.githubusercontent.com/lamnguyenvan1986/EPub-voices/f460b5e4453fc5000d92518bcc34543ce1c730df/"

    static let voices: [PiperCatalogVoice] = [
        PiperCatalogVoice(id: "vi_VN-banmai-medium", title: "Ban Mai",
                          md5: "6db10e7cc7bc371f2b6d4014115e6707", sizeMB: 64),
        PiperCatalogVoice(id: "vi_VN-chieuthanh-medium", title: "Chiều Thanh",
                          md5: "6352c57dfc95f1b15d14c99e44e961ad", sizeMB: 64),
    ]

    /// Tải tệp .onnx và .onnx.json của giọng, kiểm tra rồi nhập vào kho giọng Piper.
    /// Trả về tên giọng đã nhập.
    static func download(_ v: PiperCatalogVoice) async throws -> [String] {
        let fm = FileManager.default
        let tmp = fm.temporaryDirectory.appendingPathComponent("tai-giong-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tmp) }

        let json = tmp.appendingPathComponent(v.id + ".onnx.json")
        let model = tmp.appendingPathComponent(v.id + ".onnx")
        try await fetch(base + v.id + ".onnx.json", to: json)
        try await fetch(base + v.id + ".onnx", to: model)
        guard md5(of: model) == v.md5 else {
            throw AudioError.message("Tệp giọng \(v.title) tải về bị lỗi (mã kiểm tra không khớp). Hãy thử tải lại.")
        }
        return try PiperVoiceStore.importFiles([model, json])
    }

    private static func fetch(_ address: String, to dest: URL) async throws {
        guard let url = URL(string: address) else {
            throw AudioError.message("Địa chỉ tải giọng không hợp lệ.")
        }
        let fm = FileManager.default
        let (file, response) = try await URLSession.shared.download(from: url)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(code) else {
            try? fm.removeItem(at: file)
            throw AudioError.message("Tải giọng lỗi (máy chủ trả mã \(code)). Kiểm tra mạng rồi thử lại.")
        }
        if fm.fileExists(atPath: dest.path) { try fm.removeItem(at: dest) }
        try fm.moveItem(at: file, to: dest)
    }

    static func md5(of url: URL) -> String {
        guard let h = try? FileHandle(forReadingFrom: url) else { return "" }
        defer { try? h.close() }
        var hasher = Insecure.MD5()
        while true {
            let chunk = h.readData(ofLength: 1 << 20)
            if chunk.isEmpty { break }
            hasher.update(data: chunk)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }
}
