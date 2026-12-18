// Tab Sách: đọc sách bằng giọng Piper ngay trên máy, đọc trước vài phút để nghe liền mạch,
// chạy tiếp khi khóa màn hình hoặc sang app khác, điều khiển được ở màn hình khóa.
import Foundation
import AVFoundation
import MediaPlayer
import UIKit
import SwiftUI

/// Ba cách đọc như app "Đọc sách nói".
enum BookStyle: String, CaseIterable, Identifiable {
    case even, voice, expressive
    var id: String { rawValue }
    var title: String {
        switch self {
        case .even: return "Đều, rõ chữ"
        case .voice: return "Mặc định của giọng"
        case .expressive: return "Biểu cảm"
        }
    }
    var note: String {
        switch self {
        case .even: return "Giọng đều, ít lên xuống, nghe lâu không mệt. Hợp sách dài."
        case .voice: return "Giữ nguyên độ lên xuống của giọng như khi tạo giọng."
        case .expressive: return "Lên xuống nhiều hơn, hợp truyện có lời thoại."
        }
    }
}

/// Cài đặt riêng của tab Sách.
final class BookSettings: ObservableObject {
    static let shared = BookSettings()
    private let d = UserDefaults.standard
    @Published var voice: String { didSet { d.set(voice, forKey: "book.voice") } }
    @Published var speaker: Int { didSet { d.set(speaker, forKey: "book.speaker") } }
    @Published var style: BookStyle { didSet { d.set(style.rawValue, forKey: "book.style") } }
    @Published var rate: Double { didSet { d.set(rate, forKey: "book.rate") } }
    @Published var pauseSentence: Double { didSet { d.set(pauseSentence, forKey: "book.pauseS") } }
    @Published var pauseParagraph: Double { didSet { d.set(pauseParagraph, forKey: "book.pauseP") } }
    @Published var aheadMinutes: Int { didSet { d.set(aheadMinutes, forKey: "book.ahead") } }
    @Published var fontSize: Double { didSet { d.set(fontSize, forKey: "book.font") } }

    private init() {
        voice = d.string(forKey: "book.voice") ?? ""
        speaker = d.object(forKey: "book.speaker") as? Int ?? 0
        style = BookStyle(rawValue: d.string(forKey: "book.style") ?? "") ?? .even
        rate = d.object(forKey: "book.rate") as? Double ?? 1.0
        pauseSentence = d.object(forKey: "book.pauseS") as? Double ?? 0.25
        pauseParagraph = d.object(forKey: "book.pauseP") as? Double ?? 0.6
        aheadMinutes = d.object(forKey: "book.ahead") as? Int ?? 3
        fontSize = d.object(forKey: "book.font") as? Double ?? 19
    }

    static let rates: [Double] = [0.8, 0.9, 1.0, 1.1, 1.2, 1.3, 1.5, 1.75, 2.0]

    /// Giọng sẽ dùng: giọng đã chọn ở tab Sách, nếu chưa chọn thì giọng Piper của bước 3, rồi giọng đầu tiên.
    func resolvedVoice(_ list: [PiperVoice]) -> PiperVoice? {
        list.first { $0.name == voice } ?? list.first { $0.name == VoiceSettings.shared.piperVoice } ?? list.first
    }
}

@MainActor
final class BookPlayer: ObservableObject {
    static let shared = BookPlayer()

    @Published private(set) var book: BookMeta? = nil
    @Published private(set) var sentences: [String] = []
    @Published private(set) var paragraphEnds: [Bool] = []
    @Published private(set) var current = 0 {
        didSet {
            if let b = book, b.chapterIndex(of: current) != b.chapterIndex(of: oldValue) { autoCastAI() }
        }
    }
    @Published private(set) var playing = false
    @Published private(set) var waiting = false
    @Published private(set) var loadingVoice = false
    @Published private(set) var bufferedSeconds = 0.0
    @Published private(set) var voiceTitle = ""
    @Published var sleepEnd: Date? = nil
    @Published var sleepChapter = false
    @Published var message: String? = nil
    @Published var errorText: String? = nil
    /// Nhân vật và lời thoại của sách đang mở (nil: chưa phân tích xong).
    @Published private(set) var cast: BookCast? = nil
    @Published private(set) var analyzing = false
    private var castDirty = false
    /// Tự nhờ AI xác định người nói cho chương đang nghe và chương sau (cho mọi sách).
    @Published var castAIAuto = UserDefaults.standard.bool(forKey: "book.castAIAuto") {
        didSet {
            UserDefaults.standard.set(castAIAuto, forKey: "book.castAIAuto")
            if castAIAuto { autoCastAI() }
        }
    }
    /// Chương đang chờ AI trả lời.
    @Published private(set) var castAIBusy: Set<Int> = []
    @Published var castAIError: String? = nil
    /// Tô màu lời thoại theo nam/nữ trong trang đọc (mặc định bật).
    @Published var colorTalk = UserDefaults.standard.object(forKey: "book.colorTalk") as? Bool ?? true {
        didSet { UserDefaults.standard.set(colorTalk, forKey: "book.colorTalk") }
    }
    /// Đang nhờ AI đọc cả sách: số phần đã xong / tổng số phần.
    @Published private(set) var castScan: (done: Int, total: Int)? = nil
    /// Giọng nhân vật đã nạp (ngoài giọng dẫn chuyện), giữ tối đa 2 để đỡ tốn bộ nhớ.
    private var castModels: [String: PiperModel] = [:]
    private var castOrder: [String] = []

