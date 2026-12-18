// 6. Xem thử: phát video gốc kèm phụ đề và rãnh giọng đã tạo, đồng bộ theo thời gian, không cần xuất video.
// Hình và âm gốc lấy thẳng từ tệp video; giọng đọc ghép vào bằng AVMutableComposition (không ghi tệp mới);
// phụ đề vẽ đè lên hình theo kiểu chữ ở bước 4.
import SwiftUI
import AVKit
import UniformTypeIdentifiers

enum PreviewSubSource: String, CaseIterable, Identifiable {
    case translated, captured, file, none
    var id: String { rawValue }
}

enum PreviewVoiceSource: String, CaseIterable, Identifiable {
    case track, file, none
    var id: String { rawValue }
}

struct PreviewMix: Equatable {
    var orig: Double
    var voice: Double
    var ducking: Bool
    var level: Double
}

@MainActor
final class PreviewModel: ObservableObject {
    let player = PlayerModel()
    @Published private(set) var building = false
    @Published private(set) var total: Double = 0
    @Published private(set) var hasVoice = false
    @Published var errorText: String? = nil
    let extraVoice = ScopedFile()
    @Published var extraVoiceName = ""
    var pendingSeek: Double? = nil

    private var origTrack: AVMutableCompositionTrack? = nil
    private var voiceTrack: AVMutableCompositionTrack? = nil
    private var spans: [(Double, Double)] = []

    /// Ghép video với giọng đọc (chỉ trong bộ nhớ) rồi đưa vào máy phát, giữ nguyên chỗ đang xem.
    /// Bộ tệp của lần ghép gần nhất, để không ghép lại (và mất chỗ đang xem) khi không có gì đổi.
    private var lastBuiltKey: String? = nil

