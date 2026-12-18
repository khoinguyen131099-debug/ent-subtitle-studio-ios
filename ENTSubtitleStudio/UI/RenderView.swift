// Bước 4. Xuất video: ghép giọng đọc, nhạc nền, in phụ đề tiếng Việt lên hình, lưu MP4.
import SwiftUI
import AVKit
import UniformTypeIdentifiers

final class RenderSettings: ObservableObject {
    static let shared = RenderSettings()
    private let d = UserDefaults.standard

    @Published var origVolume: Double { didSet { d.set(origVolume, forKey: "ren.orig") } }
    @Published var voiceVolume: Double { didSet { d.set(voiceVolume, forKey: "ren.voice") } }
    @Published var ducking: Bool { didSet { d.set(ducking, forKey: "ren.duck") } }
    @Published var duckingLevel: Double { didSet { d.set(duckingLevel, forKey: "ren.duckLevel") } }
    @Published var musicVolume: Double { didSet { d.set(musicVolume, forKey: "ren.music") } }
    @Published var burnSubs: Bool { didSet { d.set(burnSubs, forKey: "ren.burn") } }
    /// Phụ đề hai thứ tiếng: câu gốc nhỏ phía trên, bản dịch phía dưới.
    @Published var bilingual: Bool { didSet { d.set(bilingual, forKey: "ren.bilingual") } }
    @Published var size: Double { didSet { d.set(size, forKey: "ren.size") } }
    @Published var color: String { didSet { d.set(color, forKey: "ren.color") } }
    @Published var outlineColor: String { didSet { d.set(outlineColor, forKey: "ren.outlineColor") } }
    @Published var outline: Double { didSet { d.set(outline, forKey: "ren.outline") } }
    @Published var box: Bool { didSet { d.set(box, forKey: "ren.box") } }
    @Published var boxColor: String { didSet { d.set(boxColor, forKey: "ren.boxColor") } }
    @Published var marginV: Double { didSet { d.set(marginV, forKey: "ren.margin") } }
    @Published var position: SubPosition { didSet { d.set(position.rawValue, forKey: "ren.pos") } }
    @Published var quality: RenderQuality { didSet { d.set(quality.rawValue, forKey: "ren.quality") } }
    @Published var exportSRT: Bool { didSet { d.set(exportSRT, forKey: "ren.srt") } }
    @Published var saveToPhotos: Bool { didSet { d.set(saveToPhotos, forKey: "ren.photos") } }
    @Published var codec: VideoCodec { didSet { d.set(codec.rawValue, forKey: "ren.codec") } }
    @Published var crf: Double { didSet { d.set(crf, forKey: "ren.crf") } }
    @Published var useLogo: Bool { didSet { d.set(useLogo, forKey: "ren.useLogo") } }
    @Published var logoFile: String { didSet { d.set(logoFile, forKey: "ren.logoFile") } }
    @Published var logoX: Double { didSet { d.set(logoX, forKey: "ren.logoX") } }
    @Published var logoY: Double { didSet { d.set(logoY, forKey: "ren.logoY") } }
    @Published var logoWidth: Double { didSet { d.set(logoWidth, forKey: "ren.logoW") } }
    @Published var logoOpacity: Double { didSet { d.set(logoOpacity, forKey: "ren.logoOpacity") } }
    @Published var blurText: String { didSet { d.set(blurText, forKey: "ren.blur") } }
    @Published var cropText: String { didSet { d.set(cropText, forKey: "ren.crop") } }
    @Published var hflip: Bool { didSet { d.set(hflip, forKey: "ren.hflip") } }
    @Published var folderBookmark: Data? { didSet { d.set(folderBookmark, forKey: "ren.folder") } }