    private let settings = BookSettings.shared
    private let engine = AVAudioEngine()
    private let node = AVAudioPlayerNode()
    private let pitch = AVAudioUnitTimePitch()
    private var engineReady = false
    private var model: PiperModel? = nil
    private var modelKey = ""
    private var speaker = 0
    private var rules = TTSRules()
    private var gen = 0
    private var next = 0
    /// Câu đã đọc ra âm thanh, đang chờ phát. offset: số mẫu bỏ qua ở đầu (sau khi tua).
    private struct Clip { let index: Int; let pcm: [Float]; var offset: Int = 0
        var frames: Int { pcm.count - offset }
        var seconds: Double { Double(frames) / AudioTools.sampleRate }
        var fullSeconds: Double { Double(pcm.count) / AudioTools.sampleRate }
    }
    private var queue: [Clip] = []
    /// Vài câu vừa nghe xong (khoảng 40 giây) để tua lùi không phải đọc lại.
    private var history: [Clip] = []
    /// Lượt phát: đổi mỗi lần xếp lại hàng phát (tua), để bỏ qua báo "đã phát xong" cũ.
    private var playGen = 0
    /// Số mẫu đã phát xong kể từ khi xếp lại hàng phát.
    private var segStart: Int64 = 0
    private var pausedSample: Int64? = nil
    private var synthTask: Task<Void, Never>? = nil
    private var sleepLimit: Int? = nil
    private var lastSave = Date.distantPast
    private var sleepTimer: Timer? = nil
    private var samplePlayer: AVAudioPlayer? = nil
    private var saveTimer: Timer? = nil
    /// Giây cần bỏ qua ở đầu câu đang đọc khi mở lại sách (nghe tiếp đúng chỗ đã dừng).
    private var resumeOffset = 0.0
    /// Sách đang mở lần trước (để tắt hẳn app rồi mở lại vẫn vào đúng sách).
    static let lastOpenKey = "book.lastOpen"
    private(set) var errors = 0