    func build(key: String, video: URL, voice: URL?, warps: [Warp], spans: [(Double, Double)], mix: PreviewMix) async {
        if key == lastBuiltKey, player.url == video, player.player.currentItem != nil { return }
        let wasPlaying = player.player.rate != 0
        PlayerModel.debug("bắt đầu dựng xem thử")
        building = true
        defer { building = false }
        errorText = nil
        do {
            let scoped = video.startAccessingSecurityScopedResource()
            defer { if scoped { video.stopAccessingSecurityScopedResource() } }
            let asset = AVURLAsset(url: video)
            let duration = try await asset.load(.duration)
            let whole = CMTimeRange(start: .zero, duration: duration)
            let comp = AVMutableComposition()
            var vTrack: AVMutableCompositionTrack? = nil
            if let src = try await asset.loadTracks(withMediaType: .video).first,
               let t = comp.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) {
                try t.insertTimeRange(whole, of: src, at: .zero)
                t.preferredTransform = try await src.load(.preferredTransform)
                vTrack = t
            }
            var oTrack: AVMutableCompositionTrack? = nil
            if let src = try await asset.loadTracks(withMediaType: .audio).first,
               let t = comp.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) {
                try t.insertTimeRange(whole, of: src, at: .zero)
                oTrack = t
            }
            // Làm chậm các đoạn cho câu dài như khi xuất (từ đoạn cuối về đầu để mốc phía trước không dời).
            let src = duration.seconds
            for w in warps.sorted(by: { $0.start > $1.start }) {
                let a = min(max(0, w.start), src), b = min(w.end, src)
                guard b - a > 0.02, w.factor > 1.001 else { continue }
                let range = CMTimeRange(start: VideoRenderer.fine(a), end: VideoRenderer.fine(b))
                let target = VideoRenderer.fine((b - a) * w.factor)
                vTrack?.scaleTimeRange(range, toDuration: target)
                oTrack?.scaleTimeRange(range, toDuration: target)
            }
            let total = warps.isEmpty ? duration : ((vTrack ?? oTrack)?.timeRange.duration ?? duration)
            var gTrack: AVMutableCompositionTrack? = nil
            if let voice {
                let vs = voice.startAccessingSecurityScopedResource()
                defer { if vs { voice.stopAccessingSecurityScopedResource() } }
                let va = AVURLAsset(url: voice)
                if let s = try await va.loadTracks(withMediaType: .audio).first,
                   let t = comp.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) {
                    let vd = try await va.load(.duration)
                    try t.insertTimeRange(CMTimeRange(start: .zero, duration: CMTimeMinimum(vd, total)), of: s, at: .zero)
                    gTrack = t
                }
            }
            origTrack = oTrack
            voiceTrack = gTrack
            hasVoice = gTrack != nil
            self.spans = spans
            self.total = total.seconds
            let item = AVPlayerItem(asset: comp)
            item.audioTimePitchAlgorithm = .timeDomain
            item.audioMix = makeMix(mix)
            // Đã có bộ tệp mới thay chỗ (lần ghép này bị hủy): bỏ, để lần mới dùng chỗ cần nhảy tới.
            if Task.isCancelled { return }
            // Lấy chỗ đang xem ngay lúc thay bản ghép, vì lần ghép trước có thể vừa mở xong.
            let keep = player.url == video ? (player.targetTime ?? player.time) : 0
            var at = min(keep, max(0, total.seconds - 0.1))
            if let p = pendingSeek { at = p; pendingSeek = nil }
            player.open(item: item, url: video, at: at)
            lastBuiltKey = key
            if wasPlaying { player.player.play() }
            #if DEBUG
            debugLog("dựng xong: dài \(String(format: "%.1f", total.seconds))s, giọng=\(gTrack != nil), làm chậm=\(warps.count), mở ở \(at)s")
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 4_000_000_000)
                debugLog("sau 4 giây: trạng thái=\(item.status.rawValue) lỗi=\(item.error?.localizedDescription ?? "không") thời gian=\(String(format: "%.2f", self.player.player.currentTime().seconds))")
            }
            #endif
        } catch {
            errorText = "Không mở được video để xem thử: \(error.localizedDescription)"
            lastBuiltKey = nil
            player.close()
            total = 0
        }
    }

    #if DEBUG
    func debugLog(_ line: String) { PlayerModel.debug(line) }
    #endif

    /// Đổi âm lượng ngay khi đang phát, không ghép lại.
    func applyMix(_ mix: PreviewMix) {
        player.player.currentItem?.audioMix = makeMix(mix)
    }

    private func makeMix(_ mix: PreviewMix) -> AVAudioMix {
        let m = AVMutableAudioMix()
        var params: [AVMutableAudioMixInputParameters] = []
        if let t = origTrack {
            let p = AVMutableAudioMixInputParameters(track: t)
            let base = Float(min(1, max(0, mix.orig)))
            p.setVolume(base, at: .zero)
            if mix.ducking, voiceTrack != nil, !spans.isEmpty {
                VideoRenderer.applyDucking(p, spans: spans, base: base, low: base * Float(mix.level), end: total)
            }
            params.append(p)
        }
        if let t = voiceTrack {
            let p = AVMutableAudioMixInputParameters(track: t)
            p.setVolume(Float(min(1, max(0, mix.voice))), at: .zero)
            params.append(p)
        }
        m.inputParameters = params
        return m
    }

    func togglePlay() {
        if player.player.rate != 0 {
            player.player.pause()
        } else {
            try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
            try? AVAudioSession.sharedInstance().setActive(true)
            if total > 0 && player.time >= total - 0.2 { player.seek(0) }
            player.player.play()
        }
        objectWillChange.send()
    }
}

struct PreviewView: View {
    var active: Bool
    @EnvironmentObject var project: ProjectModel
    @EnvironmentObject var media: MediaStore
    @Environment(\.horizontalSizeClass) private var hsc
    @StateObject private var model = PreviewModel()
    @ObservedObject private var settings = RenderSettings.shared

    @State private var subSource: PreviewSubSource = .translated
    @State private var voiceSource: PreviewVoiceSource = .track
    @State private var fileCues: [Cue] = []
    @State private var fileCuesName = ""
    @State private var mix = PreviewMix(orig: min(1, RenderSettings.shared.origVolume),
                                        voice: min(1, RenderSettings.shared.voiceVolume),
                                        ducking: RenderSettings.shared.ducking,
                                        level: RenderSettings.shared.duckingLevel)
    @State private var picking = false
    @State private var pickKind: PickKind = .video
    @State private var chosenDefaults = false
    @State private var editing: EditableCue? = nil

    enum PickKind {
        case video, srt, voice
        var types: [UTType] {
            switch self {
            case .video: return [.movie, .video, .mpeg4Movie, .quickTimeMovie]
            case .srt: return [UTType(filenameExtension: "srt") ?? .plainText, .plainText, .text, .data]
            case .voice: return [.audio, .mp3, .mpeg4Audio, .wav]
            }
        }
    }

    private var compact: Bool { hsc == .compact }
    private var video: URL? { media.video ?? project.videoURL }

    private var translatedCues: [Cue] { project.renderCues(bilingual: settings.bilingual) }

