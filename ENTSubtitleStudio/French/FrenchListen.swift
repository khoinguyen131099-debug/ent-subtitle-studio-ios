// Nghe lặp từng câu (#4), nghe chép dictée (#2) và luyện nói (#3) trên các đoạn thoại của Taxi 1! và Taxi 2!.
// Câu có mốc giờ (Nghe.json) phát đúng đoạn trong audio sách; câu chưa có mốc đọc bằng Piper.
import SwiftUI
import AVFoundation
import Speech

enum ListenMode: String, CaseIterable, Identifiable {
    case repeatLine, dictee, speak
    var id: String { rawValue }
    var title: String {
        switch self {
        case .repeatLine: return "Nghe lặp"
        case .dictee: return "Nghe chép"
        case .speak: return "Luyện nói"
        }
    }
}

// MARK: - Phát một câu

@MainActor
final class LinePlayer: NSObject, ObservableObject {
    static let shared = LinePlayer()
    @Published private(set) var playing = false
    private var player: AVAudioPlayer?
    private var loaded: URL?
    private var timer: Timer?
    private var finish: (() -> Void)?
    private var end: TimeInterval = 0

    /// Phát một câu. rate 0.75 là chậm. slow: dùng bản "Chậm" của sách nếu có.
    func play(_ t: FTrack, _ l: FLine, rate: Float, slow: Bool, done: (() -> Void)? = nil) {
        stop()
        finish = done
        if BookPlayer.shared.playing { BookPlayer.shared.pause() }
        let seg: FLine.Seg? = {
            if slow, let si = t.slowIndex, let s = l.segs.first(where: { $0.audio == si }) { return s }
            return l.segs.first(where: { $0.audio != t.slowIndex }) ?? l.segs.first
        }()
        guard let seg, let url = t.audioURL(seg.audio) else {
            // Câu chưa có mốc giờ: đọc bằng Piper (hoặc giọng máy), ước thời gian để biết lúc xong.
            if FrenchSpeech.shared.installed {
                FrenchSpeech.shared.speak(l.fr, rate: 0.95 * Double(rate))
            } else {
                FrenchSay.say(l.fr)
            }
            playing = true
            let est = max(1.2, Double(l.fr.count) / 13.0 / Double(rate)) + 0.6
            timer = Timer.scheduledTimer(withTimeInterval: est, repeats: false) { _ in
                Task { @MainActor in LinePlayer.shared.ended() }
            }
            return
        }
        do {
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio, options: [])
            try AVAudioSession.sharedInstance().setActive(true)
            if loaded != url || player == nil {
                let p = try AVAudioPlayer(contentsOf: url)
                p.enableRate = true
                p.prepareToPlay()
                player = p
                loaded = url
            }
            guard let p = player else { return }
            p.rate = rate
            p.currentTime = max(0, seg.t0)
            end = min(p.duration, seg.t1)
            p.play()
            playing = true
            timer = Timer.scheduledTimer(withTimeInterval: 0.04, repeats: true) { _ in
                Task { @MainActor in LinePlayer.shared.tick() }
            }
        } catch {
            FrenchSay.say(l.fr)
            ended()
        }
    }

    private func tick() {
        guard let p = player else { return }
        if !p.isPlaying || p.currentTime >= end { ended() }
    }

    private func ended() {
        timer?.invalidate(); timer = nil
        player?.pause()
        playing = false
        let f = finish
        finish = nil
        f?()
    }

    func stop() {
        timer?.invalidate(); timer = nil
        finish = nil
        player?.pause()
        FrenchSay.stop()
        playing = false
    }
}

// MARK: - Nhận dạng giọng nói tiếng Pháp