    private init() {
        engine.attach(node)
        engine.attach(pitch)
        engine.connect(node, to: pitch, format: AudioTools.monoFormat)
        engine.connect(pitch, to: engine.mainMixerNode, format: AudioTools.monoFormat)
        pitch.rate = Float(settings.rate)
        let nc = NotificationCenter.default
        nc.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] n in
            let raw = n.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            let opts = n.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
            Task { @MainActor in self?.interruption(raw, options: opts) }
        }
        nc.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { [weak self] n in
            let raw = n.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
            Task { @MainActor in
                // Rút tai nghe: tạm dừng như các app nghe sách khác.
                if raw == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue { self?.pause() }
            }
        }
        nc.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.engineChanged() }
        }
        // App vào nền, bị tắt: ghi chỗ đang nghe xuống máy ngay.
        for name in [UIApplication.willResignActiveNotification, UIApplication.didEnterBackgroundNotification,
                     UIApplication.willTerminateNotification] {
            nc.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.savePosition(force: true) }
            }
        }
        setupRemote()
    }

    // MARK: - Mở, đóng sách

    func open(_ meta: BookMeta) async {
        // Đang mở sách khác: ghi chỗ đang nghe của sách đó trước.
        if book != nil { savePosition(force: true) }
        stopAll()
        do {
            let c = try await BookLibrary.shared.content(meta.id)
            let saved = BookLibrary.shared.meta(meta.id) ?? meta
            sentences = c.sentences
            paragraphEnds = c.paragraphFlags()
            book = saved
            let pos = min(max(0, saved.position), max(0, c.sentences.count - 1))
            current = pos
            next = pos
            resumeOffset = pos == saved.position ? (saved.offset ?? 0) : 0
            UserDefaults.standard.set(saved.id, forKey: Self.lastOpenKey)
            updateNowPlaying()
            loadCast(saved.id)
        } catch {
            errorText = "Không mở được sách: \(error.localizedDescription)"
        }
    }

    func close() {
        savePosition(force: true)
        UserDefaults.standard.removeObject(forKey: Self.lastOpenKey)
        stopAll()
        book = nil
        sentences = []
        paragraphEnds = []
        cast = nil
        castModels = [:]
        castOrder = []
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    }

    /// Mở lại sách đang nghe dở lần trước (khi app vừa mở lại sau khi bị tắt hẳn). Không tự đọc.
    func restoreLastBook() async {
        guard book == nil, let id = UserDefaults.standard.string(forKey: Self.lastOpenKey),
              let m = BookLibrary.shared.meta(id) else { return }
        await open(m)
    }

    private func stopAll() {
        saveTimer?.invalidate()
        saveTimer = nil
        playing = false
        waiting = false
        resetQueue(at: current)
        if engine.isRunning { engine.pause() }
    }

    // MARK: - Đọc

    func toggle() { playing ? pause() : play() }

    func play() {
        guard book != nil, !sentences.isEmpty else { return }
        if current >= sentences.count - 1 && next >= sentences.count && queue.isEmpty { jump(to: 0) }
        Task { await start() }
    }

    private func start() async {
        do {
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio)
            try AVAudioSession.sharedInstance().setActive(true)
        } catch {
            errorText = "Không mở được loa: \(error.localizedDescription)"
            return
        }
        do { try await ensureModel() } catch {
            errorText = error.localizedDescription
            return
        }
        rules = VoiceSettings.shared.rules
        do {
            if !engine.isRunning { engine.prepare(); try engine.start() }
        } catch {
            errorText = "Không phát được âm thanh: \(error.localizedDescription)"
            return
        }
        pitch.rate = Float(settings.rate)
        pausedSample = nil
        playing = true
        message = nil
        node.play()
        if queue.isEmpty { waiting = true }
        pump()
        updateNowPlaying()
        startSleepTimer()
        // Đang nghe: ghi chỗ đang nghe mỗi 2 giây (kể cả khi khóa màn hình).
        saveTimer?.invalidate()
        saveTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.playing else { return }
                self.savePosition(force: true)
            }
        }
    }

    func pause() {
        guard playing || waiting else { return }
        pausedSample = nodeSample()
        playing = false
        waiting = false
        node.pause()
        saveTimer?.invalidate()
        saveTimer = nil
        savePosition(force: true)
        updateNowPlaying()
    }

    /// Nhảy tới câu i (chạm vào câu, câu trước/sau, đổi chương).
    func jump(to i: Int, play wantPlay: Bool? = nil) {
        guard !sentences.isEmpty else { return }
        let target = max(0, min(sentences.count - 1, i))
        let was = playing
        resetQueue(at: target)
        current = target
        savePosition(force: true)
        updateNowPlaying()
        if wantPlay ?? was {
            if was && engine.isRunning { node.play(); waiting = true; pump() } else { play() }
        }
    }

    func previous() { jump(to: current - 1) }
    func nextSentence() { jump(to: current + 1) }

    func setRate(_ r: Double) {
        settings.rate = r
        pitch.rate = Float(r)
        updateNowPlaying()
    }

    /// Đổi giọng, cách đọc, khoảng nghỉ hoặc quy tắc đọc: đọc lại từ câu đang nghe.
    func settingsChanged() {
        rules = VoiceSettings.shared.rules
        let list = PiperVoiceStore.list()
        if let v = settings.resolvedVoice(list), modelKey != key(v) { model = nil }
        castModels = [:]
        castOrder = []
        if book != nil { jump(to: current) }
    }

    private func resetQueue(at i: Int) {
        gen += 1
        synthTask?.cancel()
        synthTask = nil
        playGen += 1
        node.stop()
        queue = []
        history = []
        segStart = 0
        pausedSample = nil
        bufferedSeconds = 0
        resumeOffset = 0
        next = i
        sleepLimit = sleepChapter ? chapterEnd(after: i) : nil
    }

    private func chapterEnd(after i: Int) -> Int? {
        guard let b = book else { return nil }
        let r = b.chapterRange(b.chapterIndex(of: i))
        return r.upperBound < sentences.count ? r.upperBound : nil
    }

    // MARK: - Giọng

    private func key(_ v: PiperVoice) -> String { "\(v.folder.path)|\(settings.style.rawValue)" }

    private func noise(for v: PiperVoice) -> (Float, Float) {
        switch settings.style {
        case .even: return (0.4, 0.5)
        case .expressive: return (0.8, 0.9)
        case .voice:
            var ns: Float = 0.667, nw: Float = 0.8
            if let d = try? Data(contentsOf: v.config),
               let obj = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
               let inf = obj["inference"] as? [String: Any] {
                if let x = inf["noise_scale"] as? NSNumber { ns = x.floatValue }
                if let x = inf["noise_w"] as? NSNumber { nw = x.floatValue }
            }
            return (ns, nw)
        }
    }

    private func ensureModel() async throws {
        let list = PiperVoiceStore.list()
        guard PiperSupport.available else {
            throw AudioError.message("Bản app này chưa kèm thư viện Piper nên chưa đọc sách được.")
        }
        guard let v = settings.resolvedVoice(list) else {
            throw AudioError.message("Chưa có giọng Piper. Bấm nút giọng đọc ở dưới để tải giọng Ban Mai hoặc Chiều Thanh (cần mạng một lần).")
        }
        speaker = v.speakers.isEmpty ? 0 : min(max(0, settings.speaker), v.speakers.count - 1)
        voiceTitle = v.name.replacingOccurrences(of: "vi_VN-", with: "").replacingOccurrences(of: "-medium", with: "")
        let k = key(v)
        if model != nil && modelKey == k { return }
        loadingVoice = true
        defer { loadingVoice = false }
        let n = noise(for: v)
        let threads = max(1, min(4, ProcessInfo.processInfo.activeProcessorCount))
        model = nil
        let m = try await Task.detached(priority: .userInitiated) {
            try PiperModel(voice: v, expressive: false, threads: threads, noise: n)
        }.value
        model = m
        modelKey = k
    }

    var currentModel: PiperModel? { model }
    var currentSpeaker: Int { speaker }
    func prepareNarrator() async throws { try await ensureModel() }

    func playSample(_ pcm: [Float]) throws {
        let url = AudioTools.tempURL("wav")
        try AudioTools.write(pcm, to: url)
        try AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio)
        try AVAudioSession.sharedInstance().setActive(true)
        let p = try AVAudioPlayer(contentsOf: url)
        p.enableRate = true
        p.rate = Float(settings.rate)
        samplePlayer = p
        p.play()
    }

    /// Nhả mô hình khi không đọc nữa để đỡ tốn bộ nhớ.
    func releaseVoice() {
        guard !playing else { return }
        model = nil
        modelKey = ""
        castModels = [:]
        castOrder = []
    }

    /// Đọc thử một câu ngắn bằng giọng và cách đọc đang chọn.
    func sample() {
        Task {
            do {
                if playing { pause() }
                try await ensureModel()
                guard let m = model else { return }
                let rules = VoiceSettings.shared.rules
                let pcm = try await m.generate(VNText.normalize("Xin chào, đây là giọng đọc bạn vừa chọn.", rules), speaker: speaker, speed: 1)
                let url = AudioTools.tempURL("wav")
                try AudioTools.write(pcm, to: url)
                try AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio)
                try AVAudioSession.sharedInstance().setActive(true)
                let p = try AVAudioPlayer(contentsOf: url)
                p.enableRate = true
                p.rate = Float(settings.rate)
                samplePlayer = p
                p.play()
            } catch {
                errorText = error.localizedDescription
            }
        }
    }

    // MARK: - Đọc trước

    private var limitIndex: Int { sleepLimit ?? sentences.count }

    private func pump() {
        guard synthTask == nil, book != nil, model != nil else { return }
        guard next < limitIndex, bufferedSeconds < Double(settings.aheadMinutes) * 60 else { return }
        let g = gen
        synthTask = Task { [weak self] in
            await self?.synthLoop(g)
        }
    }

    private func synthLoop(_ g: Int) async {
        defer { if g == gen { synthTask = nil } }
        while g == gen, !Task.isCancelled, book != nil {
            guard next < limitIndex, bufferedSeconds < Double(settings.aheadMinutes) * 60 else { return }
            guard let m = model else { return }
            let i = next
            let text = VNText.normalize(sentences[i], rules)
            var pcm: [Float] = []
            if text.contains(where: { $0.isLetter || $0.isNumber }) {
                do {
                    if let segs = cast?.needsVoices(i) {
                        do {
                            pcm = try await synthCast(segs, narrator: m)
                        } catch is CancellationError {
                            return
                        } catch {
                            pcm = try await m.generate(text, speaker: speaker, speed: 1)
                        }
                    } else {
                        pcm = try await m.generate(text, speaker: speaker, speed: 1)
                    }
                } catch is CancellationError {
                    return
                } catch {
                    errors += 1
                }
            }
            guard g == gen else { return }
            let gap = paragraphEnds.indices.contains(i) && paragraphEnds[i] ? settings.pauseParagraph : settings.pauseSentence
            pcm.append(contentsOf: [Float](repeating: 0, count: Int(AudioTools.sampleRate * max(0.05, gap))))
            schedule(i, pcm)
            next += 1
        }
    }

    private func schedule(_ i: Int, _ pcm: [Float]) {
        var clip = Clip(index: i, pcm: pcm)
        if resumeOffset > 0, queue.isEmpty, history.isEmpty, i == current {
            // Mở lại sách: nghe tiếp từ chỗ đã dừng trong câu (lùi 1 giây cho dễ theo).
            let skip = Int(max(0, resumeOffset - 1) * AudioTools.sampleRate)
            clip.offset = min(skip, max(0, pcm.count - 1))
        }
        resumeOffset = 0
        queue.append(clip)
        bufferedSeconds += clip.seconds
        waiting = false
        enqueue(clip)
    }

    /// Đưa một câu vào máy phát (từ vị trí offset của câu).
    private func enqueue(_ clip: Clip) {
        let n = clip.frames
        guard n > 0, let buf = AVAudioPCMBuffer(pcmFormat: AudioTools.monoFormat, frameCapacity: AVAudioFrameCount(n)) else { return }
        buf.frameLength = AVAudioFrameCount(n)
        clip.pcm.withUnsafeBufferPointer { src in
            buf.floatChannelData![0].update(from: src.baseAddress! + clip.offset, count: n)
        }
        let i = clip.index
        let pg = playGen
        node.scheduleBuffer(buf, completionCallbackType: .dataPlayedBack) { [weak self] _ in
            Task { @MainActor in self?.finished(i, playGen: pg) }
        }
    }

    /// Vị trí phát hiện tại (mẫu) tính từ lúc xếp lại hàng phát.
    private func nodeSample() -> Int64 {
        if let p = pausedSample { return p }
        guard let t = node.lastRenderTime, let pt = node.playerTime(forNodeTime: t) else { return segStart }
        return max(segStart, pt.sampleTime)
    }

    /// Vị trí trong câu đang phát (giây), dùng cho phần tự kiểm tra.
    func positionInSentence() -> Double {
        guard let c = queue.first else { return 0 }
        return Double(c.offset + max(0, Int(nodeSample() - segStart))) / AudioTools.sampleRate
    }

    /// Tua lùi (âm) hoặc tua tới (dương) theo giây của giọng đọc.
    func skip(seconds d: Double) {
        guard book != nil, !sentences.isEmpty else { return }
        let sr = AudioTools.sampleRate
        // Vị trí trong câu đang phát, tính từ đầu câu.
        var clips = history + queue
        var k = history.count
        var pos: Int
        if queue.isEmpty {
            // Chưa có âm thanh của câu hiện tại: chỉ lùi được bằng cách về câu trước.
            if d < 0 { jump(to: current - 1) } else { jump(to: current + 1) }
            return
        }
        let inClip = Int(nodeSample() - segStart)
        pos = min(queue[0].pcm.count, queue[0].offset + max(0, inClip))
        var target = pos + Int(d * sr)
        if target < 0 {
            while target < 0 && k > 0 {
                k -= 1
                target += clips[k].pcm.count
            }
            if target < 0 {
                // Hết phần đã nghe gần đây: về đầu câu trước (đọc lại).
                if clips[k].index > 0 && clips[k].index == current && pos < Int(0.6 * sr) {
                    jump(to: current - 1); return
                }
                target = 0
            }
        } else {
            while k < clips.count && target >= clips[k].pcm.count {
                target -= clips[k].pcm.count
                k += 1
            }
            if k >= clips.count {
                // Vượt quá phần đã chuẩn bị: sang câu kế tiếp chưa đọc.
                jump(to: min(sentences.count - 1, next)); return
            }
        }
        for j in clips.indices { clips[j].offset = 0 }
        clips[k].offset = target
        let was = playing
        playGen += 1
        node.stop()
        segStart = 0
        history = Array(clips[..<k])
        queue = Array(clips[k...])
        bufferedSeconds = queue.reduce(0) { $0 + $1.seconds }
        for c in queue { enqueue(c) }
        current = queue[0].index
        if was { node.play(); pausedSample = nil } else { pausedSample = 0 }
        savePosition(force: true)
        updateNowPlaying()
        pump()
    }

    /// Bỏ các câu đã đọc sẵn phía sau câu đang phát rồi đọc lại (giọng nhân vật vừa đổi).
    /// Câu đang phát nghe tiếp đúng chỗ; đang dừng thì đọc lại cả câu đang nghe.
    func refreshAhead() {
        guard book != nil, !sentences.isEmpty else { return }
        guard playing, var head = queue.first else { jump(to: current); return }
        head.offset = min(head.pcm.count, head.offset + max(0, Int(nodeSample() - segStart)))
        gen += 1
        synthTask?.cancel()
        synthTask = nil
        playGen += 1
        node.stop()
        segStart = 0
        pausedSample = nil
        queue = [head]
        bufferedSeconds = head.seconds
        next = head.index + 1
        enqueue(head)
        node.play()
        pump()
    }

    private func finished(_ i: Int, playGen pg: Int) {
        guard pg == playGen, let k = queue.firstIndex(where: { $0.index == i }) else { return }
        bufferedSeconds = max(0, bufferedSeconds - queue[k].seconds)
        segStart += Int64(queue[k].frames)
        var done = queue.remove(at: k)
        done.offset = 0
        history.append(done)
        var kept = history.reduce(0.0) { $0 + $1.fullSeconds }
        while kept > 40, history.count > 1 { kept -= history.removeFirst().fullSeconds }
        current = min(sentences.count - 1, queue.first?.index ?? next)
        savePosition(force: false)
        if let limit = sleepLimit, i + 1 >= limit {
            sleepNow(goTo: limit)
            return
        }
        if let end = sleepEnd, Date() >= end { sleepNow(goTo: nil); return }
        if queue.isEmpty && next >= sentences.count {
            playing = false
            waiting = false
            current = sentences.count - 1
            savePosition(force: true)
            message = "Đã đọc hết sách."
            updateNowPlaying()
            return
        }
        if queue.isEmpty && playing { waiting = true }
        updateNowPlaying()
        pump()
    }

    // MARK: - Hẹn giờ tắt

    /// minutes: 0 = tắt hẹn giờ, -1 = hết chương này.
    func setSleep(minutes: Int) {
        sleepChapter = minutes < 0
        sleepEnd = minutes > 0 ? Date().addingTimeInterval(Double(minutes) * 60) : nil
        sleepLimit = sleepChapter ? chapterEnd(after: current) : nil
        if sleepChapter, let limit = sleepLimit, next > limit {
            // Đã đọc trước sang chương sau: bỏ phần đó, đọc lại từ câu đang nghe.
            jump(to: current)
        }
        startSleepTimer()
        if playing { pump() }
    }

    private func startSleepTimer() {
        sleepTimer?.invalidate()
        guard sleepEnd != nil else { return }
        sleepTimer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, let end = self.sleepEnd else { return }
                if Date() >= end, self.playing { self.sleepNow(goTo: nil) }
                self.objectWillChange.send()
            }
        }
    }

    private func sleepNow(goTo index: Int?) {
        pause()
        sleepEnd = nil
        sleepChapter = false
        sleepTimer?.invalidate()
        if let index { jump(to: index) } else { sleepLimit = nil }
        message = "Đã tạm dừng theo hẹn giờ."
    }

    // MARK: - Lưu vị trí, màn hình khóa

    private func savePosition(force: Bool) {
        guard let b = book else { return }
        if force || Date().timeIntervalSince(lastSave) > 2 {
            lastSave = Date()
            // Chỗ trong câu: phần đã nghe của câu đang phát; chưa có âm thanh thì giữ chỗ đang chờ mở lại.
            let off = queue.first?.index == current ? positionInSentence() : resumeOffset
            BookLibrary.shared.savePosition(b.id, current, offset: off)
            if let m = BookLibrary.shared.meta(b.id) { book = m }
        }
    }

    func chapterTitle(_ i: Int) -> String {
        guard let b = book, !b.chapters.isEmpty else { return "" }
        return b.chapters[b.chapterIndex(of: i)].title
    }

    private func updateNowPlaying() {
        guard let b = book else { return }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: chapterTitle(current),
            MPMediaItemPropertyArtist: b.title,
            MPMediaItemPropertyAlbumTitle: "Sách · ENT Subtitle Studio",
            MPNowPlayingInfoPropertyPlaybackRate: playing ? settings.rate : 0.0,
        ]
        if b.count > 0 { info[MPNowPlayingInfoPropertyPlaybackProgress] = b.progress }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    private func setupRemote() {
        let c = MPRemoteCommandCenter.shared()
        c.playCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.play() }
            return .success
        }
        c.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.pause() }
            return .success
        }
        c.togglePlayPauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.toggle() }
            return .success
        }
        c.skipBackwardCommand.preferredIntervals = [5]
        c.skipForwardCommand.preferredIntervals = [5]
        c.skipBackwardCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.skip(seconds: -5) }
            return .success
        }
        c.skipForwardCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.skip(seconds: 5) }
            return .success
        }
        c.nextTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.nextSentence() }
            return .success
        }
        c.previousTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.previous() }
            return .success
        }
    }

    private func interruption(_ raw: UInt?, options: UInt) {
        guard let raw, let type = AVAudioSession.InterruptionType(rawValue: raw) else { return }
        if type == .began {
            if playing { playing = false; waiting = false; savePosition(force: true); updateNowPlaying(); resumeAfterInterruption = true }
        } else if type == .ended {
            let should = AVAudioSession.InterruptionOptions(rawValue: options).contains(.shouldResume)
            if should && resumeAfterInterruption { jump(to: current, play: true) }
            resumeAfterInterruption = false
        }
    }
    private var resumeAfterInterruption = false

    private func engineChanged() {
        // Đổi loa/tai nghe làm bộ phát dừng: đọc lại từ câu đang nghe.
        let was = playing
        playing = false
        resetQueue(at: current)
        if was { play() }
    }

    // MARK: - Từ lạ

    /// Các từ không phải âm tiết tiếng Việt (tiếng nước ngoài, chữ viết tắt) để thêm cách đọc.
    nonisolated static func unknownWords(_ sentences: [String], rules: TTSRules) -> [(word: String, count: Int)] {
        var counts: [String: Int] = [:]
        let known = Set(rules.pronunciation.keys.map { $0.lowercased() })
        let syllable = RegexKit.make("^(ngh|ng|gh|gi|kh|nh|ph|th|tr|ch|qu|[bcdđghklmnprstvx])?([aăâeêioôơuưy]{1,3})(ng|nh|ch|[cmnpt])?$")
        for s in sentences {
            for raw in s.split(whereSeparator: { !($0.isLetter || $0.isNumber) }) {
                let w = String(raw)
                guard w.contains(where: { $0.isLetter }), !w.allSatisfy({ $0.isNumber }) else { continue }
                if known.contains(w.lowercased()) { continue }
                let lettersOnly = w.allSatisfy { $0.isLetter }
                let isAcronym = lettersOnly && w.count >= 2 && w == w.uppercased() && w != w.lowercased()
                var foreign = !lettersOnly
                if lettersOnly && !isAcronym {
                    let base = stripTones(w.lowercased())
                    let ns = base as NSString
                    foreign = syllable?.firstMatch(in: base, range: NSRange(location: 0, length: ns.length)) == nil
                }
                if isAcronym || foreign { counts[w, default: 0] += 1 }
            }
        }
        let list: [(word: String, count: Int)] = counts.map { (word: $0.key, count: $0.value) }
        let sortedList = list.sorted { a, b in a.count != b.count ? a.count > b.count : a.word < b.word }
        return Array(sortedList.prefix(300))
    }

    /// Bỏ dấu thanh (giữ mũ, trăng, móc): "người" → "ngươi".
    nonisolated static func stripTones(_ s: String) -> String {
        let tones: Set<UInt32> = [0x300, 0x301, 0x303, 0x309, 0x323]
        let scalars = s.decomposedStringWithCanonicalMapping.unicodeScalars.filter { !tones.contains($0.value) }
        return String(String.UnicodeScalarView(scalars)).precomposedStringWithCanonicalMapping
    }
}