    /// Các câu sửa được, cùng thứ tự với baseCues (câu thứ i ở đây là phụ đề thứ i trên hình).
    private var editItems: [EditableCue] {
        switch subSource {
        case .translated:
            return project.doc.entries.compactMap { e in
                guard !e.parseError, let s = e.startSeconds, let end = e.endSeconds else { return nil }
                let text = project.spokenText(e).trimmingCharacters(in: .whitespacesAndNewlines)
                return text.isEmpty ? nil : EditableCue(key: e.position, start: s, end: end, text: text)
            }
        case .captured:
            return media.capturedCues.enumerated().map { EditableCue(key: $0.offset, start: $0.element.start, end: $0.element.end, text: $0.element.text) }
        case .file:
            return fileCues.enumerated().map { EditableCue(key: $0.offset, start: $0.element.start, end: $0.element.end, text: $0.element.text) }
        case .none:
            return []
        }
    }

    /// Chỉ số câu đang hiện trên hình (theo thời gian đã tính đoạn làm chậm).
    private var currentIndex: Int? {
        let t = model.player.time
        return cues.lastIndex(where: { $0.start <= t && t < $0.end })
    }

    private var baseCues: [Cue] {
        switch subSource {
        case .translated: return translatedCues
        case .captured: return media.capturedCues
        case .file: return fileCues
        case .none: return []
        }
    }

    private var voiceURL: URL? {
        switch voiceSource {
        case .track: return media.voiceTrack
        case .file: return model.extraVoice.url
        case .none: return nil
        }
    }

    private var warps: [Warp] {
        guard let v = voiceURL else { return [] }
        if v == media.voiceTrack { return media.voiceWarps }
        return (try? TimeWarp.load(for: v)) ?? []
    }

    /// Phụ đề theo thời gian của bản xem thử (đã tính các đoạn làm chậm).
    private var cues: [Cue] { TimeWarp.cues(baseCues, warps) }

    private var spans: [(Double, Double)] {
        if let v = voiceURL, v == media.voiceTrack, !media.voiceSpans.isEmpty { return media.voiceSpans }
        return cues.map { ($0.start, $0.end) }
    }

    private var buildKey: String {
        "\(video?.path ?? "")|\(voiceURL?.path ?? "")|\(model.extraVoiceName)|\(warps.count)"
    }

    var body: some View {
        Group {
            if compact {
                ScrollView {
                    VStack(spacing: 12) {
                        stage
                        panels
                    }
                    .padding(10)
                }
            } else {
                HStack(alignment: .top, spacing: 0) {
                    ScrollView {
                        VStack(spacing: 12) {
                            stage
                            hint
                        }
                        .padding(12)
                    }
                    Divider()
                    ScrollView { panels.padding(10) }.frame(width: 360)
                }
            }
        }
        .background(Theme.background)
        .task(id: buildKey) {
            pickDefaults()
            guard let v = video else { model.player.close(); return }
            await model.build(key: buildKey, video: v, voice: voiceURL, warps: warps, spans: spans, mix: mix)
        }
        .onChange(of: mix) { m in model.applyMix(m) }
        .onChange(of: active) { a in if !a { model.player.player.pause() } }
        .fileImporter(isPresented: $picking, allowedContentTypes: pickKind.types) { r in
            guard case .success(let url) = r else { return }
            picked(url)
        }
        .alert("Xem thử", isPresented: Binding(get: { model.errorText != nil }, set: { if !$0 { model.errorText = nil } })) {
            Button("Đóng", role: .cancel) {}
        } message: { Text(model.errorText ?? "") }
        .sheet(item: $editing) { c in
            let items = editItems
            let i = items.firstIndex(where: { $0.key == c.key })
            let prev = i.flatMap { $0 > 0 ? items[$0 - 1] : nil }
            let next = i.flatMap { $0 + 1 < items.count ? items[$0 + 1] : nil }
            CueTimingSheet(cue: c,
                           lowerBound: max(0, min(c.start, prev?.start ?? (c.start - 3)) - 1),
                           upperBound: max(c.end, next?.end ?? (c.end + 3)) + 1,
                           playhead: warps.isEmpty && model.player.url != nil ? model.player.time : nil,
                           title: subSource == .translated ? "Sửa phụ đề #\(c.key)" : "Sửa phụ đề",
                           onPlay: { a, _ in
                               model.player.seek(TimeWarp.time(a, warps))
                               if model.player.player.rate == 0 { model.togglePlay() }
                           },
                           onSave: { saveEdit($0) })
                .presentationDetents([.medium, .large])
        }
        #if DEBUG
        .onAppear { applyDebugArgs() }
        #endif
    }

    private func editCurrent() {
        guard let i = currentIndex, let c = editItems[safe: i] else { return }
        model.player.player.pause()
        editing = c
    }

