// Giọng Piper tiếng Pháp cho mục 8: trang học gọi nút "Nghe" thì app đọc bằng Piper ngay trên máy.
// Chưa tải giọng thì trang học dùng giọng tiếng Pháp của iPhone/iPad như bản web.
import Foundation
import AVFoundation

@MainActor
final class FrenchSpeech: ObservableObject {
    static let shared = FrenchSpeech()

    @Published private(set) var installed = false
    @Published private(set) var downloading = false
    @Published private(set) var progress = 0.0
    @Published var errorText: String? = nil

    let catalog = PiperCatalog.french
    /// Báo cho trang học khi giọng vừa tải xong hoặc bị xóa.
    var onInstalledChange: ((Bool) -> Void)?
    /// Số mẫu âm thanh đã đưa ra loa từ lúc mở app (để tự kiểm tra biết giọng đã đọc thật).
    private(set) var lastSpokenSamples = 0

    private var model: PiperModel?
    private var modelFolder: String?
    private var task: Task<Void, Never>?
    private let engine = AVAudioEngine()
    private let node = AVAudioPlayerNode()
    private var attached = false
    private var cache: [String: [Float]] = [:]
    private var cacheOrder: [String] = []

    private init() {
        refresh()
    }

    var voice: PiperVoice? {
        PiperVoiceStore.list().first { $0.name == catalog.id }
    }

    /// Bản dựng này chạy được Piper không (có thư viện và espeak-ng-data).
    var supported: Bool { PiperSupport.available }

    func refresh() {
        let now = supported && voice != nil
        if now != installed {
            installed = now
            onInstalledChange?(now)
        }
    }

    // MARK: Tải giọng

    func download() {
        guard !downloading else { return }
        downloading = true
        progress = 0
        errorText = nil
        Task {
            do {
                _ = try await PiperCatalog.download(catalog) { p in
                    DispatchQueue.main.async { FrenchSpeech.shared.progress = p }
                }
                model = nil
                modelFolder = nil
                downloading = false
                refresh()
                if installed { speak("Bonjour ! On commence la leçon ?", rate: 1) }
            } catch {
                downloading = false
                errorText = "Chưa tải được giọng: \(error.localizedDescription)"
            }
        }
    }

    // MARK: Đọc

    /// Đọc một đoạn tiếng Pháp. Đoạn dài được chia câu: câu đầu đọc ngay, các câu sau nối tiếp.
    func speak(_ text: String, rate: Double) {
        stop()
        guard let v = voice else { return }
        let parts = Self.sentences(Self.clean(text))
        guard !parts.isEmpty else { return }
        let speed = min(2.5, max(0.5, rate))
        if BookPlayer.shared.playing { BookPlayer.shared.pause() }
        task = Task { [weak self] in
            guard let self else { return }
            do {
                try self.startEngine()
                for part in parts {
                    try Task.checkCancellation()
                    let key = String(format: "%.2f|", speed) + part
                    var samples = self.cache[key]
                    if samples == nil {
                        let m = try await self.loadModel(v)
                        let made = try await m.generate(part, speaker: 0, speed: speed)
                        self.remember(key, made)
                        samples = made
                    }
                    try Task.checkCancellation()
                    self.lastSpokenSamples += samples?.count ?? 0
                    self.schedule(samples ?? [])
                }
            } catch is CancellationError {
            } catch {
                self.errorText = "Piper chưa đọc được: \(error.localizedDescription)"
            }
        }
    }

    func stop() {
        task?.cancel()
        task = nil
        if attached { node.stop() }
    }

    private func loadModel(_ v: PiperVoice) async throws -> PiperModel {
        if let m = model, modelFolder == v.folder.path { return m }
        let m = try await Task.detached(priority: .userInitiated) {
            try PiperModel(voice: v, expressive: false, threads: 2)
        }.value
        model = m
        modelFolder = v.folder.path
        return m
    }

    private func remember(_ key: String, _ samples: [Float]) {
        cache[key] = samples
        cacheOrder.append(key)
        if cacheOrder.count > 80 {
            cache.removeValue(forKey: cacheOrder.removeFirst())
        }
    }

    private func startEngine() throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playback, mode: .spokenAudio, options: [])
        try session.setActive(true)
        if !attached {
            engine.attach(node)
            engine.connect(node, to: engine.mainMixerNode, format: AudioTools.monoFormat)
            attached = true
        }
        if !engine.isRunning {
            engine.prepare()
            try engine.start()
        }
    }

    private func schedule(_ samples: [Float]) {
        guard !samples.isEmpty,
              let buf = AVAudioPCMBuffer(pcmFormat: AudioTools.monoFormat, frameCapacity: AVAudioFrameCount(samples.count)),
              let ch = buf.floatChannelData else { return }
        buf.frameLength = AVAudioFrameCount(samples.count)
        samples.withUnsafeBufferPointer { src in
            ch[0].update(from: src.baseAddress!, count: samples.count)
        }
        node.scheduleBuffer(buf, completionHandler: nil)
        if !node.isPlaying { node.play() }
    }

    // MARK: Chuẩn bị chữ

    /// Bỏ phần ghi chú ngữ pháp trong ngoặc ngắn như (m.), (f.), (pl.) và các ký hiệu không đọc được.
    static func clean(_ text: String) -> String {
        var s = text
        s = s.replacingOccurrences(of: #"\((?:[^()]{0,12})\)"#, with: "", options: .regularExpression)
        s = s.replacingOccurrences(of: #"_{2,}|…{1}|\.{3}"#, with: ", ", options: .regularExpression)
        s = s.replacingOccurrences(of: #"\s*[/→=|]\s*"#, with: ", ", options: .regularExpression)
        s = s.replacingOccurrences(of: #"[*#\[\]{}<>]"#, with: " ", options: .regularExpression)
        s = s.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
        return s.trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: ",")))
    }

    /// Chia đoạn thành câu (giữ dấu câu), câu quá dài thì chia ở dấu phẩy.
    static func sentences(_ text: String) -> [String] {
        guard !text.isEmpty else { return [] }
        var out: [String] = []
        var cur = ""
        for ch in text {
            cur.append(ch)
            if ".!?;:\n".contains(ch) {
                let t = cur.trimmingCharacters(in: .whitespacesAndNewlines)
                if t.count > 1 { out.append(t) } else if !t.isEmpty, var last = out.popLast() { last += t; out.append(last) }
                cur = ""
            }
        }
        let rest = cur.trimmingCharacters(in: .whitespacesAndNewlines)
        if !rest.isEmpty { out.append(rest) }
        var final: [String] = []
        for s in out {
            if s.count <= 220 { final.append(s); continue }
            var piece = ""
            for word in s.split(separator: " ") {
                if piece.count + word.count > 180, piece.hasSuffix(",") {
                    final.append(piece)
                    piece = ""
                }
                piece += (piece.isEmpty ? "" : " ") + word
            }
            if !piece.isEmpty { final.append(piece) }
        }
        return final
    }
}