// MARK: - Giọng theo nhân vật

extension BookPlayer {
    /// Nạp kết quả đã lưu; sách chưa phân tích thì tìm lời thoại ngay trên máy (chạy nền).
    func loadCast(_ id: String) {
        cast = nil
        castDirty = false
        if let c = BookCastStore.load(id) { cast = c; autoCastAI(); return }
        let s = sentences, p = paragraphEnds
        analyzing = true
        Task {
            let c = await Task.detached(priority: .utility) {
                DialogueAnalyzer.analyze(sentences: s, paragraphEnds: p, range: 0..<s.count, into: BookCast())
            }.value
            BookCastStore.save(c, id: id)
            analyzing = false
            guard book?.id == id else { return }
            cast = c
            autoCastAI()
        }
    }

    /// Phân tích lại một chương (giữ giọng đã chọn và câu bạn đã tự chọn người nói).
    func reanalyze(chapter k: Int) {
        guard let b = book, let c = cast else { return }
        let r = b.chapterRange(k)
        let s = sentences, p = paragraphEnds
        analyzing = true
        Task {
            var out = await Task.detached(priority: .userInitiated) {
                DialogueAnalyzer.analyze(sentences: s, paragraphEnds: p, range: r, into: c)
            }.value
            out.aiChapters.remove(k)
            analyzing = false
            guard book?.id == b.id else { return }
            cast = out
            castDirty = true
            BookCastStore.save(out, id: b.id)
        }
    }