    /// Ghi câu đã sửa về đúng nơi: bước 2 (có lưu tự động), bước 1, hoặc tệp SRT đang xem.
    private func saveEdit(_ c: EditableCue) {
        let text = c.text.trimmingCharacters(in: .whitespacesAndNewlines)
        switch subSource {
        case .translated:
            if let i = project.index(of: c.key) {
                let e = project.doc.entries[i]
                if text != project.spokenText(e).trimmingCharacters(in: .whitespacesAndNewlines) {
                    project.edit(position: c.key, text: text)
                }
            }
            project.retime(position: c.key, start: c.start, end: c.end)
        case .captured:
            guard media.capturedCues.indices.contains(c.key) else { return }
            media.capturedCues[c.key].text = text
            media.capturedCues[c.key].start = c.start
            media.capturedCues[c.key].end = c.end
        case .file:
            guard fileCues.indices.contains(c.key) else { return }
            fileCues[c.key].text = text
            fileCues[c.key].start = c.start
            fileCues[c.key].end = c.end
        case .none:
            break
        }
    }

    // MARK: - Khung video

    @ViewBuilder
    private var stage: some View {
        if video != nil {
            VStack(spacing: 10) {
                PreviewScreen(player: model.player, cues: cues, building: model.building,
                              onExpand: { openFullScreen() },
                              onEditCurrent: subSource == .none ? nil : { editCurrent() })
                PreviewTransport(model: model, player: model.player)
            }
        } else {
            VStack(spacing: 12) {
                Image(systemName: "play.rectangle.on.rectangle").font(.system(size: 42)).foregroundColor(Theme.progress)
                Text("Chọn video để xem kèm phụ đề và giọng đọc đã tạo, không cần xuất video.")
                    .multilineTextAlignment(.center).foregroundColor(Theme.muted)
                Button { pick(.video) } label: { Label("Chọn video", systemImage: "film") }
                    .buttonStyle(PrimaryButtonStyle())
            }
            .frame(maxWidth: .infinity).padding(.vertical, 40).padding(.horizontal, 20)
        }
    }

