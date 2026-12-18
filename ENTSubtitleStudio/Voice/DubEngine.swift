// Điều khiển bước 3: chọn công cụ đọc, tạo rãnh giọng, nghe thử từng câu, lưu tệp giọng.
import Foundation
import AVFoundation
import UIKit

enum VoiceKind: String, CaseIterable, Identifiable {
    case piper, apple, google, capcut
    var id: String { rawValue }
    var title: String {
        switch self {
        case .piper: return "Piper"
        case .apple: return "Giọng của iPad"
        case .google: return "Google TTS"
        case .capcut: return "CapCut online"
        }
    }
}

final class VoiceSettings: ObservableObject {
    static let shared = VoiceSettings()
    private let d = UserDefaults.standard

    @Published var kind: VoiceKind { didSet { d.set(kind.rawValue, forKey: "voice.kind") } }
    @Published var piperVoice: String { didSet { d.set(piperVoice, forKey: "voice.piper") } }
    @Published var piperSpeaker: Int { didSet { d.set(piperSpeaker, forKey: "voice.piperSpeaker") } }
    @Published var piperExpressive: Bool { didSet { d.set(piperExpressive, forKey: "voice.piperExpressive") } }
    @Published var appleVoice: String { didSet { d.set(appleVoice, forKey: "voice.apple") } }
    @Published var googleVoice: String { didSet { d.set(googleVoice, forKey: "voice.google") } }
    @Published var googleVoices: [String] { didSet { d.set(googleVoices, forKey: "voice.googleList") } }
    @Published var googleLimit: Double { didSet { d.set(googleLimit, forKey: "voice.googleLimit") } }
    @Published var capcutVoice: String { didSet { d.set(capcutVoice, forKey: "voice.capcut") } }
    @Published var speed: Double { didSet { d.set(speed, forKey: "voice.speed") } }
    @Published var fit: FitMode { didSet { d.set(fit.rawValue, forKey: "voice.fit") } }
    @Published var maxSpeed: Double { didSet { d.set(maxSpeed, forKey: "voice.maxSpeed") } }
    @Published var stretch: Bool { didSet { d.set(stretch, forKey: "voice.stretch") } }
    @Published var maxSlow: Double { didSet { d.set(maxSlow, forKey: "voice.maxSlow") } }
    @Published var tailSilence: Double { didSet { d.set(tailSilence, forKey: "voice.tail") } }
    @Published var joinSentences: Bool { didSet { d.set(joinSentences, forKey: "voice.join") } }
    @Published var medicalPack: Bool { didSet { d.set(medicalPack, forKey: "voice.medical") } }

    private init() {
        kind = VoiceKind(rawValue: d.string(forKey: "voice.kind") ?? "") ?? .piper
        piperVoice = d.string(forKey: "voice.piper") ?? ""
        piperSpeaker = d.object(forKey: "voice.piperSpeaker") as? Int ?? 0
        piperExpressive = d.object(forKey: "voice.piperExpressive") as? Bool ?? false
        appleVoice = d.string(forKey: "voice.apple") ?? ""
        googleVoice = d.string(forKey: "voice.google") ?? ""
        googleVoices = d.stringArray(forKey: "voice.googleList") ?? []
        googleLimit = d.object(forKey: "voice.googleLimit") as? Double ?? Double(GoogleSpeech.defaultLimit)
        capcutVoice = d.string(forKey: "voice.capcut") ?? "BV421_vivn_streaming"
        speed = d.object(forKey: "voice.speed") as? Double ?? 1.0
        fit = FitMode(rawValue: d.string(forKey: "voice.fit") ?? "") ?? .natural
        maxSpeed = d.object(forKey: "voice.maxSpeed") as? Double ?? 1.4
        stretch = d.object(forKey: "voice.stretch") as? Bool ?? true
        maxSlow = d.object(forKey: "voice.maxSlow") as? Double ?? 1.2
        tailSilence = d.object(forKey: "voice.tail") as? Double ?? 0
        joinSentences = d.object(forKey: "voice.join") as? Bool ?? false
        medicalPack = d.object(forKey: "voice.medical") as? Bool ?? true
    }

    var options: DubOptions {
        var o = DubOptions()
        o.fit = fit
        o.speed = speed
        o.maxSpeed = maxSpeed
        o.maxSlow = maxSlow
        o.stretch = stretch
        o.tailSilence = tailSilence
        o.joinSentences = joinSentences
        return o
    }