    /// Sửa danh sách nhân vật; đọc lại theo giọng mới khi đóng bảng nhân vật.
    func editCast(_ change: (inout BookCast) -> Void) {
        guard var c = cast, let id = book?.id else { return }
        change(&c)
        c.recount()
        cast = c
        castDirty = true
        BookCastStore.save(c, id: id)
    }

    func applyCastChanges() {
        guard castDirty else { return }
        castDirty = false
        if book != nil { refreshAhead() }
    }

    /// Kế hoạch nhờ AI cho một chương (để báo số token trước khi gửi).
    func aiPlan(chapter k: Int, all: Bool = true) -> CastAI.Plan? {
        guard let b = book, let c = cast, b.chapters.indices.contains(k) else { return nil }
        return CastAI.plan(chapter: k, range: b.chapterRange(k), sentences: sentences, paragraphEnds: paragraphEnds,
                           cast: c, all: all)
    }

    /// Gửi cho AI và ghi kết quả vào bản nhân vật mới nhất (giữ những gì bạn sửa trong lúc chờ).
    func runAI(_ plan: CastAI.Plan) async throws -> Int {
        guard let id = book?.id else { return 0 }
        castAIBusy.insert(plan.chapter)
        defer { castAIBusy.remove(plan.chapter) }
        let results = plan.batches.isEmpty ? [] : try await CastAI.fetch(plan)
        if !plan.batches.isEmpty && results.isEmpty {
            throw AudioError.message("AI trả lời không đúng dạng. Thử lại, hoặc đổi model ở bước 2.")
        }
        guard book?.id == id, var c = cast else { return 0 }
        let n = CastAI.apply(results, chapter: plan.chapter, cast: &c)
        cast = c
        castDirty = true
        castAIError = nil
        BookCastStore.save(c, id: id)
        return n
    }