    private var hint: some View {
        Text("Bản xem thử phát thẳng từ video gốc, phụ đề vẽ đè lên và giọng đọc ghép vào lúc phát; không tạo tệp mới. Muốn có tệp video để gửi đi thì xuất ở bước 4.")
            .font(.footnote).foregroundColor(Theme.muted)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - Chọn nguồn và âm lượng

    private var panels: some View {
        VStack(spacing: 12) {
            GroupBoxView(title: "Ghép những gì") {
                FileRow(label: "Video", name: video?.lastPathComponent ?? "", button: "Chọn") { pick(.video) }
                VStack(alignment: .leading, spacing: 6) {
                    Text("Phụ đề").foregroundColor(Theme.muted)
                    Picker("Phụ đề", selection: $subSource) {
                        Text("Bản dịch bước 2 (\(translatedCues.count) câu)").tag(PreviewSubSource.translated)
                        Text("Phụ đề bước 1 (\(media.capturedCues.count) câu)").tag(PreviewSubSource.captured)
                        Text(fileCuesName.isEmpty ? "Tệp SRT khác…" : "Tệp \(fileCuesName) (\(fileCues.count) câu)")
                            .tag(PreviewSubSource.file)
                        Text("Không hiện phụ đề").tag(PreviewSubSource.none)
                    }
                    .pickerStyle(.menu)
                    .onChange(of: subSource) { s in if s == .file && fileCues.isEmpty { pick(.srt) } }
                    if subSource != .none && baseCues.isEmpty {
                        Text(emptySubText).font(.footnote).foregroundColor(Theme.muted)
                    }
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text("Giọng đọc").foregroundColor(Theme.muted)
                    Picker("Giọng đọc", selection: $voiceSource) {
                        Text(media.voiceTrack.map { "Rãnh giọng bước 3: \($0.lastPathComponent)" } ?? "Rãnh giọng bước 3 (chưa có)")
                            .tag(PreviewVoiceSource.track)
                        Text(model.extraVoiceName.isEmpty ? "Tệp âm thanh khác…" : "Tệp \(model.extraVoiceName)")
                            .tag(PreviewVoiceSource.file)
                        Text("Không ghép giọng").tag(PreviewVoiceSource.none)
                    }
                    .pickerStyle(.menu)
                    .onChange(of: voiceSource) { s in if s == .file && model.extraVoice.url == nil { pick(.voice) } }
                    if voiceSource == .track && media.voiceTrack == nil {
                        Text("Chưa có giọng đọc. Tạo ở bước 3, hoặc chọn một tệp âm thanh.")
                            .font(.footnote).foregroundColor(Theme.muted)
                    }
                    if !warps.isEmpty {
                        Text("Có \(warps.count) đoạn video làm chậm cho câu dài; bản xem thử làm chậm đúng như khi xuất.")
                            .font(.footnote).foregroundColor(Theme.muted)
                    }
                }
            }
            if subSource != .none && !editItems.isEmpty {
                GroupBoxView(title: "Sửa phụ đề") {
                    Text("Chạm một câu để sửa chữ và kéo chỉnh thời gian. Câu đang hiện được tô màu.")
                        .font(.footnote).foregroundColor(Theme.muted)
                    CueEditList(items: editItems, cues: cues, player: model.player) { i in
                        let c = cues[safe: i]
                        if let c { model.player.seek(c.start + 0.01) }
                        editing = editItems[safe: i]
                    }
                    .frame(height: compact ? 260 : 320)
                    if subSource == .translated {
                        Toggle("Hai thứ tiếng (câu gốc nhỏ ở trên)", isOn: $settings.bilingual)
                        Text("Dùng chung với bước 4: bật ở đây thì video xuất cũng có hai dòng.")
                            .font(.footnote).foregroundColor(Theme.muted)
                    }
                }
            }
            GroupBoxView(title: "Âm lượng khi xem") {
                PercentRow(label: "Âm thanh gốc của video", value: $mix.orig, range: 0...1)
                PercentRow(label: "Giọng đọc", value: $mix.voice, range: 0...1)
                Toggle("Giảm âm gốc khi có giọng đọc", isOn: $mix.ducking)
                if mix.ducking {
                    PercentRow(label: "Âm gốc còn lại khi có giọng", value: $mix.level, range: 0...1)
                }
                Text("Chỉ dùng khi xem thử. Âm lượng lúc xuất vẫn chỉnh ở bước 4.")
                    .font(.footnote).foregroundColor(Theme.muted)
            }
            if compact { hint }
        }
    }

    private var emptySubText: String {
        switch subSource {
        case .translated: return "Chưa có bản dịch. Dịch ở bước 2, hoặc bật \"File SRT này đã là tiếng Việt\" ở bước 3."
        case .captured: return "Chưa lấy phụ đề ở bước 1."
        case .file: return "Chưa chọn tệp SRT."
        case .none: return ""
        }
    }

    /// Lần đầu: chọn sẵn nguồn đang có (bản dịch → phụ đề bước 1; rãnh giọng bước 3).
    private func pickDefaults() {
        guard !chosenDefaults else { return }
        chosenDefaults = true
        if translatedCues.isEmpty && !media.capturedCues.isEmpty { subSource = .captured }
    }

    private func pick(_ kind: PickKind) {
        pickKind = kind
        picking = true
    }

    private func picked(_ url: URL) {
        switch pickKind {
        case .video:
            media.setVideo(url)
        case .voice:
            model.extraVoice.set(url)
            model.extraVoiceName = url.lastPathComponent
            voiceSource = .file
        case .srt:
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            do {
                let data = try Data(contentsOf: url)
                let doc = try SRTParser.parse(bytes: [UInt8](data), sourceName: url.lastPathComponent)
                fileCues = doc.entries.compactMap { e in
                    guard !e.parseError, let s = e.startSeconds, let end = e.endSeconds else { return nil }
                    let t = (e.hasTranslation ? e.translatedText : e.originalText).trimmingCharacters(in: .whitespacesAndNewlines)
                    return t.isEmpty ? nil : Cue(start: s, end: end, text: t)
                }
                fileCuesName = url.lastPathComponent
                subSource = .file
            } catch {
                model.errorText = "Không đọc được tệp SRT: \(error.localizedDescription)"
            }
        }
    }

    /// Vẽ Xem thử phủ lên cả app (không dùng màn hình phủ riêng của iOS, vì màn hình đó
    /// trên iPhone chỉ chịu cầm dọc nên không xoay ngang được).
    private func openFullScreen() {
        FullScreenPresenter.shared.content = AnyView(
            PreviewFullScreen(model: model, player: model.player, cues: cues,
                              onClose: { FullScreenPresenter.shared.content = nil })
        )
    }

    #if DEBUG
    /// Chụp ảnh trên máy ảo: -demovideo nạp Tài liệu/test.mp4 và giong.m4a, -previewat N nhảy tới giây N.
    private func applyDebugArgs() {
        let args = ProcessInfo.processInfo.arguments
        guard args.contains("-demovideo") else { return }
        let docs = AppPaths.documents
        let v = docs.appendingPathComponent("test.mp4")
        if FileManager.default.fileExists(atPath: v.path), media.video == nil { media.setVideo(v) }
        let g = docs.appendingPathComponent("giong.m4a")
        if FileManager.default.fileExists(atPath: g.path) { media.voiceTrack = g }
        if let i = args.firstIndex(of: "-previewat"), i + 1 < args.count, let s = Double(args[i + 1]) {
            model.pendingSeek = s
        }
        if args.contains("-previewfull") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
                PlayerModel.debug("mở toàn màn hình")
                openFullScreen()
            }
        }
    }
    #endif
}