    private init() {
        origVolume = d.object(forKey: "ren.orig") as? Double ?? 0.15
        voiceVolume = d.object(forKey: "ren.voice") as? Double ?? 1
        ducking = d.object(forKey: "ren.duck") as? Bool ?? false
        duckingLevel = d.object(forKey: "ren.duckLevel") as? Double ?? 0.5
        musicVolume = d.object(forKey: "ren.music") as? Double ?? 0.3
        burnSubs = d.object(forKey: "ren.burn") as? Bool ?? true
        bilingual = d.object(forKey: "ren.bilingual") as? Bool ?? false
        size = d.object(forKey: "ren.size") as? Double ?? 22
        color = d.string(forKey: "ren.color") ?? "#FFFFFF"
        outlineColor = d.string(forKey: "ren.outlineColor") ?? "#000000"
        outline = d.object(forKey: "ren.outline") as? Double ?? 2
        box = d.object(forKey: "ren.box") as? Bool ?? false
        boxColor = d.string(forKey: "ren.boxColor") ?? "#000000"
        marginV = d.object(forKey: "ren.margin") as? Double ?? 30
        position = SubPosition(rawValue: d.string(forKey: "ren.pos") ?? "") ?? .bottom
        quality = RenderQuality(rawValue: d.string(forKey: "ren.quality") ?? "") ?? .original
        exportSRT = d.object(forKey: "ren.srt") as? Bool ?? true
        saveToPhotos = d.object(forKey: "ren.photos") as? Bool ?? false
        codec = VideoCodec(rawValue: d.string(forKey: "ren.codec") ?? "") ?? .h264
        crf = d.object(forKey: "ren.crf") as? Double ?? 23
        useLogo = d.object(forKey: "ren.useLogo") as? Bool ?? false
        logoFile = d.string(forKey: "ren.logoFile") ?? ""
        logoX = d.object(forKey: "ren.logoX") as? Double ?? 20
        logoY = d.object(forKey: "ren.logoY") as? Double ?? 20
        logoWidth = d.object(forKey: "ren.logoW") as? Double ?? 0
        logoOpacity = d.object(forKey: "ren.logoOpacity") as? Double ?? 1
        blurText = d.string(forKey: "ren.blur") ?? ""
        cropText = d.string(forKey: "ren.crop") ?? ""
        hflip = d.object(forKey: "ren.hflip") as? Bool ?? false
        folderBookmark = d.data(forKey: "ren.folder")
    }

    /// Ảnh logo được chép vào chỗ riêng của app nên vẫn dùng được ở lần mở sau.
    var logoURL: URL? {
        guard !logoFile.isEmpty else { return nil }
        let url = AppPaths.support.appendingPathComponent(logoFile)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    func setLogo(from picked: URL) throws {
        let scoped = picked.startAccessingSecurityScopedResource()
        defer { if scoped { picked.stopAccessingSecurityScopedResource() } }
        let ext = picked.pathExtension.isEmpty ? "png" : picked.pathExtension.lowercased()
        let name = "logo-\(Int(Date().timeIntervalSince1970)).\(ext)"
        let dest = AppPaths.support.appendingPathComponent(name)
        try FileManager.default.copyItem(at: picked, to: dest)
        if let old = logoURL { try? FileManager.default.removeItem(at: old) }
        logoFile = name
        useLogo = true
    }

    /// Thư mục xuất người dùng chọn (nil = thư mục Xuất video của app).
    func resolveFolder(refresh: Bool = true) -> URL? {
        guard let data = folderBookmark else { return nil }
        var stale = false
        guard let url = try? URL(resolvingBookmarkData: data, bookmarkDataIsStale: &stale) else { return nil }
        if refresh, stale, let fresh = try? url.bookmarkData() { folderBookmark = fresh }
        return url
    }

    func setFolder(_ url: URL?) throws {
        guard let url else { folderBookmark = nil; return }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        folderBookmark = try url.bookmarkData()
    }

    var style: SubStyle {
        var s = SubStyle()
        s.size = size
        s.color = UIColor(hex: color)
        s.outlineColor = UIColor(hex: outlineColor)
        s.outline = outline
        s.box = box
        s.boxColor = UIColor(hex: boxColor)
        s.marginV = marginV
        s.position = position
        return s
    }

    struct OptionError: Error { let message: String }

    /// Gom cài đặt bước 4 thành tùy chọn xuất; kèm danh sách hiệu ứng hình để ghi nhật ký.
    /// Dùng chung cho bước 4 và quy trình làm nhiều video.
    func makeOptions(music: URL?) -> Result<(RenderOptions, [String]), OptionError> {
        var o = RenderOptions()
        o.origVolume = origVolume
        o.voiceVolume = voiceVolume
        o.ducking = ducking
        o.duckingLevel = duckingLevel
        o.music = music
        o.musicVolume = musicVolume
        o.burnSubs = burnSubs
        o.style = style
        o.exportSRT = exportSRT
        o.quality = quality
        o.codec = codec
        o.crf = Int(crf.rounded())
        o.hflip = hflip
        switch PixelRect.parseList(blurText) {
        case .success(let list): o.blurBoxes = list
        case .failure(let e): return .failure(OptionError(message: "Làm mờ vùng: " + e.localizedDescription))
        }
        switch PixelRect.parseList(cropText) {
        case .success(let list):
            if list.count > 1 { return .failure(OptionError(message: "Cắt khung chỉ nhận một vùng.")) }
            o.crop = list.first
        case .failure(let e): return .failure(OptionError(message: "Cắt khung: " + e.localizedDescription))
        }
        if useLogo {
            guard let url = logoURL else { return .failure(OptionError(message: "Đã bật chèn logo nhưng chưa chọn ảnh logo.")) }
            o.logo = LogoOptions(url: url, x: logoX, y: logoY, width: logoWidth, opacity: logoOpacity)
        }
        var effects: [String] = []
        if o.crop != nil { effects.append("cắt khung") }
        if o.hflip { effects.append("lật hình") }
        if !o.blurBoxes.isEmpty { effects.append("làm mờ \(o.blurBoxes.count) vùng") }
        if o.logo != nil { effects.append("chèn logo") }
        return .success((o, effects))
    }
}

extension UIColor {
    convenience init(hex: String) {
        var s = hex.trimmingCharacters(in: .whitespaces)
        if s.hasPrefix("#") { s.removeFirst() }
        let v = UInt32(s, radix: 16) ?? 0xFFFFFF
        self.init(red: CGFloat((v >> 16) & 0xFF) / 255, green: CGFloat((v >> 8) & 0xFF) / 255,
                  blue: CGFloat(v & 0xFF) / 255, alpha: 1)
    }