    /// Kế hoạch nhờ AI đọc cả sách để lập danh sách nhân vật (báo token trước).
    func scanPlan() -> CastAI.ScanPlan? {
        guard book != nil, let c = cast else { return nil }
        return CastAI.scanPlan(sentences: sentences, paragraphEnds: paragraphEnds, cast: c)
    }

    /// Kế hoạch nhờ AI soạn mô tả truyện (báo token trước).
    func storyPlan() -> CastAI.StoryPlan? {
        guard let b = book, let c = cast else { return nil }
        return CastAI.storyPlan(title: b.title, chapters: b.chapters.map(\.title), sentences: sentences, cast: c)
    }

    /// Lưu mô tả truyện (gửi kèm mọi lần nhờ AI sau này).
    func setStory(_ text: String) {
        let t = String(text.prefix(BookCast.maxStory))
        guard var c = cast, let id = book?.id, (c.story ?? "") != t else { return }
        c.story = t
        cast = c
        BookCastStore.save(c, id: id)
    }

    /// AI đọc cả sách: tìm mọi nhân vật, giới tính và các cách gọi khác; các chương nhờ AI sau đó dùng chung danh sách này.
    func runScan(_ plan: CastAI.ScanPlan) async throws {
        guard let id = book?.id, castScan == nil, let c0 = cast else { return }
        castScan = (0, plan.batches.count)
        defer { castScan = nil }
        let start = c0.characters.filter { $0.fromScan == true }
            .map { CastAI.ScanChar(name: $0.name, gender: $0.gender.rawValue, aliases: $0.aliases ?? []) }
        let list = try await CastAI.scan(plan, start: start, story: c0.storyHeader) { n in
            if book?.id == id { castScan = (n, plan.batches.count) }
        }
        guard book?.id == id, var c = cast else { return }
        CastAI.applyScan(list, sentences: sentences, cast: &c)
        cast = c
        castDirty = true
        castAIError = nil
        BookCastStore.save(c, id: id)
    }

