// Điều khiển bước 1: tách tiếng, chia đoạn, gửi nhận dạng, ghép từ thành phụ đề.
import Foundation
import UIKit

enum CaptureSource: String, CaseIterable, Identifiable {
    case capcut, device
    var id: String { rawValue }
    var title: String {
        switch self {
        case .capcut: return "CapCut online"
        case .device: return "Nhận dạng trên máy"
        }
    }
}

@MainActor
final class CaptureEngine: ObservableObject {
    @Published var running = false
    @Published var progress = 0.0
    @Published var stage = ""
    @Published var log: [LogLine] = []

    private var task: Task<Void, Never>?

    func addLog(_ text: String, error: Bool = false) {
        log.append(LogLine(time: Date(), text: text, isError: error))
        if log.count > 400 { log.removeFirst(log.count - 400) }
    }

    func stop() {
        task?.cancel()
        stage = "Đang dừng…"
    }

    struct Options {
        var source: CaptureSource
        var capcutLanguage: String
        var localLanguage: String
        var onDevice: Bool
        var hints: [String]
        var limits: SegmentLimits
    }

    func start(video: URL, options: Options, done: @escaping ([Cue]) -> Void) {
        guard !running else { return }
        running = true
        progress = 0
        stage = "Đang tách tiếng từ video…"
        addLog("Bắt đầu lấy phụ đề: \(video.lastPathComponent) (\(options.source.title))")
        var bg = UIBackgroundTaskIdentifier.invalid
        bg = UIApplication.shared.beginBackgroundTask(withName: "lay-phu-de") {
            UIApplication.shared.endBackgroundTask(bg)
        }
        task = Task { [weak self] in
            guard let self else { return }
            defer {
                self.running = false
                if bg != .invalid { UIApplication.shared.endBackgroundTask(bg) }
            }
            do {
                let cues = try await self.run(video: video, options: options)
                self.progress = 1
                self.stage = "Xong: \(cues.count) phụ đề"
                self.addLog("Xong: \(cues.count) phụ đề.")
                done(cues)
            } catch is CancellationError {
                self.stage = "Đã dừng"
                self.addLog("Đã dừng theo yêu cầu.")
            } catch {
                self.stage = "Lỗi"
                self.addLog(error.localizedDescription, error: true)
            }
        }
    }

    private func run(video: URL, options: Options) async throws -> [Cue] {
        if options.source == .device {
            guard await LocalASR.authorize() else {
                throw AudioError.message("Chưa được phép nhận dạng giọng nói. Hãy bật trong Cài đặt > ENT Subtitle Studio.")
            }
        }
        guard await AudioTools.hasAudio(video) else { throw AudioError.message("Tệp này không có tiếng.") }
        let total = try await AudioTools.duration(of: video)
        guard total > 0.5 else { throw AudioError.message("Tệp quá ngắn hoặc không đọc được thời lượng.") }
        // CapCut: đoạn ~10 phút như bản Windows. Apple: đoạn ngắn hơn để ổn định.
        let chunk: Double = options.source == .capcut ? 600 : 50
        let count = total <= chunk * 1.05 ? 1 : Int((total / chunk).rounded(.up))
        var words: [TimedWord] = []
        for i in 0..<count {
            try Task.checkCancellation()
            let start = Double(i) * chunk
            let length = i == count - 1 ? total - start : chunk
            stage = count > 1 ? "Đoạn \(i + 1)/\(count): đang tách tiếng…" : "Đang tách tiếng…"
            let audio = try await AudioTools.exportM4A(from: video, start: start, length: length)
            defer { try? FileManager.default.removeItem(at: audio) }
            stage = count > 1 ? "Đoạn \(i + 1)/\(count): đang nhận dạng…" : "Đang nhận dạng…"
            var got: [TimedWord]
            switch options.source {
            case .capcut:
                var asr = CapCutASR()
                asr.language = options.capcutLanguage
                asr.log = { [weak self] text in Task { @MainActor in self?.addLog(text) } }
                got = try await asr.transcribe(audio: audio, durationSeconds: length)
            case .device:
                got = try await LocalASR.transcribe(audio, locale: options.localLanguage, onDevice: options.onDevice,
                                                    hints: options.hints)
                if !got.isEmpty { got[got.count - 1].breakAfter = true }
            }
            for w in got {
                words.append(TimedWord(start: w.start + start, end: w.end + start, text: w.text, breakAfter: w.breakAfter))
            }
            addLog(count > 1 ? "Đoạn \(i + 1)/\(count): \(got.count) từ." : "Nhận được \(got.count) từ.")
            progress = Double(i + 1) / Double(count)
        }
        if words.isEmpty { throw AudioError.message("Không nhận được chữ nào. Kiểm tra lại ngôn ngữ đã chọn.") }
        return Segmenter.cues(from: words, limits: options.limits)
    }
}
