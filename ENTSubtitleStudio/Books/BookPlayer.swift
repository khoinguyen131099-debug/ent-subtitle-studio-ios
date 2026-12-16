// Tab Sách: đọc sách bằng giọng Piper ngay trên máy, đọc trước vài phút để nghe liền mạch,
// chạy tiếp khi khóa màn hình hoặc sang app khác, điều khiển được ở màn hình khóa.
import Foundation
import AVFoundation
import MediaPlayer
import UIKit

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
    @Published private(set) var current = 0
    @Published private(set) var playing = false
    @Published private(set) var waiting = false
    @Published private(set) var loadingVoice = false
    @Published private(set) var bufferedSeconds = 0.0
    @Published private(set) var voiceTitle = ""
    @Published var sleepEnd: Date? = nil
    @Published var sleepChapter = false
    @Published var message: String? = nil
    @Published var errorText: String? = nil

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
    private var queue: [(index: Int, seconds: Double)] = []
    private var synthTask: Task<Void, Never>? = nil
    private var sleepLimit: Int? = nil
    private var lastSave = Date.distantPast
    private var sleepTimer: Timer? = nil
    private var samplePlayer: AVAudioPlayer? = nil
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
        setupRemote()
    }

    // MARK: - Mở, đóng sách

    func open(_ meta: BookMeta) async {
        stopAll()
        do {
            let c = try await BookLibrary.shared.content(meta.id)
            sentences = c.sentences
            paragraphEnds = c.paragraphFlags()
            book = meta
            let pos = min(max(0, meta.position), max(0, c.sentences.count - 1))
            current = pos
            next = pos
            updateNowPlaying()
        } catch {
            errorText = "Không mở được sách: \(error.localizedDescription)"
        }
    }

    func close() {
        if let b = book { BookLibrary.shared.savePosition(b.id, current) }
        stopAll()
        book = nil
        sentences = []
        paragraphEnds = []
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    }

    private func stopAll() {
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
        playing = true
        message = nil
        node.play()
        if queue.isEmpty { waiting = true }
        pump()
        updateNowPlaying()
        startSleepTimer()
    }

    func pause() {
        guard playing || waiting else { return }
        playing = false
        waiting = false
        node.pause()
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
        if book != nil { jump(to: current) }
    }

    private func resetQueue(at i: Int) {
        gen += 1
        synthTask?.cancel()
        synthTask = nil
        node.stop()
        queue = []
        bufferedSeconds = 0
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

    /// Nhả mô hình khi không đọc nữa để đỡ tốn bộ nhớ.
    func releaseVoice() {
        guard !playing else { return }
        model = nil
        modelKey = ""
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
                    pcm = try await m.generate(text, speaker: speaker, speed: 1)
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
        guard let buf = AVAudioPCMBuffer(pcmFormat: AudioTools.monoFormat, frameCapacity: AVAudioFrameCount(pcm.count)) else { return }
        buf.frameLength = AVAudioFrameCount(pcm.count)
        pcm.withUnsafeBufferPointer { src in
            buf.floatChannelData![0].update(from: src.baseAddress!, count: pcm.count)
        }
        let secs = Double(pcm.count) / AudioTools.sampleRate
        queue.append((i, secs))
        bufferedSeconds += secs
        waiting = false
        let g = gen
        node.scheduleBuffer(buf, completionCallbackType: .dataPlayedBack) { [weak self] _ in
            Task { @MainActor in self?.finished(i, gen: g) }
        }
    }

    private func finished(_ i: Int, gen g: Int) {
        guard g == gen, let k = queue.firstIndex(where: { $0.index == i }) else { return }
        bufferedSeconds = max(0, bufferedSeconds - queue[k].seconds)
        queue.remove(at: k)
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
        if force || Date().timeIntervalSince(lastSave) > 4 {
            lastSave = Date()
            BookLibrary.shared.savePosition(b.id, current)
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