    /// Tự nhờ AI cho chương đang nghe rồi chương sau, nếu đã bật và có khóa API. Không mạng hoặc không khóa
    /// thì giữ kết quả máy tự đoán.
    func autoCastAI() {
        guard castAIAuto, let b = book, let c = cast, c.enabled, CastAI.hasKey else { return }
        let k = b.chapterIndex(of: current)
        let todo = [k, k + 1].filter { b.chapters.indices.contains($0) && !c.aiChapters.contains($0) && !castAIBusy.contains($0) }
        guard !todo.isEmpty else { return }
        let id = b.id
        Task {
            for ch in todo {
                guard book?.id == id, cast?.aiChapters.contains(ch) == false, !castAIBusy.contains(ch),
                      let p = aiPlan(chapter: ch) else { continue }
                do {
                    _ = try await runAI(p)
                    // Đổi giọng cả những câu đã đọc sẵn; câu đang phát nghe tiếp bình thường.
                    if book?.id == id, ch == b.chapterIndex(of: current) || ch == b.chapterIndex(of: next) { applyCastChanges() }
                } catch let f as ProviderFailure {
                    castAIError = f.message
                    return
                } catch {
                    castAIError = error.localizedDescription
                    return
                }
            }
        }
    }

    /// Chọn người nói cho các lời thoại của một câu.
    func assignSpeaker(sentence i: Int, who: String?, gender: CastGender?) {
        editCast { c in
            guard var segs = c.segments[i] else { return }
            for k in segs.indices where segs[k].talk {
                segs[k].who = who
                segs[k].gender = who == nil ? gender : nil
                segs[k].sure = true
                segs[k].manual = true
            }
            c.segments[i] = segs
        }
        applyCastChanges()
    }

    /// Đổi người nói cho câu này và mọi câu sau của cùng người đó: cả phần còn lại của sách nếu người cũ
    /// có tên, chỉ phần còn lại của chương nếu người cũ chưa rõ tên. Trả về số câu đã đổi.
    @discardableResult
    func assignSpeakerFrom(sentence i: Int, who: String?, gender: CastGender?) -> Int {
        guard let c0 = cast, let old = c0.segments[i]?.first(where: { $0.talk }) else { return 0 }
        let end: Int
        if old.who != nil { end = sentences.count } else { end = book?.chapterRange(book?.chapterIndex(of: i) ?? 0).upperBound ?? sentences.count }
        var n = 0
        editCast { c in
            for j in c.segments.keys where j >= i && j < end {
                guard var segs = c.segments[j] else { continue }
                var hit = false
                for k in segs.indices where segs[k].talk {
                    let same = old.who != nil ? segs[k].who == old.who
                        : (segs[k].who == nil && segs[k].gender == old.gender)
                    // Câu sau bạn đã tự chọn thì giữ; câu đang nhấn luôn đổi.
                    guard same, j == i || !segs[k].manual else { continue }
                    segs[k].who = who
                    segs[k].gender = who == nil ? gender : nil
                    segs[k].sure = true
                    segs[k].manual = true
                    hit = true
                }
                if hit { c.segments[j] = segs; n += 1 }
            }
        }
        applyCastChanges()
        return n
    }