/// Hình video với phụ đề vẽ đè theo kiểu chữ ở bước 4.
private struct PreviewScreen: View {
    @ObservedObject var player: PlayerModel
    let cues: [Cue]
    let building: Bool
    /// Có thì hiện nút phóng toàn màn hình ở góc; nil khi đang ở chế độ toàn màn hình.
    var onExpand: (() -> Void)? = nil
    /// Có thì hiện nút bút chì để sửa câu đang hiện.
    var onEditCurrent: (() -> Void)? = nil
    @ObservedObject private var settings = RenderSettings.shared

    var body: some View {
        let t = player.time
        let cue = cues.last(where: { $0.start <= t && t < $0.end })
        let text = cue?.text ?? ""
        let second = cue?.second ?? ""
        GeometryReader { geo in
            ZStack {
                Color.black
                VideoPlayer(player: player.player)
                if !text.isEmpty {
                    let unit = geo.size.height / 288
                    VStack {
                        if settings.position != .top { Spacer() }
                        VStack(spacing: 0) {
                            if !second.isEmpty {
                                Text(second)
                                    .font(.custom("ArialMT", size: max(8, settings.size * unit * 0.78)))
                                    .foregroundColor(Color(red: 1, green: 0.9, blue: 0.55))
                            }
                            Text(text)
                                .font(.custom("ArialMT", size: max(9, settings.size * unit)))
                                .foregroundColor(Color(UIColor(hex: settings.color)))
                        }
                            .multilineTextAlignment(.center)
                            .shadow(color: settings.box ? .clear : Color(UIColor(hex: settings.outlineColor)),
                                    radius: max(1, settings.outline * unit * 0.6))
                            .padding(.horizontal, settings.box ? 6 : 0).padding(.vertical, settings.box ? 3 : 0)
                            .background(settings.box ? Color(UIColor(hex: settings.boxColor)).opacity(0.65) : Color.clear)
                            .frame(maxWidth: geo.size.width * 0.9)
                            .padding(settings.position == .middle ? 0 : max(8, settings.marginV * unit))
                        if settings.position != .bottom { Spacer() }
                    }
                    .allowsHitTesting(false)
                }
                if building { ProgressView().tint(.white) }
            }
        }
        .aspectRatio(16 / 9, contentMode: .fit)
        .frame(maxWidth: .infinity)
        .clipShape(RoundedRectangle(cornerRadius: onExpand == nil ? 0 : 18, style: .continuous))
        .overlay(alignment: .topTrailing) {
            if let onExpand {
                Button(action: onExpand) {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 15, weight: .bold)).foregroundColor(.white)
                        .frame(width: 38, height: 38)
                        .background(Circle().fill(Color.black.opacity(0.45)))
                }
                .buttonStyle(.plain)
                .padding(10)
                .accessibilityLabel("Xem toàn màn hình")
            }
        }
        .overlay(alignment: .bottomTrailing) {
            if let onEditCurrent, cue != nil {
                Button(action: onEditCurrent) {
                    Image(systemName: "pencil")
                        .font(.system(size: 15, weight: .bold)).foregroundColor(.white)
                        .frame(width: 38, height: 38)
                        .background(Circle().fill(Color.black.opacity(0.45)))
                }
                .buttonStyle(.plain)
                .padding(10)
                .accessibilityLabel("Sửa câu đang hiện")
            }
        }
        .shadow(color: .black.opacity(onExpand == nil ? 0 : 0.12), radius: 10, y: 4)
    }
}

/// Danh sách câu để sửa; tự cuộn theo câu đang hiện.
private struct CueEditList: View {
    let items: [EditableCue]
    /// Phụ đề theo thời gian trên bản xem thử, cùng thứ tự với items.
    let cues: [Cue]
    @ObservedObject var player: PlayerModel
    let onTap: (Int) -> Void

