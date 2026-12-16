// Nhận dạng giọng nói bằng bộ nhận dạng của Apple (thay cho faster-whisper của bản Windows).
// Mặc định chỉ chạy trên máy; nếu iPad chưa có gói nhận dạng ngôn ngữ đó thì người dùng có thể cho gửi lên Apple.
import Foundation
import Speech

enum LocalASR {
    static let languages: [(String, String)] = [("en-US", "Tiếng Anh (Mỹ)"), ("en-GB", "Tiếng Anh (Anh)"),
                                                ("vi-VN", "Tiếng Việt"), ("fr-FR", "Tiếng Pháp"),
                                                ("zh-CN", "Tiếng Trung"), ("ja-JP", "Tiếng Nhật"),
                                                ("ko-KR", "Tiếng Hàn")]

    static func authorize() async -> Bool {
        let status: SFSpeechRecognizerAuthorizationStatus = await withCheckedContinuation { cont in
            SFSpeechRecognizer.requestAuthorization { cont.resume(returning: $0) }
        }
        return status == .authorized
    }

    static func exists(_ locale: String) -> Bool {
        SFSpeechRecognizer(locale: Locale(identifier: locale)) != nil
    }

    static func onDeviceSupported(_ locale: String) -> Bool {
        SFSpeechRecognizer(locale: Locale(identifier: locale))?.supportsOnDeviceRecognition ?? false
    }

    /// Một đoạn âm thanh ngắn -> các từ có thời gian (giây tính từ đầu đoạn).
    static func transcribe(_ audio: URL, locale: String, onDevice: Bool, hints: [String]) async throws -> [TimedWord] {
        guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: locale)) else {
            throw AudioError.message("iPad chưa hỗ trợ nhận dạng ngôn ngữ này.")
        }
        guard recognizer.isAvailable else {
            throw AudioError.message("Bộ nhận dạng giọng nói đang không dùng được. Hãy thử lại sau.")
        }
        if onDevice && !recognizer.supportsOnDeviceRecognition {
            throw AudioError.message("iPad chưa có gói nhận dạng trên máy cho ngôn ngữ này. Có thể bật \"Cho gửi lên Apple\" để nhận dạng qua mạng.")
        }
        let request = SFSpeechURLRecognitionRequest(url: audio)
        request.requiresOnDeviceRecognition = onDevice
        request.shouldReportPartialResults = false
        request.addsPunctuation = true
        request.taskHint = .dictation
        if !hints.isEmpty { request.contextualStrings = Array(hints.prefix(100)) }

        let box = RecognitionBox()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (cont: CheckedContinuation<[TimedWord], Error>) in
                box.continuation = cont
                box.task = recognizer.recognitionTask(with: request) { result, error in
                    if let r = result, r.isFinal {
                        var words: [TimedWord] = []
                        for seg in r.bestTranscription.segments {
                            let text = seg.substring.trimmingCharacters(in: .whitespacesAndNewlines)
                            if text.isEmpty { continue }
                            words.append(TimedWord(start: seg.timestamp, end: seg.timestamp + seg.duration, text: text))
                        }
                        box.finish(.success(words))
                    } else if let e = error {
                        let ns = e as NSError
                        // Đoạn chỉ có tiếng ồn hoặc im lặng: không có chữ nào, không phải lỗi.
                        if ns.domain == "kAFAssistantErrorDomain" && (ns.code == 1110 || ns.code == 203) {
                            box.finish(.success([]))
                        } else {
                            box.finish(.failure(AudioError.message("Nhận dạng lỗi: \(e.localizedDescription)")))
                        }
                    }
                }
            }
        } onCancel: {
            box.cancel()
        }
    }
}

/// Giữ tác vụ nhận dạng và bảo đảm chỉ trả kết quả một lần.
private final class RecognitionBox {
    var continuation: CheckedContinuation<[TimedWord], Error>?
    var task: SFSpeechRecognitionTask?
    private let lock = NSLock()

    func finish(_ result: Result<[TimedWord], Error>) {
        lock.lock()
        let cont = continuation
        continuation = nil
        lock.unlock()
        cont?.resume(with: result)
    }

    func cancel() {
        task?.cancel()
        finish(.failure(CancellationError()))
    }
}