    func isTalk(_ i: Int) -> Bool { cast?.segments[i]?.contains { $0.talk } ?? false }

    /// Câu có tô màu lời thoại: lời thoại nam màu xanh, nữ màu hồng, lời dẫn giữ màu chữ thường.
    func coloredSentence(_ i: Int) -> AttributedString? {
        guard colorTalk, let c = cast, c.enabled, let segs = c.segments[i], sentences.indices.contains(i) else { return nil }
        let str = sentences[i]
        var a = AttributedString(str)
        var from = str.startIndex
        var any = false
        for seg in segs {
            let t = seg.text.trimmingCharacters(in: .whitespaces)
            guard !t.isEmpty, let r = str.range(of: t, range: from..<str.endIndex) else { continue }
            from = r.upperBound
            guard seg.talk else { continue }
            let g = c.character(seg.who)?.gender ?? seg.gender ?? .unknown
            guard g != .unknown, let ar = Range(r, in: a) else { continue }
            a[ar][AttributeScopes.SwiftUIAttributes.ForegroundColorAttribute.self] = g == .male ? BookPlayer.maleColor : BookPlayer.femaleColor
            any = true
        }
        return any ? a : nil
    }

    static let maleColor: Color = Color(red: 0.30, green: 0.58, blue: 1.0)
    static let femaleColor: Color = Color(red: 0.96, green: 0.42, blue: 0.68)

    /// Giọng Piper (và người đọc) cho một giọng nhân vật; nil = dùng giọng dẫn chuyện.
    private func castModel(_ ref: CastVoice) async throws -> (PiperModel, Int)? {
        guard !ref.voice.isEmpty else { return nil }
        let list = PiperVoiceStore.list()
        guard let v = list.first(where: { $0.name == ref.voice }) else { return nil }
        let spk = v.speakers.isEmpty ? 0 : min(max(0, ref.speaker), v.speakers.count - 1)
        if let narr = settings.resolvedVoice(list), narr.name == v.name, let m = model { return (m, spk) }
        let k = "\(v.folder.path)|\(settings.style.rawValue)"
        if let m = castModels[k] {
            castOrder.removeAll { $0 == k }
            castOrder.append(k)
            return (m, spk)
        }
        let n = castNoise(v)
        let threads = max(1, min(4, ProcessInfo.processInfo.activeProcessorCount))
        let m = try await Task.detached(priority: .userInitiated) {
            try PiperModel(voice: v, expressive: false, threads: threads, noise: n)
        }.value
        castModels[k] = m
        castOrder.append(k)
        while castOrder.count > 2 { castModels[castOrder.removeFirst()] = nil }
        return (m, spk)
    }

    private func castNoise(_ v: PiperVoice) -> (Float, Float) {
        switch settings.style {
        case .even: return (0.4, 0.5)
        case .expressive: return (0.8, 0.9)
        case .voice: return (0.667, 0.8)
        }
    }

    /// Đọc một câu nhiều giọng: từng khúc bằng giọng của người nói, nối lại.
    fileprivate func synthCast(_ segs: [CastSegment], narrator m: PiperModel) async throws -> [Float] {
        let rules = VoiceSettings.shared.rules
        var out: [Float] = []
        let gap = [Float](repeating: 0, count: Int(AudioTools.sampleRate * 0.12))
        for s in segs {
            let t = VNText.normalize(s.text, rules)
            guard t.contains(where: { $0.isLetter || $0.isNumber }) else { continue }
            let ref = cast?.voice(for: s)
            let pcm = try await speak(t, ref: ref, narrator: m)
            if pcm.isEmpty { continue }
            if !out.isEmpty { out += gap }
            out += pcm
        }
        return out
    }

    private func speak(_ text: String, ref: CastVoice?, narrator m: PiperModel) async throws -> [Float] {
        var pcm: [Float]
        if let ref, let pair = try await castModel(ref) {
            pcm = try await pair.0.generate(text, speaker: pair.1, speed: 1)
        } else {
            pcm = try await m.generate(text, speaker: currentSpeaker, speed: 1)
        }
        if let ref, ref.pitch != 0 {
            let p = pcm, st = ref.pitch
            pcm = (try? await Task.detached(priority: .userInitiated) { try PitchShift.apply(p, semitones: st) }.value) ?? pcm
        }
        return pcm
    }

    /// Nghe thử giọng của một nhân vật (hoặc giọng mặc định nam/nữ).
    func sampleVoice(_ ref: CastVoice?, text: String) {
        Task {
            do {
                if playing { pause() }
                try await prepareNarrator()
                guard let m = currentModel else { return }
                let rules = VoiceSettings.shared.rules
                let line = String(text.prefix(160))
                let pcm = try await speak(VNText.normalize(line, rules), ref: ref, narrator: m)
                try playSample(pcm)
            } catch {
                errorText = error.localizedDescription
            }
        }
    }
}