    var hexString: String {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        getRed(&r, green: &g, blue: &b, alpha: &a)
        func c(_ x: CGFloat) -> Int { Int((min(1, max(0, x)) * 255).rounded()) }
        return String(format: "#%02X%02X%02X", c(r), c(g), c(b))
    }
}

/// Màu lưu dạng "#RRGGBB" nhưng chọn bằng bảng màu của iPad.
func hexColorBinding(_ value: Binding<String>) -> Binding<Color> {
    Binding(get: { Color(UIColor(hex: value.wrappedValue)) },
            set: { value.wrappedValue = UIColor($0).hexString })
}

@MainActor
final class RenderEngine: ObservableObject {
    @Published var running = false
    @Published var progress = 0.0
    @Published var stage = ""
    @Published var log: [LogLine] = []
    @Published var output: URL? = nil
    @Published var srtOutput: URL? = nil

    let music = ScopedFile()
    let voiceFile = ScopedFile()
    let outFolder = ScopedFile()
    private var task: Task<Void, Never>?

    func addLog(_ text: String, error: Bool = false) {
        log.append(LogLine(time: Date(), text: text, isError: error))
        if log.count > 400 { log.removeFirst(log.count - 400) }
    }

    func stop() {
        task?.cancel()
        stage = "Đang dừng…"
    }