    /// Quy tắc đọc đang dùng: của người dùng (hoặc đi kèm app), thêm bộ từ y khoa nếu bật (quy tắc riêng được ưu tiên).
    var rules: TTSRules {
        var r = VNText.loadRules()
        if medicalPack {
            for (k, v) in VNText.medicalPack() where r.pronunciation[k] == nil { r.pronunciation[k] = v }
        }
        return r
    }

    var engineKey: String {
        switch kind {
        case .piper: return "piper|\(piperVoice)|\(piperSpeaker)|\(piperExpressive ? 1 : 0)"
        case .apple: return "apple|\(appleVoice)"
        case .google: return "google|\(googleVoice)"
        case .capcut: return "capcut|\(capcutVoice)"
        }
    }
}

@MainActor
final class DubEngine: ObservableObject {
    @Published var running = false
    @Published var progress = 0.0
    @Published var stage = ""
    @Published var log: [LogLine] = []
    @Published var results: [LineResult] = []
    @Published var trackURL: URL? = nil
    @Published var playing = false
    @Published var previewing: Int? = nil
    @Published var sampling = false

    private var task: Task<Void, Never>?
    private var cache: SpeechCache? = nil
    private var player: AVAudioPlayer?

    func addLog(_ text: String, error: Bool = false) {
        log.append(LogLine(time: Date(), text: text, isError: error))
        if log.count > 400 { log.removeFirst(log.count - 400) }
    }

    func stop() {
        task?.cancel()
        stage = "Đang dừng…"
    }

    /// Tạo công cụ đọc theo cài đặt. Trả nil kèm lỗi nếu thiếu thứ cần thiết.
    func makeEngine(_ s: VoiceSettings) -> Result<SpeechEngine, AudioError> {
        switch s.kind {
        case .piper:
            if !PiperSupport.available {
                return .failure(.message("Bản app này được dựng chưa kèm thư viện Piper. Hãy dựng lại app theo hướng dẫn (bước tải sherpa-onnx), hoặc tạm chọn giọng khác."))
            }
            let voices = PiperVoiceStore.list()
            if voices.isEmpty {
                return .failure(.message("Chưa có giọng Piper. Bấm \"Nhập giọng Piper\" ở phần cài đặt và chọn cùng lúc tệp .onnx và .onnx.json (ví dụ vi_VN-chieuthanh-medium từ thư mục data\\models\\piper của bản Windows)."))
            }
            guard let v = voices.first(where: { $0.name == s.piperVoice }) ?? voices.first else {
                return .failure(.message("Hãy chọn một giọng Piper."))
            }
            let sp = v.speakers.isEmpty ? 0 : min(max(0, s.piperSpeaker), v.speakers.count - 1)
            return .success(PiperSpeech(voice: v, speaker: sp, expressive: s.piperExpressive))
        case .apple:
            if AppleSpeech.vietnameseVoices().isEmpty {
                return .failure(.message("iPad chưa có giọng tiếng Việt. Vào Cài đặt > Trợ năng > Nội dung được đọc > Giọng nói > Tiếng Việt để tải giọng."))
            }
            return .success(AppleSpeech(voiceID: s.appleVoice.isEmpty ? nil : s.appleVoice))
        case .google:
            let keys = SecretStore.googleKeys
            if keys.isEmpty { return .failure(.message("Chưa có API key Google TTS. Thêm khóa ở phần Google TTS bên phải.")) }
            if s.googleVoice.isEmpty { return .failure(.message("Chưa chọn giọng Google. Bấm \"Tải danh sách giọng\" rồi chọn một giọng.")) }
            return .success(GoogleSpeech(voice: s.googleVoice, keys: keys, limit: Int(s.googleLimit)))
        case .capcut:
            guard let v = CapCutVoice.all().first(where: { $0.voice_type == s.capcutVoice }) else {
                return .failure(.message("Hãy chọn một giọng CapCut."))
            }
            let e = CapCutSpeech(voice: v)
            e.log = { [weak self] text in Task { @MainActor in self?.addLog(text) } }
            return .success(e)
        }
    }

    private func cacheFor(_ s: VoiceSettings) -> SpeechCache {
        if let c = cache, c.engineKey == s.engineKey { return c }
        let c = SpeechCache(engineKey: s.engineKey)
        cache = c
        return c
    }