    private var current: Int? {
        let t = player.time
        return cues.lastIndex(where: { $0.start <= t && t < $0.end })
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 4) {
                    ForEach(Array(items.enumerated()), id: \.offset) { i, c in
                        Button { onTap(i) } label: {
                            HStack(alignment: .top, spacing: 8) {
                                Text(SRTText.timestamp(c.start).prefix(8))
                                    .font(.caption.monospacedDigit()).foregroundColor(Theme.muted)
                                Text(c.text).font(.subheadline).foregroundColor(Theme.text)
                                    .multilineTextAlignment(.leading).lineLimit(3)
                                Spacer(minLength: 0)
                                Image(systemName: "pencil").font(.caption).foregroundColor(Theme.muted)
                            }
                            .padding(.horizontal, 8).padding(.vertical, 6)
                            .background(RoundedRectangle(cornerRadius: 8)
                                .fill(i == current ? Theme.primary.opacity(0.15) : Color.clear))
                        }
                        .buttonStyle(.plain)
                        .id(i)
                    }
                }
            }
            .onChange(of: current) { i in
                guard let i else { return }
                withAnimation(.easeInOut(duration: 0.25)) { proxy.scrollTo(i, anchor: .center) }
            }
        }
    }
}

/// Thanh điều khiển: lùi 5 giây, phát/dừng, tới 5 giây, kéo thời gian.
/// Xem thử toàn màn hình: nền đen, iPhone tự xoay ngang; chạm vào hình để ẩn hoặc hiện các nút.
private struct PreviewFullScreen: View {
    @ObservedObject var model: PreviewModel
    @ObservedObject var player: PlayerModel
    let cues: [Cue]
    var onClose: () -> Void
    @State private var controls = true
    @State private var wasPortrait = false
    @State private var hideTask: DispatchWorkItem? = nil

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            PreviewScreen(player: player, cues: cues, building: model.building)
                .ignoresSafeArea()
            // Lớp chạm trong suốt: bật tắt các nút (thay cho nút sẵn có của trình phát).
            Color.clear.contentShape(Rectangle())
                .ignoresSafeArea()
                .onTapGesture { withAnimation(.easeInOut(duration: 0.2)) { controls.toggle() }; scheduleHide() }
            if controls {
                VStack {
                    HStack {
                        Button { close() } label: {
                            Image(systemName: "arrow.down.right.and.arrow.up.left")
                                .font(.system(size: 16, weight: .bold)).foregroundColor(.white)
                                .frame(width: 44, height: 44)
                                .background(Circle().fill(Color.black.opacity(0.5)))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Thoát toàn màn hình")
                        Spacer()
                    }
                    Spacer()
                    PreviewTransport(model: model, player: player)
                        .frame(maxWidth: 620)
                        .environment(\.colorScheme, .light)
                }
                .padding(.horizontal, 16).padding(.vertical, 10)
                .transition(.opacity)
            }
        }
        .statusBarHidden(true)
        .persistentSystemOverlays(.hidden)
        .onAppear {
            // Chờ màn hình toàn phần hiện xong rồi mới xin xoay, xin sớm quá iOS bỏ qua.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { rotate(toLandscape: true) }
            scheduleHide()
        }
        .onChange(of: player.player.rate) { _ in scheduleHide() }
        .onDisappear {
            if AppDelegate.orientationLock != nil { rotate(toLandscape: false) }
        }
    }

    /// Đang phát thì 3 giây sau tự ẩn các nút cho thoáng hình.
    private func scheduleHide() {
        hideTask?.cancel()
        guard controls else { return }
        let w = DispatchWorkItem {
            if player.player.rate != 0 { withAnimation(.easeInOut(duration: 0.3)) { controls = false } }
        }
        hideTask = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 3, execute: w)
    }

    private func close() {
        hideTask?.cancel()
        if wasPortrait { rotate(toLandscape: false) }
        withAnimation(.easeInOut(duration: 0.2)) { onClose() }
    }

    /// Chỉ xoay trên iPhone; iPad dùng đúng chiều đang cầm.
    private func rotate(toLandscape: Bool) {
        guard UIDevice.current.userInterfaceIdiom == .phone,
              let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else { return }
        func refresh() {
            var vc = scene.windows.first(where: { $0.isKeyWindow })?.rootViewController ?? scene.windows.first?.rootViewController
            while let v = vc {
                v.setNeedsUpdateOfSupportedInterfaceOrientations()
                vc = v.presentedViewController
            }
        }
        if toLandscape {
            guard scene.interfaceOrientation.isPortrait else { return }
            wasPortrait = true
            AppDelegate.orientationLock = .landscape
            refresh()
            scene.requestGeometryUpdate(.iOS(interfaceOrientations: .landscapeRight)) { e in
                PlayerModel.debug("xoay ngang lỗi: \(e.localizedDescription)")
            }
            PlayerModel.debug("xin xoay ngang (app cho phép \(UIApplication.shared.supportedInterfaceOrientations(for: scene.windows.first).rawValue), màn gốc cho phép \(scene.windows.first?.rootViewController?.supportedInterfaceOrientations.rawValue ?? 0))")
            #if DEBUG
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                PlayerModel.debug("sau 2 giây: nằm ngang=\(scene.interfaceOrientation.isLandscape)")
            }
            // Chụp đúng những gì app vẽ (ảnh chụp của máy ảo có thể lệch khi app xoay mà máy không xoay).
            DispatchQueue.main.asyncAfter(deadline: .now() + 6) {
                guard let w = scene.windows.first(where: { $0.isKeyWindow }) ?? scene.windows.first else { return }
                PlayerModel.debug("cửa sổ: \(Int(w.bounds.width))x\(Int(w.bounds.height))")
                let img = UIGraphicsImageRenderer(bounds: w.bounds).image { _ in
                    w.drawHierarchy(in: w.bounds, afterScreenUpdates: true)
                }
                try? img.jpegData(compressionQuality: 0.7)?.write(to: AppPaths.documents.appendingPathComponent("toan-man-hinh.jpg"))
            }
            #endif
        } else {
            AppDelegate.orientationLock = .portrait
            refresh()
            scene.requestGeometryUpdate(.iOS(interfaceOrientations: .portrait)) { _ in }
            // Trả lại cho xoay tự do sau khi đã về dọc.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                AppDelegate.orientationLock = nil
                refresh()
            }
        }
    }
}