    func start(_ input: RenderInput, options: RenderOptions, name: String, saveToPhotos: Bool, folder chosen: URL?) {
        guard !running else { return }
        running = true
        progress = 0
        stage = "Đang chuẩn bị…"
        output = nil
        srtOutput = nil
        addLog("Xuất video \(input.video.lastPathComponent)" + (input.voice != nil ? " kèm giọng đọc" : "")
               + (options.music != nil ? ", có nhạc nền" : "") + (options.burnSubs ? ", in phụ đề lên hình" : "") + ".")
        let folder = AudioTools.documentsFolder("Xuất video")
        let dest = folder.appendingPathComponent(name + "_vi.mp4")
        var bg = UIBackgroundTaskIdentifier.invalid
        // Giữ màn hình sáng khi đang chạy: iPad tự khóa màn hình thì app bị dừng sau khoảng 30 giây.
        UIApplication.shared.isIdleTimerDisabled = true
        bg = UIApplication.shared.beginBackgroundTask(withName: "xuat-video") {
            UIApplication.shared.endBackgroundTask(bg)
        }
        JobNotifier.shared.begin("xuat")
        task = Task { [weak self] in
            guard let self else { return }
            var outcome: (String, String)? = nil
            defer {
                self.running = false
                if bg != .invalid { UIApplication.shared.endBackgroundTask(bg) }
                UIApplication.shared.isIdleTimerDisabled = false
                JobNotifier.shared.finish("xuat", title: outcome?.0, body: outcome?.1 ?? "")
            }
            do {
                let started = Date()
                try await VideoRenderer.render(input, options: options, to: dest) { p in
                    Task { @MainActor in
                        guard self.running else { return }
                        self.progress = p
                        self.stage = "Đang xuất video… \(Int(p * 100))%"
                    }
                }
                self.progress = 1
                var final = dest
                var target = folder
                if let chosen {
                    // Chuyển sang thư mục bạn chọn (như ô thư mục xuất của bản Windows).
                    self.outFolder.set(chosen)
                    let moved = chosen.appendingPathComponent(dest.lastPathComponent)
                    do {
                        try? FileManager.default.removeItem(at: moved)
                        try FileManager.default.moveItem(at: dest, to: moved)
                        final = moved
                        target = chosen
                    } catch {
                        self.addLog("Không chuyển được video sang thư mục \(chosen.lastPathComponent), video vẫn ở thư mục Xuất video của app: \(error.localizedDescription)", error: true)
                    }
                }
                self.output = final
                let secs = Int(Date().timeIntervalSince(started))
                self.stage = "Xong sau \(secs) giây"
                outcome = ("Đã xuất xong video", "\(final.lastPathComponent), mất \(clockText(Double(secs))).")
                self.addLog("Đã xuất \(final.lastPathComponent) vào thư mục \(target == folder ? "Xuất video của app" : target.lastPathComponent).")
                if options.exportSRT, !input.cues.isEmpty {
                    let srt = target.appendingPathComponent(name + "_vi.srt")
                    do {
                        // phụ đề đi kèm phải khớp video đã làm chậm
                        try SRTText.data(TimeWarp.cues(input.cues, input.warps)).write(to: srt, options: .atomic)
                        self.srtOutput = srt
                        self.addLog("Đã lưu kèm \(srt.lastPathComponent).")
                    } catch {
                        self.addLog("Không lưu được tệp SRT: \(error.localizedDescription)", error: true)
                    }
                }
                if saveToPhotos {
                    do {
                        try await VideoRenderer.saveToPhotos(final)
                        self.addLog("Đã lưu video vào ứng dụng Ảnh.")
                    } catch {
                        self.addLog(error.localizedDescription, error: true)
                    }
                }
            } catch is CancellationError {
                try? FileManager.default.removeItem(at: dest)
                self.stage = "Đã dừng"
                self.addLog("Đã dừng theo yêu cầu.")
            } catch {
                try? FileManager.default.removeItem(at: dest)
                self.stage = "Lỗi"
                self.addLog(error.localizedDescription, error: true)
                outcome = ("Xuất video bị lỗi", error.localizedDescription)
            }
        }
    }
}

struct RenderView: View {
    @Binding var step: AppStep
    @EnvironmentObject var project: ProjectModel
    @EnvironmentObject var media: MediaStore
    @StateObject private var engine = RenderEngine()
    @StateObject private var settings = RenderSettings.shared
    @StateObject private var player = PlayerModel()
    @Environment(\.horizontalSizeClass) private var hsc

    @State private var picking = false
    @State private var pickKind = PickKind.video
    @State private var useVoice = true
    @State private var musicName = ""
    @State private var otherVoiceName = ""
    @State private var showSettings = false
    @State private var videoDims: CGSize? = nil

    private var compact: Bool { hsc == .compact }

    private var video: URL? { media.video ?? project.videoURL }

    private var voiceURL: URL? {
        guard useVoice else { return nil }
        return engine.voiceFile.url ?? media.voiceTrack
    }

    /// Phụ đề tiếng Việt từ bước 2 (chỉ dòng đã dịch).
    private var cues: [Cue] { project.renderCues(bilingual: settings.bilingual) }

    private var outputName: String {
        if media.video != nil { return media.videoStem }
        if let v = project.videoURL { return v.deletingPathExtension().lastPathComponent }
        return "video"
    }