@MainActor
final class SpeakChecker: ObservableObject {
    @Published private(set) var listening = false
    @Published private(set) var heard = ""
    @Published var problem: String? = nil
    private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "fr-FR"))
    private let engine = AVAudioEngine()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var onDone: ((String) -> Void)?

    func start(onDone: @escaping (String) -> Void) {
        guard !listening else { return }
        problem = nil
        heard = ""
        self.onDone = onDone
        LinePlayer.shared.stop()
        SFSpeechRecognizer.requestAuthorization { status in
            Task { @MainActor in
                guard status == .authorized else {
                    self.problem = "Chưa cho phép nhận dạng giọng nói. Mở Cài đặt > ENT Subtitle Studio để bật."
                    return
                }
                AVAudioSession.sharedInstance().requestRecordPermission { ok in
                    Task { @MainActor in
                        if ok { self.begin() } else {
                            self.problem = "Chưa cho phép dùng micrô. Mở Cài đặt > ENT Subtitle Studio để bật Micrô."
                        }
                    }
                }
            }
        }
    }

    private func begin() {
        guard let recognizer, recognizer.isAvailable else {
            problem = "Máy chưa nhận dạng được tiếng Pháp lúc này. Thử lại khi có mạng."
            return
        }
        do {
            let s = AVAudioSession.sharedInstance()
            try s.setCategory(.playAndRecord, mode: .measurement, options: [.defaultToSpeaker, .duckOthers])
            try s.setActive(true, options: .notifyOthersOnDeactivation)
            let req = SFSpeechAudioBufferRecognitionRequest()
            req.shouldReportPartialResults = true
            if recognizer.supportsOnDeviceRecognition { req.requiresOnDeviceRecognition = false }
            request = req
            let input = engine.inputNode
            let fmt = input.outputFormat(forBus: 0)
            input.removeTap(onBus: 0)
            input.installTap(onBus: 0, bufferSize: 1024, format: fmt) { buf, _ in req.append(buf) }
            engine.prepare()
            try engine.start()
            listening = true
            task = recognizer.recognitionTask(with: req) { result, error in
                let text = result?.bestTranscription.formattedString
                let final = result?.isFinal ?? false
                Task { @MainActor in
                    if let text { self.heard = text }
                    if final || error != nil { self.finish() }
                }
            }
        } catch {
            problem = "Không mở được micrô: \(error.localizedDescription)"
            cleanup()
        }
    }

    /// Bấm Dừng: chờ kết quả cuối rồi chấm.
    func stop() {
        guard listening else { return }
        request?.endAudio()
        engine.stop()
        engine.inputNode.removeTap(onBus: 0)
        // Kết quả cuối thường về trong 1 giây; quá thì chấm theo phần đã nghe.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in self?.finish() }
    }

    private func finish() {
        guard listening else { return }
        cleanup()
        let f = onDone
        onDone = nil
        f?(heard)
    }

    private func cleanup() {
        if engine.isRunning { engine.stop() }
        engine.inputNode.removeTap(onBus: 0)
        task?.cancel(); task = nil
        request = nil
        listening = false
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio, options: [])
    }

    func cancel() {
        onDone = nil
        if listening { cleanup() }
    }
}

// MARK: - Danh sách đoạn thoại

struct FrenchListenView: View {
    let mode: ListenMode
    @State private var book = 0
    @State private var open: FTrack? = nil

    private var groups: [(String, String, [FTrack])] {
        var order: [String] = []
        var map: [String: (String, [FTrack])] = [:]
        for t in FrenchData.tracks where book == 0 || t.book == book {
            if map[t.lesson] == nil { order.append(t.lesson); map[t.lesson] = (t.lessonVi.isEmpty ? t.tag : t.lessonVi, []) }
            map[t.lesson]?.1.append(t)
        }
        let sorted = order.sorted { a, b in
            let ta = map[a]!.1[0], tb = map[b]!.1[0]
            if ta.book != tb.book { return ta.book < tb.book }
            return Self.num(ta.tag) < Self.num(tb.tag)
        }
        return sorted.map { ($0, map[$0]!.0, map[$0]!.1) }
    }