    func start(lines: [DubLine], total: Double, settings s: VoiceSettings, outputName: String,
               done: @escaping (URL, [LineResult], [Warp]) -> Void) {
        guard !running else { return }
        let engine: SpeechEngine
        switch makeEngine(s) {
        case .success(let e): engine = e
        case .failure(let e):
            addLog(e.localizedDescription, error: true)
            stage = "Lỗi"
            return
        }
        let builder = DubBuilder(engine: engine, cache: cacheFor(s), options: s.options, rules: s.rules)
        running = true
        progress = 0
        stage = "Đang chuẩn bị…"
        addLog("Tạo giọng đọc bằng \(s.kind.title): \(lines.filter { !$0.text.isEmpty }.count) câu có bản dịch.")
        var bg = UIBackgroundTaskIdentifier.invalid
        // Giữ màn hình sáng khi đang chạy: iPad tự khóa màn hình thì app bị dừng sau khoảng 30 giây.
        UIApplication.shared.isIdleTimerDisabled = true
        bg = UIApplication.shared.beginBackgroundTask(withName: "giong-doc") {
            UIApplication.shared.endBackgroundTask(bg)
        }
        let dest = AudioTools.documentsFolder("Giọng đọc").appendingPathComponent(outputName + "_giong.m4a")
        JobNotifier.shared.begin("giong")
        task = Task { [weak self] in
            guard let self else { return }
            defer {
                self.running = false
                if bg != .invalid { UIApplication.shared.endBackgroundTask(bg) }
                UIApplication.shared.isIdleTimerDisabled = false
            }
            let report: (Double, String) -> Void = { v, text in
                Task { @MainActor in
                    self.progress = v
                    self.stage = text
                }
            }
            do {
                // build là hàm async không gắn luồng chính nên chạy nền; bấm Dừng sẽ hủy được.
                let track = try await builder.build(lines, totalSeconds: total, progress: report)
                let samples = track.samples
                let warps = track.warps
                self.stage = "Đang lưu tệp giọng…"
                try await Task.detached(priority: .userInitiated) {
                    try AudioTools.write(samples, to: dest)
                    TimeWarp.save(warps, for: dest)
                }.value
                self.results = track.lines
                self.trackURL = dest
                self.progress = 1
                self.stage = "Xong: \(clockText(track.duration))"
                self.addLog("Đã lưu \(dest.lastPathComponent) (\(clockText(track.duration))) trong thư mục Giọng đọc của app.")
                let sped = track.lines.filter { $0.speed > 1.01 }.count
                if sped > 0 { self.addLog("\(sped) câu được đọc nhanh hơn để vừa chỗ.") }
                if !warps.isEmpty {
                    let added = warps.reduce(0.0) { $0 + ($1.factor - 1) * ($1.end - $1.start) }
                    self.addLog(String(format: "Làm chậm %d đoạn video cho câu dài; video xuất dài thêm khoảng %.0f giây. Bước 4 tự làm chậm đúng các đoạn này.", warps.count, added))
                }
                let fixes = track.lines.filter { $0.needsFix }.count
                if fixes > 0 {
                    self.addLog("Còn \(fixes) câu bị lùi hoặc đè sang câu sau. Xem mục \"Chỗ cần chỉnh\"; nên rút ngắn bản dịch các câu đó.")
                }
                JobNotifier.shared.finish("giong", title: "Đã tạo xong giọng đọc",
                                          body: "\(dest.lastPathComponent), dài \(clockText(track.duration)).")
                done(dest, track.lines, warps)
            } catch is CancellationError {
                self.stage = "Đã dừng"
                self.addLog("Đã dừng theo yêu cầu.")
                JobNotifier.shared.finish("giong", title: nil)
            } catch {
                self.stage = "Lỗi"
                self.addLog(error.localizedDescription, error: true)
                JobNotifier.shared.finish("giong", title: "Tạo giọng đọc bị lỗi", body: error.localizedDescription)
            }
        }
    }

    /// Nghe thử một câu (đọc lại nếu chưa có trong bộ nhớ).
    func preview(text: String, position: Int, settings s: VoiceSettings) {
        let spoken = VNText.normalize(text, s.rules)
        guard !spoken.isEmpty else {
            addLog(position > 0 ? "Câu \(position) không có chữ để đọc." : "Sau khi bỏ các từ không cần đọc, câu nghe thử không còn chữ nào.")
            return
        }
        let engine: SpeechEngine
        switch makeEngine(s) {
        case .success(let e): engine = e
        case .failure(let e):
            addLog(e.localizedDescription, error: true)
            return
        }
        let builder = DubBuilder(engine: engine, cache: cacheFor(s), options: s.options, rules: s.rules)
        previewing = position
        Task {
            do {
                let audio = try await builder.speak(spoken, rate: s.speed)
                let url = AudioTools.tempURL("wav")
                try AudioTools.write(audio, to: url)
                self.play(url)
                if position == 0 {
                    self.addLog(spoken != text ? "Đã đọc thử bằng \(s.kind.title): \(spoken)" : "Đã đọc thử bằng \(s.kind.title).")
                }
            } catch {
                self.addLog(position > 0 ? "Không đọc được câu \(position): \(error.localizedDescription)"
                                         : "Không đọc thử được: \(error.localizedDescription)", error: true)
            }
            self.previewing = nil
        }
    }