    var body: some View {
        VStack(spacing: 0) {
            toolbar
            HStack(spacing: 0) {
                ScrollView {
                    VStack(spacing: 12) {
                        if let v = video {
                            previewBox(v)
                        } else {
                            VStack(spacing: 10) {
                                Image(systemName: "film").font(.system(size: 40)).foregroundColor(Theme.progress)
                                Text("Chọn video cần xuất.").foregroundColor(Theme.muted)
                            }
                            .frame(maxWidth: .infinity).padding(.vertical, 40)
                        }
                        inputsBox
                        if let out = engine.output { resultBox(out) }
                    }
                    .padding(10)
                }
                if !compact {
                    Divider()
                    ScrollView { settingsPanel.padding(10) }.frame(width: 360).background(Theme.background)
                }
            }
            StepLogPanel(title: "Tiến độ", lines: engine.log, progress: engine.running ? engine.progress : nil,
                         stage: engine.stage)
                .frame(height: compact ? 150 : 170)
        }
        .fileImporter(isPresented: $picking, allowedContentTypes: pickKind.types) { r in
            guard case .success(let url) = r else { return }
            switch pickKind {
            case .video:
                media.setVideo(url)
                player.open(url)
                engine.addLog("Đã chọn video \(url.lastPathComponent).")
            case .music:
                engine.music.set(url)
                musicName = url.lastPathComponent
            case .voice:
                engine.voiceFile.set(url)
                otherVoiceName = url.lastPathComponent
                useVoice = true
            case .logo:
                do {
                    try settings.setLogo(from: url)
                    engine.addLog("Đã chọn logo \(url.lastPathComponent).")
                } catch {
                    engine.addLog("Không chép được ảnh logo: \(error.localizedDescription)", error: true)
                }
            case .folder:
                do {
                    try settings.setFolder(url)
                    engine.addLog("Video sẽ được lưu vào thư mục \(url.lastPathComponent).")
                } catch {
                    engine.addLog("Không nhớ được thư mục này: \(error.localizedDescription)", error: true)
                }
            }
        }
        .sheet(isPresented: $showSettings) {
            NavigationStack {
                ScrollView { settingsPanel.padding(12) }
                    .background(Theme.background)
                    .navigationTitle("Cài đặt xuất video")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Xong") { showSettings = false } } }
            }
        }
        .onAppear {
            if player.url == nil, let v = video { player.open(v) }
        }
        .onChange(of: video) { v in
            if let v, !engine.running { player.open(v) }
        }
        .task(id: video) {
            videoDims = nil
            guard let v = video, let track = try? await AVURLAsset(url: v).loadTracks(withMediaType: .video).first,
                  let size = try? await track.load(.naturalSize),
                  let tf = try? await track.load(.preferredTransform) else { return }
            let shown = size.applying(tf)
            videoDims = CGSize(width: abs(shown.width).rounded(), height: abs(shown.height).rounded())
        }
    }

    // MARK: thanh công cụ