private struct PreviewTransport: View {
    @ObservedObject var model: PreviewModel
    @ObservedObject var player: PlayerModel
    @State private var scrubbing: Double? = nil

    private func clock(_ s: Double) -> String {
        let v = max(0, Int(s.isFinite ? s : 0))
        return v >= 3600 ? String(format: "%d:%02d:%02d", v / 3600, v / 60 % 60, v % 60)
                         : String(format: "%d:%02d", v / 60, v % 60)
    }

    var body: some View {
        let total = max(model.total, 0.1)
        let playing = player.player.rate != 0
        VStack(spacing: 8) {
            Slider(value: Binding(get: { scrubbing ?? min(player.time, total) },
                                  set: { scrubbing = $0 }),
                   in: 0...total,
                   onEditingChanged: { editing in
                       if !editing, let s = scrubbing { player.time = s; player.seek(s); scrubbing = nil }
                   })
            .tint(Theme.progress)
            HStack(spacing: 14) {
                Text(clock(scrubbing ?? player.time)).monospacedDigit().font(.footnote).foregroundColor(Theme.muted)
                    .frame(minWidth: 52, alignment: .leading)
                Spacer(minLength: 0)
                round("gobackward.5", 44, "Tua lùi 5 giây") { player.skip(by: -5) }
                Button { model.togglePlay() } label: {
                    Image(systemName: playing ? "pause.fill" : "play.fill")
                        .font(.system(size: 22, weight: .bold)).foregroundColor(.white)
                        .frame(width: 58, height: 58)
                        .background(Circle().fill(Theme.primary))
                        .shadow(color: Theme.primary.opacity(0.3), radius: 8, y: 3)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(playing ? "Tạm dừng" : "Phát")
                round("goforward.5", 44, "Tua tới 5 giây") { player.skip(by: 5) }
                Spacer(minLength: 0)
                Text(clock(model.total)).monospacedDigit().font(.footnote).foregroundColor(Theme.muted)
                    .frame(minWidth: 52, alignment: .trailing)
            }
            if model.total > 0 && !model.hasVoice {
                Text("Đang xem không có giọng đọc.").font(.footnote).foregroundColor(Theme.muted)
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
        .glass(RoundedRectangle(cornerRadius: 26, style: .continuous))
        .disabled(player.url == nil)
    }

    private func round(_ icon: String, _ size: CGFloat, _ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 19, weight: .semibold)).foregroundColor(Theme.text)
                .frame(width: size, height: size)
                .glass(Circle(), shadow: false)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

/// Giữ màn hình Xem thử toàn màn hình để app vẽ phủ lên trên cùng.
final class FullScreenPresenter: ObservableObject {
    static let shared = FullScreenPresenter()
    @Published var content: AnyView? = nil
}