    /// Đọc thử một đoạn ngắn (mặc định 20 câu từ dòng chọn) đúng cách xếp câu như khi tạo cả rãnh, rồi phát luôn.
    /// Không thay rãnh giọng đã tạo; các câu đọc rồi được nhớ nên lúc tạo cả rãnh không phải đọc lại.
    func sample(lines all: [DubLine], from first: Int, count: Int = 20, settings s: VoiceSettings) {
        guard !running, !sampling else { return }
        let picked = Array(all.filter { $0.position >= first && !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            .sorted { ($0.start, $0.position) < ($1.start, $1.position) }
            .prefix(count))
        guard let head = picked.first, let tail = picked.last else {
            addLog("Từ dòng \(first) trở đi chưa có câu nào để đọc.", error: true)
            return
        }
        let engine: SpeechEngine
        switch makeEngine(s) {
        case .success(let e): engine = e
        case .failure(let e):
            addLog(e.localizedDescription, error: true)
            return
        }
        // Dời cả đoạn về 0 giây để nghe ngay, không phải chờ khoảng lặng trước câu đầu.
        let shift = head.start
        let shifted = picked.map { DubLine(position: $0.position, start: $0.start - shift, end: $0.end - shift, text: $0.text) }
        let builder = DubBuilder(engine: engine, cache: cacheFor(s), options: s.options, rules: s.rules)
        stopPlaying()
        sampling = true
        stage = "Đang đọc thử…"
        progress = 0
        addLog("Đọc thử \(picked.count) câu, dòng \(head.position) đến \(tail.position), bằng \(s.kind.title).")
        task = Task { [weak self] in
            guard let self else { return }
            defer { self.sampling = false }
            let report: (Double, String) -> Void = { v, text in
                Task { @MainActor in
                    self.progress = v
                    self.stage = text
                }
            }
            do {
                let track = try await builder.build(shifted, totalSeconds: tail.end - shift, progress: report)
                let samples = track.samples
                let url = AudioTools.tempURL("wav")
                try await Task.detached(priority: .userInitiated) { try AudioTools.write(samples, to: url) }.value
                self.progress = 1
                self.stage = "Đang phát đoạn đọc thử"
                self.play(url)
                var notes: [String] = []
                let sped = track.lines.filter { $0.speed > 1.01 }.count
                if sped > 0 { notes.append("\(sped) câu đọc nhanh hơn") }
                if !track.warps.isEmpty { notes.append("\(track.warps.count) đoạn video sẽ làm chậm") }
                let fixes = track.lines.filter { $0.needsFix }.count
                if fixes > 0 { notes.append("\(fixes) câu bị lùi hoặc đè câu sau") }
                self.addLog("Đoạn đọc thử dài \(clockText(track.duration))" + (notes.isEmpty ? "." : ": " + notes.joined(separator: ", ") + "."))
            } catch is CancellationError {
                self.stage = "Đã dừng"
                self.addLog("Đã dừng đọc thử.")
            } catch {
                self.stage = "Lỗi"
                self.addLog("Không đọc thử được: \(error.localizedDescription)", error: true)
            }
        }
    }

    func forget(_ text: String, settings s: VoiceSettings) {
        cacheFor(s).forget(VNText.normalize(text, s.rules))
    }

    func play(_ url: URL, at time: Double = 0) {
        do {
            try AVAudioSession.sharedInstance().setCategory(.playback)
            try AVAudioSession.sharedInstance().setActive(true)
            player?.stop()
            let p = try AVAudioPlayer(contentsOf: url)
            p.currentTime = time
            p.play()
            player = p
            playing = true
        } catch {
            addLog("Không phát được âm thanh: \(error.localizedDescription)", error: true)
        }
    }

    /// Tua lùi (âm) hoặc tua tới (dương) khi đang nghe cả rãnh.
    func skip(by d: Double) {
        guard let p = player else { return }
        p.currentTime = min(max(0, p.currentTime + d), max(0, p.duration - 0.05))
        if !p.isPlaying && playing { p.play() }
    }

    func stopPlaying() {
        player?.stop()
        playing = false
    }
}
