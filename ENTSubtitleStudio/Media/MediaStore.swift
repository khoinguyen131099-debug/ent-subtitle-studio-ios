// Trạng thái dùng chung giữa các bước 1, 3, 4: video đang làm, phụ đề vừa lấy, tệp giọng đọc.
import Foundation
import SwiftUI

@MainActor
final class MediaStore: ObservableObject {
    /// Video (hoặc âm thanh) người dùng chọn ở bước 1 hoặc bước 4.
    @Published private(set) var video: URL? = nil
    @Published private(set) var videoDuration: Double = 0
    /// Phụ đề lấy được ở bước 1.
    @Published var capturedCues: [Cue] = []
    @Published var capturedName = ""
    /// Tệp giọng đọc làm ở bước 3 (trong thư mục Giọng đọc của app).
    @Published var voiceTrack: URL? = nil
    /// Vị trí từng câu trong tệp giọng đọc (để bước 4 giảm âm gốc đúng lúc có giọng).
    @Published var voiceSpans: [(Double, Double)] = []
    /// Các đoạn video cần làm chậm cho câu dài (bước 3 chế độ làm chậm video), giây trên video gốc.
    @Published var voiceWarps: [Warp] = []

    private let scope = ScopedFile()

    func setVideo(_ url: URL?) {
        scope.set(url)
        video = url
        videoDuration = 0
        guard let u = url else { return }
        Task {
            let d = (try? await AudioTools.duration(of: u)) ?? 0
            if self.video == u { self.videoDuration = d }
        }
    }

    var videoName: String { video?.lastPathComponent ?? "" }

    var videoStem: String {
        guard let v = video else { return "video" }
        return v.deletingPathExtension().lastPathComponent
    }
}

/// Định dạng giờ:phút:giây cho nhãn.
func clockText(_ seconds: Double) -> String {
    let s = max(0, Int(seconds))
    return String(format: "%02d:%02d:%02d", s / 3600, s % 3600 / 60, s % 60)
}