    static func num(_ tag: String) -> Int {
        Int(tag.components(separatedBy: CharacterSet.decimalDigits.inverted).first { !$0.isEmpty } ?? "") ?? 999
    }

    var body: some View {
        FrenchToolFrame(title: mode.title, subtitle: subtitle) {
            VStack(spacing: 10) {
                Picker("Quyển", selection: $book) {
                    Text("Cả hai").tag(0); Text("Taxi 1!").tag(1); Text("Taxi 2!").tag(2)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 18) {
                        ForEach(groups, id: \.0) { g in
                            VStack(alignment: .leading, spacing: 8) {
                                Text(g.1).font(.system(size: 16, weight: .bold))
                                ForEach(g.2) { t in row(t) }
                            }
                        }
                    }
                    .padding(16)
                }
            }
        }
        .fullScreenCover(item: $open) { t in FrenchLineSession(track: t, startMode: mode) }
        .onAppear {
            if let id = FrenchDemo.arg("-frtrack"), open == nil { open = FrenchData.tracks.first { $0.id == id } }
        }
    }

    private var subtitle: String {
        switch mode {
        case .repeatLine: return "Chọn đoạn thoại, nghe từng câu, tốc độ 1 hoặc 0,75"
        case .dictee: return "Nghe rồi gõ lại, chấm từng từ"
        case .speak: return "Đọc to từng câu, app chỉ ra từ chưa đúng"
        }
    }

    private func row(_ t: FTrack) -> some View {
        Button { open = t } label: {
            HStack(spacing: 12) {
                Image(systemName: mode == .speak ? "mic.fill" : (mode == .dictee ? "pencil.line" : "repeat"))
                    .font(.system(size: 15, weight: .bold)).foregroundColor(.white)
                    .frame(width: 36, height: 36)
                    .background(RoundedRectangle(cornerRadius: 9).fill(Color(hex: t.book == 2 ? 0x8C1B2E : 0x1F3FA0)))
                VStack(alignment: .leading, spacing: 2) {
                    Text(t.title.replacingOccurrences(of: "Nghe: ", with: "")).font(.system(size: 15, weight: .semibold)).lineLimit(2)
                    Text("\(t.lines.count) câu · \(t.timed == t.lines.count ? "audio sách" : (t.timed == 0 ? "giọng Piper" : "\(t.timed) câu audio sách"))\(t.slowIndex != nil ? " · có bản chậm" : "")")
                        .font(.system(size: 12)).foregroundColor(FP.secondary)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").foregroundColor(FP.secondary)
            }
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 10).fill(FP.panel))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Luyện trên một đoạn thoại

struct FrenchLineSession: View {
    let track: FTrack
    let startMode: ListenMode
    @State private var mode: ListenMode = .repeatLine
    @State private var idx = 0
    @ObservedObject private var player = LinePlayer.shared
    @StateObject private var speaker = SpeakChecker()

    // Nghe lặp
    @AppStorage("french.listen.slowRate") private var slowRate = false
    @AppStorage("french.listen.bookSlow") private var bookSlow = false
    @AppStorage("french.listen.repeats") private var repeats = 1
    @AppStorage("french.listen.gap") private var gap = true
    @AppStorage("french.listen.vi") private var showVi = true
    @State private var auto = false
    @State private var playedCount = 0

    // Chép và nói
    @State private var typed = ""
    @State private var result: (marks: [MarkedWord], score: Double)? = nil
    @State private var scores: [Int: Double] = [:]
    @FocusState private var typing: Bool

    private var line: FLine { track.lines[min(idx, track.lines.count - 1)] }
    private var rate: Float { slowRate ? 0.75 : 1.0 }

    var body: some View {
        FrenchToolFrame(title: track.tag, subtitle: track.title.replacingOccurrences(of: "Nghe: ", with: "")) {
            VStack(spacing: 12) {
                Picker("Cách luyện", selection: $mode) {
                    ForEach(ListenMode.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)
                .onChange(of: mode) { _ in resetLine(); stopAll() }
                if track.lines.isEmpty {
                    Spacer(); Text("Đoạn này chưa có câu.").foregroundColor(FP.secondary); Spacer()
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 14) {
                            HStack {
                                Text("Câu \(idx + 1)/\(track.lines.count)").font(.system(size: 13, weight: .bold)).foregroundColor(FP.secondary)
                                if !line.who.isEmpty { Text("· \(line.who)").font(.system(size: 13)).foregroundColor(FP.secondary) }
                                Spacer()
                                Text(line.segs.isEmpty ? "Giọng Piper" : "Audio sách")
                                    .font(.system(size: 11, weight: .bold)).padding(.horizontal, 8).padding(.vertical, 3)
                                    .background(Capsule().fill(FP.panel))
                            }
                            switch mode {
                            case .repeatLine: repeatPane
                            case .dictee: dicteePane
                            case .speak: speakPane
                            }
                        }
                        .padding(16)
                    }
                    navBar
                }
            }
        }
        .onAppear {
            mode = startMode
            // Máy ảo: điền sẵn một câu chép/nói có lỗi để chụp phần chấm.
            if let d = FrenchDemo.arg("-frxdemo"), !track.lines.isEmpty {
                let words = line.fr.split(separator: " ").map(String.init)
                let given = words.enumerated().filter { $0.offset != 2 }.map { TuLuyen.fold($0.element) }.joined(separator: " ")
                if d == "dictee" { mode = .dictee; typed = given; DispatchQueue.main.asyncAfter(deadline: .now() + 1) { player.stop(); result = WordDiff.compare(target: line.fr, given: given) } }
                if d == "speak" { mode = .speak; DispatchQueue.main.asyncAfter(deadline: .now() + 1) { result = WordDiff.compare(target: line.fr, given: given, strictAccents: false) } }
            }
        }
        .onDisappear { stopAll() }
    }

    // MARK: Điều hướng câu

    private var navBar: some View {
        HStack(spacing: 10) {
            Button { go(idx - 1) } label: { Image(systemName: "backward.fill").frame(width: 48, height: 44) }
                .disabled(idx == 0)
            Button { playLine() } label: {
                Label(player.playing ? "Đang phát" : "Nghe câu", systemImage: player.playing ? "waveform" : "play.fill")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(FrenchButtonStyle())
            Button { go(idx + 1) } label: { Image(systemName: "forward.fill").frame(width: 48, height: 44) }
                .disabled(idx >= track.lines.count - 1)
        }
        .font(.system(size: 17, weight: .bold))
        .padding(.horizontal, 16).padding(.bottom, 12)
        .background(FP.bg)
    }

    private func go(_ i: Int) {
        guard track.lines.indices.contains(i) else { return }
        stopAll()
        idx = i
        resetLine()
        if mode != .speak { playLine() }
    }

    private func resetLine() {
        typed = ""
        result = nil
        speaker.cancel()
    }

    private func stopAll() {
        auto = false
        player.stop()
        speaker.cancel()
    }

    private func playLine(times: Int? = nil) {
        let left = times ?? (mode == .repeatLine ? repeats : 1)
        player.play(track, line, rate: rate, slow: bookSlow) {
            playedCount += 1
            if playedCount == 3 { FrenchStudy.shared.mark() }
            guard mode == .repeatLine else { return }
            let pause = gap ? max(1.2, (line.segs.first.map { $0.t1 - $0.t0 } ?? Double(line.fr.count) / 13) / Double(rate)) : 0.5
            if left > 1 {
                DispatchQueue.main.asyncAfter(deadline: .now() + pause) { playLine(times: left - 1) }
            } else if auto, idx < track.lines.count - 1 {
                DispatchQueue.main.asyncAfter(deadline: .now() + pause) {
                    guard auto else { return }
                    idx += 1
                    playLine()
                }
            } else {
                auto = false
            }
        }
    }

    // MARK: Nghe lặp

    private var repeatPane: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                LookupText(text: line.fr, size: 22, weight: .bold)
                if showVi { Text(line.vi).font(.system(size: 16)).foregroundColor(FP.fg2) }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 12).fill(FP.panel))
            HStack(spacing: 8) {
                option(slowRate ? "Tốc độ 0,75" : "Tốc độ 1", on: slowRate) { slowRate.toggle() }
                if track.slowIndex != nil {
                    option("Bản chậm của sách", on: bookSlow) { bookSlow.toggle() }
                }
            }
            HStack(spacing: 8) {
                option("Lặp \(repeats) lần", on: repeats > 1) { repeats = repeats >= 3 ? 1 : repeats + 1 }
                option("Chừa lúc nhắc lại", on: gap) { gap.toggle() }
                option("Dịch", on: showVi) { showVi.toggle() }
            }
            Button {
                if auto { stopAll() } else { auto = true; playLine() }
            } label: {
                Label(auto ? "Dừng nghe liền" : "Nghe liền tới hết đoạn", systemImage: auto ? "stop.fill" : "text.line.first.and.arrowtriangle.forward")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(FrenchButtonStyle(fill: Color(hex: 0x2B5FA8)))
            Text("Nghe câu, dừng lại nói theo, rồi sang câu tiếp. Chạm vào từ để tra nghĩa.")
                .font(.system(size: 13)).foregroundColor(FP.secondary)
            allLines
        }
    }

    private func option(_ s: String, on: Bool, _ act: @escaping () -> Void) -> some View {
        Button(action: act) {
            Text(s).font(.system(size: 13, weight: .bold))
                .padding(.horizontal, 10).padding(.vertical, 7)
                .foregroundColor(on ? .white : FP.fg)
                .background(Capsule().fill(on ? NetflixStyle.red : FP.panel))
                .overlay(Capsule().strokeBorder(FP.line, lineWidth: on ? 0 : 1))
        }
        .buttonStyle(.plain)
    }

    private var allLines: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Cả đoạn").font(.system(size: 14, weight: .bold)).padding(.top, 6)
            ForEach(Array(track.lines.enumerated()), id: \.offset) { i, l in
                Button { stopAll(); idx = i; resetLine(); playLine() } label: {
                    HStack(alignment: .top, spacing: 8) {
                        Text("\(i + 1)").font(.system(size: 12, weight: .bold)).foregroundColor(FP.secondary).frame(width: 22)
                        Text(l.fr).font(.system(size: 14, weight: i == idx ? .bold : .regular))
                            .multilineTextAlignment(.leading)
                        Spacer(minLength: 0)
                    }
                    .padding(8)
                    .background(RoundedRectangle(cornerRadius: 8).fill(i == idx ? FP.panel : Color.clear))
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: Nghe chép (dictée)

    private var dicteePane: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Nghe câu rồi gõ lại đúng như nghe được. Có thể nghe lại nhiều lần, bật tốc độ 0,75 nếu nhanh quá.")
                .font(.system(size: 14)).foregroundColor(FP.fg2)
            HStack(spacing: 8) {
                option(slowRate ? "Tốc độ 0,75" : "Tốc độ 1", on: slowRate) { slowRate.toggle() }
                if track.slowIndex != nil { option("Bản chậm của sách", on: bookSlow) { bookSlow.toggle() } }
            }
            TextField("Gõ câu bạn nghe được…", text: $typed, axis: .vertical)
                .font(.system(size: 18))
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .focused($typing)
                .padding(12)
                .background(RoundedRectangle(cornerRadius: 10).fill(FP.panel))
                .disabled(result != nil)
            if result == nil { AccentBar(text: $typed) }
            if let r = result {
                resultBox(r, given: typed)
                Button(idx < track.lines.count - 1 ? "Câu tiếp" : "Xem điểm cả đoạn") {
                    if idx < track.lines.count - 1 { go(idx + 1) } else { idx = 0; resetLine() }
                }
                .buttonStyle(FrenchButtonStyle())
            } else {
                Button("Chấm câu này") {
                    let r = WordDiff.compare(target: line.fr, given: typed)
                    result = r
                    scores[idx] = r.score
                    typing = false
                    FrenchStudy.shared.mark()
                }
                .buttonStyle(FrenchButtonStyle())
                .disabled(typed.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            summary
        }
        .onAppear { if result == nil && !player.playing { playLine() } }
    }

    // MARK: Luyện nói

    private var speakPane: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                LookupText(text: line.fr, size: 22, weight: .bold)
                Text(line.vi).font(.system(size: 15)).foregroundColor(FP.fg2)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 12).fill(FP.panel))
            Text("Nghe mẫu, rồi bấm micrô và đọc to câu trên. Bấm lần nữa khi đọc xong.")
                .font(.system(size: 14)).foregroundColor(FP.fg2)
            HStack {
                Spacer()
                Button {
                    if speaker.listening { speaker.stop() } else {
                        result = nil
                        speaker.start { heard in
                            let r = WordDiff.compare(target: line.fr, given: heard, strictAccents: false)
                            result = r
                            scores[idx] = r.score
                            FrenchStudy.shared.mark()
                        }
                    }
                } label: {
                    Image(systemName: speaker.listening ? "stop.fill" : "mic.fill")
                        .font(.system(size: 30, weight: .bold)).foregroundColor(.white)
                        .frame(width: 84, height: 84)
                        .background(Circle().fill(speaker.listening ? Color(hex: 0xE53935) : NetflixStyle.red))
                        .overlay(Circle().strokeBorder(Color.white.opacity(0.5), lineWidth: speaker.listening ? 4 : 0))
                }
                .accessibilityLabel(speaker.listening ? "Dừng đọc" : "Bắt đầu đọc")
                Spacer()
            }
            if speaker.listening || (!speaker.heard.isEmpty && result == nil) {
                Text(speaker.heard.isEmpty ? "Đang nghe…" : speaker.heard)
                    .font(.system(size: 16)).foregroundColor(FP.fg2).frame(maxWidth: .infinity, alignment: .center)
            }
            if let p = speaker.problem { Text(p).font(.system(size: 14, weight: .semibold)).foregroundColor(Color(hex: 0xE53935)) }
            if let r = result { resultBox(r, given: speaker.heard, spoken: true) }
            summary
        }
    }

    private func resultBox(_ r: (marks: [MarkedWord], score: Double), given: String, spoken: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("\(Int((r.score * 100).rounded()))%").font(.system(size: 28, weight: .heavy))
                    .foregroundColor(r.score >= 0.9 ? Color(hex: 0x2E9E4F) : (r.score >= 0.6 ? Color(hex: 0xD98A00) : Color(hex: 0xE53935)))
                Text(r.score >= 0.999 ? "Chính xác" : (spoken ? "Từ màu đỏ là từ máy chưa nghe ra" : "Xanh: đúng · cam: sai dấu · đỏ: sai hoặc thiếu"))
                    .font(.system(size: 13)).foregroundColor(FP.secondary)
            }
            MarkedSentence(words: r.marks)
            if spoken, !given.isEmpty {
                Text("Máy nghe được: \(given)").font(.system(size: 13)).foregroundColor(FP.secondary)
            }
            if !spoken {
                Text(line.fr).font(.system(size: 15, weight: .semibold))
            }
            Text(line.vi).font(.system(size: 14)).foregroundColor(FP.fg2)
            HStack { Spacer(); SayButton(text: line.fr) }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 12).fill(FP.panel))
    }

    @ViewBuilder private var summary: some View {
        if scores.count >= 2 {
            let avg = scores.values.reduce(0, +) / Double(scores.count)
            Text("Đã làm \(scores.count)/\(track.lines.count) câu · trung bình \(Int((avg * 100).rounded()))%")
                .font(.system(size: 13, weight: .semibold)).foregroundColor(FP.secondary)
        }
    }
}
