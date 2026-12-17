// Giọng Piper có sẵn để tải thẳng trong app (cần mạng một lần, sau đó đọc không cần mạng).
// Nguồn: kho công khai EPub-voices (nhánh "web" chứa tệp .onnx + .onnx.json gốc của các giọng
// NGHI-TTS, cùng nhóm với giọng chieuthanh của bản Windows). Địa chỉ ghim theo một bản cố định
// của kho, và tệp .onnx tải về được kiểm tra mã MD5 trước khi nhập.
import Foundation
import CryptoKit

struct PiperCatalogVoice: Identifiable, Hashable {
    let id: String        // tên tệp, ví dụ "vi_VN-banmai-medium"
    let title: String     // tên hiển thị
    let md5: String?      // mã kiểm tra của tệp .onnx (nil: kiểm tra dung lượng và cấu hình thay thế)
    let sizeMB: Int
    var base: String? = nil   // nơi tải riêng (nil: kho EPub-voices)
}

enum PiperCatalog {
    static let base = "https://raw.githubusercontent.com/lamnguyenvan1986/EPub-voices/f460b5e4453fc5000d92518bcc34543ce1c730df/"

    static let voices: [PiperCatalogVoice] = [
        PiperCatalogVoice(id: "vi_VN-banmai-medium", title: "Ban Mai",
                          md5: "6db10e7cc7bc371f2b6d4014115e6707", sizeMB: 64),
        PiperCatalogVoice(id: "vi_VN-chieuthanh-medium", title: "Chiều Thanh",
                          md5: "6352c57dfc95f1b15d14c99e44e961ad", sizeMB: 64),
    ]

    /// Giọng tiếng Pháp cho mục 8 (nút Nghe). Không nằm trong danh sách giọng Việt ở bước 3 và Sách.
    /// Nguồn: kho giọng chính thức của Piper (rhasspy/piper-voices), ghim bản v1.0.0.
    static let french = PiperCatalogVoice(
        id: "fr_FR-siwis-medium", title: "Siwis (tiếng Pháp)", md5: nil, sizeMB: 63,
        base: "https://huggingface.co/rhasspy/piper-voices/resolve/v1.0.0/fr/fr_FR/siwis/medium/")

    /// Tải tệp .onnx và .onnx.json của giọng, kiểm tra rồi nhập vào kho giọng Piper.
    /// Trả về tên giọng đã nhập.
    static func download(_ v: PiperCatalogVoice, progress: ((Double) -> Void)? = nil) async throws -> [String] {
        let fm = FileManager.default
        let tmp = fm.temporaryDirectory.appendingPathComponent("tai-giong-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tmp) }

        let json = tmp.appendingPathComponent(v.id + ".onnx.json")
        let model = tmp.appendingPathComponent(v.id + ".onnx")
        let root = v.base ?? base
        try await fetch(root + v.id + ".onnx.json", to: json)
        try await fetch(root + v.id + ".onnx", to: model, progress: progress)
        if let want = v.md5 {
            guard md5(of: model) == want else {
                throw AudioError.message("Tệp giọng \(v.title) tải về bị lỗi (mã kiểm tra không khớp). Hãy thử tải lại.")
            }
        } else {
            // Không có mã kiểm tra ghi sẵn: tệp phải gần đúng dung lượng (±25%) và cấu hình phải là giọng Piper.
            let bytes = (try? fm.attributesOfItem(atPath: model.path)[.size] as? Int) ?? 0
            let mb = Double(bytes) / 1_048_576
            guard mb > Double(v.sizeMB) * 0.75, mb < Double(v.sizeMB) * 1.25 else {
                throw AudioError.message("Tệp giọng \(v.title) tải về không đủ (\(Int(mb)) MB). Hãy thử tải lại.")
            }
        }
        return try PiperVoiceStore.importFiles([model, json])
    }

    private static func fetch(_ address: String, to dest: URL, progress: ((Double) -> Void)? = nil) async throws {
        guard let url = URL(string: address) else {
            throw AudioError.message("Địa chỉ tải giọng không hợp lệ.")
        }
        let fm = FileManager.default
        let file: URL
        let response: URLResponse
        if let progress {
            (file, response) = try await downloadWithProgress(url, progress)
        } else {
            (file, response) = try await URLSession.shared.download(from: url)
        }
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(code) else {
            try? fm.removeItem(at: file)
            throw AudioError.message("Tải giọng lỗi (máy chủ trả mã \(code)). Kiểm tra mạng rồi thử lại.")
        }
        if fm.fileExists(atPath: dest.path) { try fm.removeItem(at: dest) }
        try fm.moveItem(at: file, to: dest)
    }

    /// Tải một tệp và báo tiến độ (0…1). Tệp tải xong được chuyển ra thư mục tạm của app.
    private static func downloadWithProgress(_ url: URL, _ progress: @escaping (Double) -> Void) async throws -> (URL, URLResponse) {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<(URL, URLResponse), Error>) in
            let holder = ObservationHolder()
            let task = URLSession.shared.downloadTask(with: url) { tmp, resp, err in
                holder.observation?.invalidate()
                if let err { cont.resume(throwing: err); return }
                guard let tmp, let resp else {
                    cont.resume(throwing: AudioError.message("Tải giọng không xong. Kiểm tra mạng rồi thử lại."))
                    return
                }
                let keep = FileManager.default.temporaryDirectory.appendingPathComponent("tai-\(UUID().uuidString)")
                do {
                    try FileManager.default.moveItem(at: tmp, to: keep)
                    cont.resume(returning: (keep, resp))
                } catch {
                    cont.resume(throwing: error)
                }
            }
            holder.observation = task.progress.observe(\.fractionCompleted) { p, _ in progress(p.fractionCompleted) }
            task.resume()
        }
    }

    private final class ObservationHolder: @unchecked Sendable {
        var observation: NSKeyValueObservation?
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