    private var toolbar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                Button { pick(.video) } label: { Label("Chọn video", systemImage: "film") }
                    .buttonStyle(SoftButtonStyle())
                    .disabled(engine.running)
                if engine.running {
                    Button { engine.stop() } label: { Label("Dừng", systemImage: "stop.fill") }
                        .buttonStyle(PrimaryButtonStyle(color: Theme.danger))
                } else {
                    Button { start() } label: { Label("Xuất video", systemImage: "square.and.arrow.up.on.square") }
                        .buttonStyle(PrimaryButtonStyle())
                        .disabled(video == nil)
                }
                if let out = engine.output {
                    ShareLink(item: out) { Label("Chia sẻ video", systemImage: "square.and.arrow.up") }
                        .buttonStyle(SoftButtonStyle())
                }
                if compact {
                    Button { showSettings = true } label: { Label("Cài đặt", systemImage: "slider.horizontal.3") }
                        .buttonStyle(SoftButtonStyle())
                }
            }
            .padding(.horizontal, 10).padding(.vertical, 8)
        }
    }

    // MARK: xem trước (phụ đề vẽ gần đúng như khi xuất)

    private func previewBox(_ v: URL) -> some View {
        let t = player.time
        // Đang xem video đã xuất thì chữ đã nằm trong hình, không vẽ thêm.
        let showOverlay = settings.burnSubs && (player.url == nil || player.url != engine.output)
        let cue = showOverlay ? cues.first(where: { $0.start <= t && t < $0.end }) : nil
        let text = cue?.text ?? ""
        let second = cue?.second ?? ""
        return GeometryReader { geo in
            ZStack {
                VideoPlayer(player: player.player)
                if !text.isEmpty {
                    let unit = geo.size.height / 288
                    VStack {
                        if settings.position != .top { Spacer() }
                        VStack(spacing: 0) {
                            if !second.isEmpty {
                                Text(second)
                                    .font(.custom("ArialMT", size: max(7, settings.size * unit * 0.78)))
                                    .foregroundColor(Color(red: 1, green: 0.9, blue: 0.55))
                            }
                            Text(text)
                                .font(.custom("ArialMT", size: max(8, settings.size * unit)))
                                .foregroundColor(Color(UIColor(hex: settings.color)))
                        }
                            .multilineTextAlignment(.center)
                            .shadow(color: settings.box ? .clear : Color(UIColor(hex: settings.outlineColor)),
                                    radius: settings.outline * unit * 0.6)
                            .padding(.horizontal, settings.box ? 6 : 0).padding(.vertical, settings.box ? 3 : 0)
                            .background(settings.box ? Color(UIColor(hex: settings.boxColor)).opacity(0.65) : Color.clear)
                            .frame(maxWidth: geo.size.width * 0.9)
                            .padding(settings.position == .middle ? 0 : settings.marginV * unit)
                        if settings.position != .bottom { Spacer() }
                    }
                    .allowsHitTesting(false)
                }
            }
        }
        .frame(height: compact ? 220 : 340)
        .overlay(alignment: .topLeading) {
            SkipButtons(player: player, fullScreenText: { t in
                // Video đã xuất có sẵn chữ trong hình thì không vẽ thêm.
                let burned = player.url != nil && player.url == engine.output
                guard settings.burnSubs && !burned, let c = cues.first(where: { $0.start <= t && t < $0.end }) else { return "" }
                return c.second.isEmpty ? c.text : c.second + "\n" + c.text
            })
        }
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }

    private var inputsBox: some View {
        GroupBoxView(title: "Những gì được ghép") {
            FileRow(label: "Video", name: video?.lastPathComponent ?? "", button: "Chọn") { pick(.video) }
            Toggle("Ghép giọng đọc", isOn: $useVoice)
            if useVoice {
                FileRow(label: "Giọng đọc",
                        name: otherVoiceName.isEmpty ? (media.voiceTrack?.lastPathComponent ?? "") : otherVoiceName,
                        button: "Chọn tệp khác") { pick(.voice) }
                if voiceURL == nil {
                    Text("Chưa có giọng đọc. Tạo ở bước 3, hoặc chọn một tệp âm thanh.")
                        .font(.footnote).foregroundColor(Theme.muted)
                }
            }
            HStack(spacing: 8) {
                FileRow(label: "Nhạc nền", name: musicName, button: "Chọn") { pick(.music) }
                if !musicName.isEmpty {
                    Button { engine.music.set(nil); musicName = "" } label: { Image(systemName: "xmark.circle") }
                        .buttonStyle(.borderless)
                }
            }
            Text(cues.isEmpty ? "Chưa có phụ đề đã dịch (hoặc chưa bật \"File SRT này đã là tiếng Việt\" ở bước 3) nên sẽ không in phụ đề lên hình."
                              : "Có \(cues.count) phụ đề tiếng Việt từ bước 2.")
                .font(.footnote).foregroundColor(Theme.muted)
        }
    }

    private func resultBox(_ out: URL) -> some View {
        GroupBoxView(title: "Đã xuất") {
            Text(out.lastPathComponent).foregroundColor(Theme.text)
            Text("Mở bằng ứng dụng Tệp: Trên iPad > ENT Subtitle Studio > Xuất video.")
                .font(.footnote).foregroundColor(Theme.muted)
            HStack {
                ShareLink(item: out) { Label("Chia sẻ video", systemImage: "square.and.arrow.up") }
                    .buttonStyle(SoftButtonStyle())
                if let srt = engine.srtOutput {
                    ShareLink(item: srt) { Label("Chia sẻ SRT", systemImage: "doc.text") }
                        .buttonStyle(SoftButtonStyle())
                }
                Button { player.open(out) } label: { Label("Xem video đã xuất", systemImage: "play.rectangle") }
                    .buttonStyle(SoftButtonStyle())
            }
        }
    }

    // MARK: cài đặt

    private var settingsPanel: some View {
        VStack(spacing: 12) {
            GroupBoxView(title: "Khi chạy lâu") { BackgroundJobRows() }
            GroupBoxView(title: "Âm thanh") {
                PercentRow(label: "Âm gốc của video", value: $settings.origVolume, range: 0...4)
                PercentRow(label: "Giọng đọc", value: $settings.voiceVolume, range: 0...4)
                Toggle("Giảm âm gốc khi có giọng đọc", isOn: $settings.ducking)
                if settings.ducking {
                    PercentRow(label: "Âm gốc còn lại khi có giọng", value: $settings.duckingLevel, range: 0...1)
                }
                PercentRow(label: "Nhạc nền", value: $settings.musicVolume, range: 0...4)
                Text("Cho tới 400% như bản Windows. Trên 100% là khuếch đại, tiếng quá to sẽ bị chặn ở mức tối đa nên có thể rè.")
                    .font(.footnote).foregroundColor(Theme.muted)
            }
            GroupBoxView(title: "Phụ đề trên hình") {
                Toggle("In phụ đề tiếng Việt lên hình", isOn: $settings.burnSubs)
                if settings.burnSubs {
                    Toggle("Hai thứ tiếng (câu gốc ở trên)", isOn: $settings.bilingual)
                    NumberRow(label: "Cỡ chữ", value: $settings.size, range: 10...60, step: 1, format: "%.0f")
                    ColorPicker("Màu chữ", selection: hexColorBinding($settings.color), supportsOpacity: false)
                    Toggle("Nền hộp sau chữ", isOn: $settings.box)
                    if settings.box {
                        ColorPicker("Màu nền", selection: hexColorBinding($settings.boxColor), supportsOpacity: false)
                    } else {
                        ColorPicker("Màu viền", selection: hexColorBinding($settings.outlineColor), supportsOpacity: false)
                        NumberRow(label: "Độ dày viền", value: $settings.outline, range: 0...6, step: 0.5)
                    }
                    Picker("Vị trí", selection: $settings.position) {
                        ForEach(SubPosition.allCases) { p in Text(p.title).tag(p) }
                    }
                    .pickerStyle(.segmented)
                    NumberRow(label: "Cách mép", value: $settings.marginV, range: 0...120, step: 5, format: "%.0f")
                }
            }
            imageBox
            GroupBoxView(title: "Tệp xuất") {
                Picker("Chất lượng", selection: $settings.quality) {
                    ForEach(RenderQuality.allCases) { q in Text(q.title).tag(q) }
                }
                Picker("Bộ nén", selection: $settings.codec) {
                    ForEach(VideoCodec.allCases) { c in Text(c.title).tag(c) }
                }
                NumberRow(label: "Độ nén (nhỏ = nét hơn)", value: $settings.crf, range: 0...51, step: 1, format: "%.0f")
                HStack(spacing: 8) {
                    FileRow(label: "Lưu vào", name: settings.resolveFolder(refresh: false)?.lastPathComponent ?? "Xuất video (của app)",
                            button: "Chọn thư mục") { pick(.folder) }
                    if settings.folderBookmark != nil {
                        Button { try? settings.setFolder(nil) } label: { Image(systemName: "xmark.circle") }
                            .buttonStyle(.borderless)
                    }
                }
                Toggle("Xuất kèm file SRT", isOn: $settings.exportSRT)
                Toggle("Lưu thêm vào ứng dụng Ảnh", isOn: $settings.saveToPhotos)
                Text("Độ nén giống bản Windows: 23 là mặc định, 18 rất nét (tệp to), 28 tệp nhỏ hơn. iPad dùng bộ nén phần cứng nên không có mục \"Tốc độ xuất\" và \"NVIDIA\". Bỏ trống thư mục thì video nằm ở Tệp > Trên iPad > ENT Subtitle Studio > Xuất video. Nếu bước 3 dùng chế độ làm chậm video, các đoạn đó được làm chậm khi xuất (cả âm gốc và phụ đề).")
                    .font(.footnote).foregroundColor(Theme.muted)
            }
        }
    }

    private var imageBox: some View {
        GroupBoxView(title: "Hình ảnh") {
            Toggle("Chèn logo", isOn: $settings.useLogo)
            if settings.useLogo {
                HStack(spacing: 8) {
                    FileRow(label: "Ảnh logo", name: settings.logoURL == nil ? "" : "Đã chọn",
                            button: "Chọn ảnh") { pick(.logo) }
                    if let u = settings.logoURL, let img = UIImage(contentsOfFile: u.path) {
                        Image(uiImage: img).resizable().scaledToFit().frame(width: 36, height: 36)
                    }
                }
                NumberRow(label: "Cách mép trái (X)", value: $settings.logoX, range: 0...4000, step: 10, format: "%.0f")
                NumberRow(label: "Cách mép trên (Y)", value: $settings.logoY, range: 0...4000, step: 10, format: "%.0f")
                NumberRow(label: "Chiều rộng (0 = cỡ gốc)", value: $settings.logoWidth, range: 0...2000, step: 10, format: "%.0f")
                PercentRow(label: "Độ rõ của logo", value: $settings.logoOpacity, range: 0.05...1)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text("Làm mờ vùng")
                TextField("x,y,rộng,cao; x,y,rộng,cao", text: $settings.blurText)
                    .textFieldStyle(.roundedBorder).keyboardType(.numbersAndPunctuation)
                    .autocorrectionDisabled().textInputAutocapitalization(.never)
                if let err = boxError(settings.blurText, single: false) {
                    Text(err).font(.footnote).foregroundColor(Theme.danger)
                }
            }
            VStack(alignment: .leading, spacing: 4) {
                Text("Cắt khung")
                TextField("x,y,rộng,cao (để trống = giữ nguyên)", text: $settings.cropText)
                    .textFieldStyle(.roundedBorder).keyboardType(.numbersAndPunctuation)
                    .autocorrectionDisabled().textInputAutocapitalization(.never)
                if let err = boxError(settings.cropText, single: true) {
                    Text(err).font(.footnote).foregroundColor(Theme.danger)
                }
            }
            Toggle("Lật ngang hình", isOn: $settings.hflip)
            Text("Số đo bằng điểm ảnh của video gốc, tính từ góc trên bên trái, giống bản Windows\(videoSizeText). Thứ tự làm: cắt khung, lật hình, làm mờ, in phụ đề, chèn logo; vị trí làm mờ và logo tính trên khung đã cắt.")
                .font(.footnote).foregroundColor(Theme.muted)
        }
    }

    private var videoSizeText: String {
        guard let s = videoDims else { return "" }
        return " (video đang chọn cỡ \(Int(s.width))×\(Int(s.height)))"
    }

    private func boxError(_ text: String, single: Bool) -> String? {
        switch PixelRect.parseList(text) {
        case .failure(let e): return e.localizedDescription
        case .success(let list):
            if single && list.count > 1 { return "Cắt khung chỉ nhận một vùng." }
            return nil
        }
    }

    // MARK: hành động

    /// Một hộp chọn tệp cho cả ba loại (SwiftUI trên iOS 16 chỉ chạy đúng một fileImporter mỗi màn hình).
    enum PickKind {
        case video, music, voice, logo, folder
        var types: [UTType] {
            switch self {
            case .video: return [.movie, .video, .mpeg4Movie, .quickTimeMovie]
            case .music, .voice: return [.audio, .mp3, .mpeg4Audio, .wav]
            case .logo: return [.png, .jpeg, .heic, .image]
            case .folder: return [.folder]
            }
        }
    }

    private func pick(_ kind: PickKind) {
        pickKind = kind
        picking = true
    }

    private func start() {
        guard let v = video else { return }
        player.player.pause()
        let voice = voiceURL
        var spans = media.voiceSpans
        var warps: [Warp] = []
        if let vf = voice {
            if vf == media.voiceTrack {
                warps = media.voiceWarps
            } else {
                // Tệp giọng chọn ngoài: đọc tệp nhịp đi kèm nếu có (cùng định dạng với bản Windows).
                do { warps = try TimeWarp.load(for: vf) } catch { engine.addLog(error.localizedDescription, error: true) }
            }
        }
        if voice != media.voiceTrack || spans.isEmpty {
            // Tệp giọng chọn ngoài: lấy mốc phụ đề làm vị trí có giọng.
            spans = TimeWarp.cues(cues, warps).map { ($0.start, $0.end) }
        }
        if !warps.isEmpty {
            engine.addLog("Làm chậm \(warps.count) đoạn video cho câu dài theo tệp giọng đọc.")
        }
        let o: RenderOptions
        switch settings.makeOptions(music: engine.music.url) {
        case .success(let r):
            o = r.0
            if !r.1.isEmpty { engine.addLog("Hình: " + r.1.joined(separator: ", ") + ".") }
        case .failure(let e): engine.addLog(e.message, error: true); return
        }
        let input = RenderInput(video: v, voice: voice, voiceSpans: spans, cues: cues, warps: warps)
        engine.start(input, options: o, name: outputName, saveToPhotos: settings.saveToPhotos,
                     folder: settings.resolveFolder())
    }
}
