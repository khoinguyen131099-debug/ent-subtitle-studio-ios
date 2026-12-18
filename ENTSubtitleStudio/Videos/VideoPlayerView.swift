// Trình phát toàn màn hình của mục 7. Video, kiểu Netflix: chạm hiện nút, chạm đúp tua 10 giây,
// tốc độ, chọn âm thanh và phụ đề (SRT đi kèm hoặc phụ đề có sẵn trong video), nhớ chỗ đang xem.
import SwiftUI
import AVFoundation
import AVKit
import Combine

@MainActor
final class VideoPlaybackModel: ObservableObject {
    let item: VideoItem
    let player: AVPlayer
    @Published var time: Double = 0
    @Published var duration: Double
    @Published var isPlaying = false
    @Published var rate: Float = 1
    @Published var ended = false
    @Published private(set) var cues: [Cue] = []
    @Published private(set) var subtitle: String? = nil
    /// Phụ đề thứ hai (song ngữ).
    @Published private(set) var secondCues: [Cue] = []
    @Published private(set) var second: String? = nil
    @Published private(set) var audioOptions: [AVMediaSelectionOption] = []
    @Published private(set) var legibleOptions: [AVMediaSelectionOption] = []
    @Published private(set) var selectedAudio: AVMediaSelectionOption? = nil
    @Published private(set) var selectedLegible: AVMediaSelectionOption? = nil
    private var audioGroup: AVMediaSelectionGroup? = nil
    private var legibleGroup: AVMediaSelectionGroup? = nil
    private var observer: Any? = nil
    private var bag = Set<AnyCancellable>()
    private var lastSaved: Double = -100
    private var stopped = false

    init(item: VideoItem) {
        self.item = item
        self.duration = item.duration
        player = AVPlayer(url: VideoLibrary.shared.url(item))
        player.appliesMediaSelectionCriteriaAutomatically = false
    }

    static func subtitleLabel(_ file: String, video: VideoItem) -> String {
        var s = (file as NSString).deletingPathExtension
        let base = (video.file as NSString).deletingPathExtension
        if s.lowercased().hasPrefix(base.lowercased()) {
            let rest = String(s.dropFirst(base.count)).trimmingCharacters(in: CharacterSet(charactersIn: " ._-()[]"))
            s = rest.isEmpty ? "Phụ đề đi kèm" : rest
        }
        return s
    }

    func start(fromStart: Bool) {
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        try? AVAudioSession.sharedInstance().setActive(true)
        if let s = item.chosenSubtitle { chooseSubtitle(s) }
        if let s = item.secondSubtitle { chooseSecond(s) }
        observer = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.2, preferredTimescale: 600), queue: .main) { [weak self] t in
            Task { @MainActor in self?.tick(t.seconds) }
        }
        player.publisher(for: \.timeControlStatus)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] s in self?.isPlaying = s != .paused }
            .store(in: &bag)
        NotificationCenter.default.publisher(for: .AVPlayerItemDidPlayToEndTime, object: player.currentItem)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                guard let self else { return }
                self.ended = true
                self.save(force: true)
            }
            .store(in: &bag)
        Task { await loadInfo() }
        if !fromStart, item.inProgress {
            player.seek(to: CMTime(seconds: item.position, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
            time = item.position
        }
        player.play()
    }

    private func loadInfo() async {
        guard let asset = player.currentItem?.asset else { return }
        if let d = try? await asset.load(.duration), d.seconds.isFinite, d.seconds > 0 { duration = d.seconds }
        if let g = try? await asset.loadMediaSelectionGroup(for: .audible) {
            audioGroup = g
            audioOptions = g.options
            selectedAudio = player.currentItem?.currentMediaSelection.selectedMediaOption(in: g)
        }
        if let g = try? await asset.loadMediaSelectionGroup(for: .legible) {
            legibleGroup = g
            legibleOptions = g.options.filter { !$0.hasMediaCharacteristic(.containsOnlyForcedSubtitles) }
            if g.allowsEmptySelection { player.currentItem?.select(nil, in: g) }
            selectedLegible = nil
        }
    }

    private func tick(_ t: Double) {
        guard t.isFinite, !stopped else { return }
        time = t
        if abs(t - lastSaved) >= 5 { save() }
    }

    func save(force: Bool = false) {
        lastSaved = time
        let pos = ended ? duration : time
        VideoLibrary.shared.savePosition(item.id, pos, duration: duration)
    }

    func stop() {
        guard !stopped else { return }
        save(force: true)
        stopped = true
        player.pause()
        if let observer { player.removeTimeObserver(observer) }
        observer = nil
        bag.removeAll()
    }

    func togglePlay() {
        if ended {
            ended = false
            seek(to: 0)
            player.play()
        } else if isPlaying {
            player.pause()
            save(force: true)
        } else {
            player.playImmediately(atRate: rate)
        }
    }

    func skip(_ dx: Double) { seek(to: time + dx) }

    func seek(to t: Double) {
        let target = max(0, min(duration > 0 ? duration - 0.2 : t, t))
        ended = false
        time = target
        player.seek(to: CMTime(seconds: target, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
    }

    func setRate(_ r: Float) {
        rate = r
        player.defaultRate = r
        if isPlaying { player.rate = r }
    }

    func chooseSubtitle(_ name: String?) {
        subtitle = name
        if let g = legibleGroup, g.allowsEmptySelection, name != nil {
            player.currentItem?.select(nil, in: g)
            selectedLegible = nil
        }
        if let name {
            let url = VideoLibrary.shared.subtitleURL(name)
            Task {
                let list = await Task.detached(priority: .userInitiated) { VideoLibrary.loadCues(url) }.value
                if subtitle == name { cues = list }
            }
        } else {
            cues = []
        }
        VideoLibrary.shared.setChosenSubtitle(item.id, name)
    }

    func chooseSecond(_ name: String?) {
        second = name
        if let name {
            let url = VideoLibrary.shared.subtitleURL(name)
            Task {
                let list = await Task.detached(priority: .userInitiated) { VideoLibrary.loadCues(url) }.value
                if second == name { secondCues = list }
            }
        } else {
            secondCues = []
        }
        VideoLibrary.shared.setSecondSubtitle(item.id, name)
    }

    func chooseEmbedded(_ o: AVMediaSelectionOption?) {
        guard let g = legibleGroup else { return }
        if o != nil { subtitle = nil; cues = [] }
        player.currentItem?.select(o, in: g)
        selectedLegible = o
    }

    func chooseAudio(_ o: AVMediaSelectionOption) {
        guard let g = audioGroup else { return }
        player.currentItem?.select(o, in: g)
        selectedAudio = o
    }

    /// Phụ đề đang hiện ở giây t (tìm nhị phân).
    func cue(at t: Double) -> Cue? { Self.find(cues, t) }
    func secondCue(at t: Double) -> Cue? { second == nil ? nil : Self.find(secondCues, t) }

    private static func find(_ cues: [Cue], _ t: Double) -> Cue? {
        var lo = 0, hi = cues.count - 1, found = -1
        while lo <= hi {
            let mid = (lo + hi) / 2
            if cues[mid].start <= t { found = mid; lo = mid + 1 } else { hi = mid - 1 }
        }
        guard found >= 0 else { return nil }
        // Phụ đề có thể chồng nhau: lấy câu gần nhất còn hiệu lực.
        var i = found
        while i >= 0 && found - i < 4 {
            if cues[i].end > t { return cues[i] }
            i -= 1
        }
        return nil
    }
}

/// Lớp vẽ video, không có nút của hệ thống (nút do mình vẽ).
final class PlayerLayerView: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }
    var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
}

struct PlayerSurface: UIViewRepresentable {
    let player: AVPlayer
    var fill: Bool
    func makeUIView(context: Context) -> PlayerLayerView {
        let v = PlayerLayerView()
        v.backgroundColor = .black
        v.playerLayer.player = player
        v.playerLayer.videoGravity = fill ? .resizeAspectFill : .resizeAspect
        return v
    }
    func updateUIView(_ v: PlayerLayerView, context: Context) {
        v.playerLayer.videoGravity = fill ? .resizeAspectFill : .resizeAspect
    }
}

/// Nút AirPlay để phát lên TV.
struct AirPlayButton: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let v = AVRoutePickerView()
        v.tintColor = .white
        v.activeTintColor = UIColor(red: 0.9, green: 0.04, blue: 0.08, alpha: 1)
        v.prioritizesVideoDevices = true
        return v
    }
    func updateUIView(_ v: AVRoutePickerView, context: Context) {}
}

/// Xoay iPhone sang ngang khi xem và trả về dọc khi đóng.
@MainActor
enum PhoneOrientation {
    private static func scene() -> UIWindowScene? {
        UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
    }
    private static func refresh(_ scene: UIWindowScene) {
        var vc = scene.windows.first(where: { $0.isKeyWindow })?.rootViewController ?? scene.windows.first?.rootViewController
        while let v = vc {
            v.setNeedsUpdateOfSupportedInterfaceOrientations()
            vc = v.presentedViewController
        }
    }
    /// Trả về true nếu đã xoay từ dọc sang ngang (để khi đóng thì xoay lại).
    static func landscape() -> Bool {
        guard UIDevice.current.userInterfaceIdiom == .phone, let s = scene(), s.interfaceOrientation.isPortrait else { return false }
        AppDelegate.orientationLock = .landscape
        refresh(s)
        s.requestGeometryUpdate(.iOS(interfaceOrientations: .landscapeRight)) { _ in }
        return true
    }
    static func restore(toPortrait: Bool) {
        guard UIDevice.current.userInterfaceIdiom == .phone, let s = scene() else { return }
        if toPortrait {
            AppDelegate.orientationLock = .portrait
            refresh(s)
            s.requestGeometryUpdate(.iOS(interfaceOrientations: .portrait)) { _ in }
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 600_000_000)
                AppDelegate.orientationLock = nil
                refresh(s)
            }
        } else {
            AppDelegate.orientationLock = nil
            refresh(s)
        }
    }
}

struct VideoPlayerScreen: View {
    @StateObject private var model: VideoPlaybackModel
    var onClose: () -> Void

    @ObservedObject private var library = VideoLibrary.shared
    @State private var controls = true
    @State private var hideTask: Task<Void, Never>? = nil
    @State private var fill = false
    @State private var panel: Panel? = nil
    @State private var scrubbing = false
    @State private var scrub: Double = 0
    @State private var flash: (left: Bool, amount: Int)? = nil
    @State private var flashTask: Task<Void, Never>? = nil
    @State private var rotated = false
    /// Đã tự xử lý chiều xoay (đóng hoặc chuyển sang video kế): khi biến mất thì không xoay nữa.
    @State private var orientationHandled = false
    private let fromStart: Bool

    enum Panel { case speed, tracks }

    init(item: VideoItem, fromStart: Bool = false, onClose: @escaping () -> Void) {
        _model = StateObject(wrappedValue: VideoPlaybackModel(item: item))
        self.fromStart = fromStart
        self.onClose = onClose
    }

    /// Mở trình phát phủ toàn màn hình.
    static func present(_ item: VideoItem, fromStart: Bool = false) {
        withAnimation(.easeInOut(duration: 0.25)) {
            FullScreenPresenter.shared.content = AnyView(
                VideoPlayerScreen(item: item, fromStart: fromStart) {
                    withAnimation(.easeInOut(duration: 0.25)) { FullScreenPresenter.shared.content = nil }
                }
                .id(item.id)
            )
        }
    }

    private var nextItem: VideoItem? {
        let list = library.alphabetical
        guard let i = list.firstIndex(where: { $0.id == model.item.id }), i + 1 < list.count else { return nil }
        return list[i + 1]
    }

    var body: some View {
        GeometryReader { g in
            let big = g.size.width > 700
            ZStack {
                Color.black
                PlayerSurface(player: model.player, fill: fill)
                    .animation(.easeInOut(duration: 0.25), value: fill)
                subtitleView(g)
                tapLayer(g)
                flashView
                if controls && panel == nil && !model.ended {
                    controlsView(g, big: big).transition(.opacity)
                }
                if let panel { panelView(panel, g).transition(.opacity) }
                if model.ended && panel == nil { endView.transition(.opacity) }
            }
            .animation(.easeInOut(duration: 0.2), value: controls)
            .animation(.easeInOut(duration: 0.2), value: panel)
            .animation(.easeInOut(duration: 0.2), value: model.ended)
        }
        .ignoresSafeArea()
        .foregroundColor(.white)
        .environment(\.colorScheme, .dark)
        .statusBarHidden(true)
        .persistentSystemOverlays(.hidden)
        .onAppear {
            model.start(fromStart: fromStart)
            var rotate = !rotated
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("-norotate") { rotate = false }
            #endif
            if rotate { rotated = PhoneOrientation.landscape() }
            scheduleHide()
        }
        .onDisappear {
            model.stop()
            hideTask?.cancel()
            if !orientationHandled && AppDelegate.orientationLock != nil { PhoneOrientation.restore(toPortrait: rotated) }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willResignActiveNotification)) { _ in
            model.save(force: true)
        }
        .onChange(of: model.isPlaying) { playing in
            if playing { scheduleHide() } else { showControls(autoHide: false) }
        }
    }

    // MARK: Phụ đề

    @ViewBuilder
    private func subtitleView(_ g: GeometryProxy) -> some View {
        let main = model.cue(at: model.time)
        let top = model.secondCue(at: model.time)
        if main != nil || top != nil {
            let size = max(17, min(g.size.height * 0.052, 36))
            VStack {
                Spacer()
                VStack(spacing: 2) {
                    if let t = top, t.text != main?.text {
                        Text(t.text)
                            .font(.system(size: size * 0.78, weight: .medium))
                            .foregroundColor(Color(red: 1, green: 0.9, blue: 0.55))
                    }
                    if let c = main {
                        Text(c.text).font(.system(size: size, weight: .semibold))
                    }
                }
                    .multilineTextAlignment(.center)
                    .foregroundColor(.white)
                    .shadow(color: .black, radius: 2, x: 0, y: 1)
                    .shadow(color: .black.opacity(0.9), radius: 5)
                    .padding(.horizontal, 10).padding(.vertical, 3)
                    .background(RoundedRectangle(cornerRadius: 4).fill(Color.black.opacity(0.25)))
                    .frame(maxWidth: g.size.width * 0.86)
                    .padding(.bottom, (controls && panel == nil ? 118 : 30) + g.safeAreaInsets.bottom)
            }
            .frame(maxWidth: .infinity)
            .allowsHitTesting(false)
            .animation(.easeInOut(duration: 0.2), value: controls)
        }
    }

    // MARK: Chạm

    private func tapLayer(_ g: GeometryProxy) -> some View {
        Color.clear
            .contentShape(Rectangle())
            .gesture(
                SpatialTapGesture(count: 2).onEnded { v in
                    guard panel == nil else { return }
                    let left = v.location.x < g.size.width / 2
                    model.skip(left ? -10 : 10)
                    let amount = (flash?.left == left ? flash?.amount ?? 0 : 0) + 10
                    showFlash(left: left, amount: amount)
                }
                .exclusively(before: TapGesture().onEnded {
                    if panel != nil { panel = nil; return }
                    if controls { controls = false } else { showControls(autoHide: true) }
                })
            )
    }

    private func showFlash(left: Bool, amount: Int) {
        flash = (left, amount)
        flashTask?.cancel()
        flashTask = Task {
            try? await Task.sleep(nanoseconds: 800_000_000)
            guard !Task.isCancelled else { return }
            withAnimation { flash = nil }
        }
    }

    @ViewBuilder
    private var flashView: some View {
        if let f = flash {
            HStack {
                if !f.left { Spacer() }
                VStack(spacing: 6) {
                    Image(systemName: f.left ? "gobackward" : "goforward").font(.system(size: 30, weight: .semibold))
                    Text("\(f.amount) giây").font(.system(size: 14, weight: .bold))
                }
                .frame(width: 130, height: 130)
                .background(Circle().fill(Color.white.opacity(0.14)))
                .padding(.horizontal, 60)
                if f.left { Spacer() }
            }
            .allowsHitTesting(false)
            .transition(.opacity)
        }
    }

    private func showControls(autoHide: Bool) {
        controls = true
        if autoHide { scheduleHide() } else { hideTask?.cancel() }
    }

    private func scheduleHide() {
        hideTask?.cancel()
        // Chỉ dùng khi chụp ảnh thử: giữ các nút trên màn hình.
        if ProcessInfo.processInfo.arguments.contains("-keepcontrols") { return }
        hideTask = Task {
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            guard !Task.isCancelled else { return }
            if model.isPlaying && !scrubbing && panel == nil { controls = false }
        }
    }

    private func touch() { if model.isPlaying { scheduleHide() } }

    // MARK: Nút

    private func controlsView(_ g: GeometryProxy, big: Bool) -> some View {
        let ins = g.safeAreaInsets
        return ZStack {
            VStack(spacing: 0) {
                LinearGradient(colors: [.black.opacity(0.75), .clear], startPoint: .top, endPoint: .bottom).frame(height: 120)
                Spacer()
                LinearGradient(colors: [.clear, .black.opacity(0.85)], startPoint: .top, endPoint: .bottom).frame(height: 170)
            }
            .allowsHitTesting(false)

            VStack(spacing: 0) {
                // Trên: đóng, tên video, AirPlay
                HStack(spacing: 12) {
                    Button { close() } label: {
                        Image(systemName: "xmark").font(.system(size: 20, weight: .semibold))
                            .frame(width: 44, height: 44).contentShape(Rectangle())
                    }
                    .accessibilityLabel("Đóng video")
                    Spacer()
                    Text(model.item.title).font(.system(size: 16, weight: .semibold)).lineLimit(1)
                    Spacer()
                    AirPlayButton().frame(width: 44, height: 44)
                }
                .padding(.horizontal, 16 + max(ins.leading, ins.trailing) * 0.6)
                .padding(.top, max(ins.top, 12))

                Spacer()

                // Giữa: lùi 10, phát/dừng, tới 10
                HStack(spacing: big ? 90 : 64) {
                    Button { model.skip(-10); touch() } label: {
                        Image(systemName: "gobackward.10").font(.system(size: big ? 40 : 34, weight: .regular))
                    }
                    .accessibilityLabel("Lùi 10 giây")
                    Button { model.togglePlay(); touch() } label: {
                        Image(systemName: model.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: big ? 58 : 50))
                            .frame(width: 70, height: 70)
                    }
                    .accessibilityLabel(model.isPlaying ? "Tạm dừng" : "Phát")
                    Button { model.skip(10); touch() } label: {
                        Image(systemName: "goforward.10").font(.system(size: big ? 40 : 34, weight: .regular))
                    }
                    .accessibilityLabel("Tới 10 giây")
                }
                .buttonStyle(.plain)

                Spacer()

                // Dưới: thanh thời gian và các nút
                VStack(spacing: 12) {
                    HStack(spacing: 12) {
                        Slider(value: Binding(get: { scrubbing ? scrub : model.time },
                                              set: { scrub = $0 }),
                               in: 0...max(model.duration, 1), onEditingChanged: { editing in
                            if editing {
                                scrub = model.time
                                scrubbing = true
                                hideTask?.cancel()
                            } else {
                                model.seek(to: scrub)
                                scrubbing = false
                                touch()
                            }
                        })
                        .tint(NetflixStyle.red)
                        Text(scrubbing ? VideoLibrary.timeText(scrub) : "-" + VideoLibrary.timeText(max(0, model.duration - model.time)))
                            .font(.system(size: 14, weight: .medium).monospacedDigit())
                            .frame(minWidth: 58, alignment: .trailing)
                    }
                    HStack(spacing: big ? 40 : 22) {
                        bottomButton("gauge.with.dots.needle.67percent", "Tốc độ (\(rateText(model.rate)))") { panel = .speed }
                        bottomButton("captions.bubble", "Âm thanh và phụ đề") { panel = .tracks }
                        bottomButton(fill ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right",
                                     fill ? "Vừa khung" : "Lấp đầy") { fill.toggle(); touch() }
                        if let n = nextItem {
                            bottomButton("forward.end", "Video tiếp") { playNext(n) }
                        }
                    }
                }
                .padding(.horizontal, 20 + max(ins.leading, ins.trailing) * 0.6)
                .padding(.bottom, max(ins.bottom, 14))
            }
        }
    }

    private func bottomButton(_ icon: String, _ title: String, _ tap: @escaping () -> Void) -> some View {
        Button(action: tap) {
            HStack(spacing: 7) {
                Image(systemName: icon).font(.system(size: 17, weight: .medium))
                Text(title).font(.system(size: 14, weight: .semibold)).lineLimit(1)
            }
            .frame(height: 36).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func rateText(_ r: Float) -> String {
        r == Float(Int(r)) ? "\(Int(r))x" : String(format: "%gx", Double(r)).replacingOccurrences(of: ".", with: ",")
    }

    // MARK: Bảng tốc độ, âm thanh và phụ đề

    private func panelView(_ p: Panel, _ g: GeometryProxy) -> some View {
        ZStack(alignment: .topTrailing) {
            Color.black.opacity(0.88).onTapGesture { panel = nil }
            switch p {
            case .speed: speedPanel.frame(maxWidth: .infinity, maxHeight: .infinity)
            case .tracks: tracksPanel(g)
            }
            Button { panel = nil } label: {
                Image(systemName: "xmark").font(.system(size: 20, weight: .semibold))
                    .frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .padding(.top, max(g.safeAreaInsets.top, 14)).padding(.trailing, 20 + g.safeAreaInsets.trailing)
            .accessibilityLabel("Đóng bảng")
        }
    }

    private var speedPanel: some View {
        let rates: [Float] = [0.5, 0.75, 1, 1.25, 1.5, 2]
        return VStack(spacing: 28) {
            Text("Tốc độ phát").font(.system(size: 20, weight: .bold))
            HStack(spacing: 0) {
                ForEach(rates, id: \.self) { r in
                    Button {
                        model.setRate(r)
                        panel = nil
                        touch()
                    } label: {
                        VStack(spacing: 10) {
                            Circle()
                                .strokeBorder(Color.white.opacity(0.7), lineWidth: 1.5)
                                .background(Circle().fill(model.rate == r ? Color.white : Color.clear).padding(4))
                                .frame(width: 22, height: 22)
                            Text(rateText(r) + (r == 1 ? " (thường)" : ""))
                                .font(.system(size: 14, weight: model.rate == r ? .bold : .regular))
                        }
                        .frame(maxWidth: .infinity).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .background(
                Rectangle().fill(Color.white.opacity(0.35)).frame(height: 1).padding(.horizontal, 40).offset(y: -14)
            )
            .frame(maxWidth: 640)
        }
        .padding(.horizontal, 20)
    }

    private func tracksPanel(_ g: GeometryProxy) -> some View {
        HStack(alignment: .top, spacing: 30) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Âm thanh").font(.system(size: 20, weight: .bold)).padding(.bottom, 10)
                if model.audioOptions.count <= 1 {
                    trackRow(model.audioOptions.first?.displayName ?? "Âm thanh gốc", on: true) {}
                } else {
                    ForEach(model.audioOptions, id: \.self) { o in
                        trackRow(o.displayName, on: o == model.selectedAudio) { model.chooseAudio(o) }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            VStack(alignment: .leading, spacing: 4) {
                Text("Phụ đề").font(.system(size: 20, weight: .bold)).padding(.bottom, 10)
                ScrollView {
                    VStack(alignment: .leading, spacing: 4) {
                        trackRow("Tắt", on: model.subtitle == nil && model.selectedLegible == nil) {
                            model.chooseSubtitle(nil)
                            model.chooseEmbedded(nil)
                        }
                        let v = library.item(model.item.id) ?? model.item
                        ForEach(v.subtitles, id: \.self) { s in
                            trackRow(VideoPlaybackModel.subtitleLabel(s, video: v), on: model.subtitle == s) {
                                model.chooseSubtitle(s)
                            }
                        }
                        ForEach(model.legibleOptions, id: \.self) { o in
                            trackRow(o.displayName + " (trong video)", on: o == model.selectedLegible) {
                                model.chooseEmbedded(o)
                                VideoLibrary.shared.setChosenSubtitle(model.item.id, nil)
                            }
                        }
                        if v.subtitles.count >= 2 {
                            Text("Phụ đề thứ hai (hai thứ tiếng)").font(.system(size: 15, weight: .bold))
                                .foregroundColor(NetflixStyle.secondary).padding(.top, 14).padding(.bottom, 4)
                            trackRow("Không dùng", on: model.second == nil) { model.chooseSecond(nil) }
                            ForEach(v.subtitles, id: \.self) { s in
                                trackRow(VideoPlaybackModel.subtitleLabel(s, video: v), on: model.second == s) {
                                    model.chooseSecond(s)
                                }
                            }
                        }
                        if v.subtitles.isEmpty && model.legibleOptions.isEmpty {
                            Text("Video này chưa có phụ đề. Mở Thông tin video trong thư viện để thêm tệp .srt.")
                                .font(.system(size: 14)).foregroundColor(NetflixStyle.secondary)
                                .padding(.top, 8)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: 760)
        .padding(.horizontal, 40 + max(g.safeAreaInsets.leading, g.safeAreaInsets.trailing))
        .padding(.top, max(g.safeAreaInsets.top, 14) + 56)
        .padding(.bottom, 20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private func trackRow(_ title: String, on: Bool, _ tap: @escaping () -> Void) -> some View {
        Button(action: tap) {
            HStack(spacing: 10) {
                Image(systemName: "checkmark").font(.system(size: 14, weight: .bold)).opacity(on ? 1 : 0).frame(width: 18)
                Text(title).font(.system(size: 16, weight: on ? .bold : .regular))
                    .foregroundColor(on ? .white : Color(white: 0.7)).lineLimit(2)
            }
            .frame(minHeight: 40, alignment: .leading).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: Hết video

    private var endView: some View {
        ZStack {
            Color.black.opacity(0.6)
            VStack(spacing: 18) {
                Text(model.item.title).font(.system(size: 20, weight: .bold)).lineLimit(2).multilineTextAlignment(.center)
                HStack(spacing: 14) {
                    Button { model.togglePlay(); scheduleHide() } label: {
                        Label("Xem lại", systemImage: "arrow.counterclockwise")
                            .font(.system(size: 16, weight: .bold))
                            .padding(.horizontal, 22).frame(height: 46)
                            .background(RoundedRectangle(cornerRadius: 6).fill(Color.white.opacity(0.2)))
                    }
                    if let n = nextItem {
                        Button { playNext(n) } label: {
                            Label("Tiếp: \(n.title)", systemImage: "play.fill")
                                .font(.system(size: 16, weight: .bold)).foregroundColor(.black).lineLimit(1)
                                .padding(.horizontal, 22).frame(height: 46)
                                .background(RoundedRectangle(cornerRadius: 6).fill(Color.white))
                        }
                    }
                    Button { close() } label: {
                        Label("Đóng", systemImage: "xmark")
                            .font(.system(size: 16, weight: .bold))
                            .padding(.horizontal, 22).frame(height: 46)
                            .background(RoundedRectangle(cornerRadius: 6).fill(Color.white.opacity(0.2)))
                    }
                }
                .buttonStyle(.plain)
            }
            .padding(30)
        }
    }

    private func playNext(_ n: VideoItem) {
        model.stop()
        // Giữ nguyên chiều xoay: thay trình phát mà không đóng toàn màn hình.
        orientationHandled = true
        let wasRotated = rotated
        FullScreenPresenter.shared.content = AnyView(
            VideoPlayerScreen(item: n, fromStart: !n.inProgress, rotatedAlready: wasRotated) {
                withAnimation(.easeInOut(duration: 0.25)) { FullScreenPresenter.shared.content = nil }
            }
            .id(n.id)
        )
    }

    init(item: VideoItem, fromStart: Bool, rotatedAlready: Bool, onClose: @escaping () -> Void) {
        self.init(item: item, fromStart: fromStart, onClose: onClose)
        _rotated = State(initialValue: rotatedAlready)
    }

    private func close() {
        model.stop()
        orientationHandled = true
        if AppDelegate.orientationLock != nil { PhoneOrientation.restore(toPortrait: rotated) }
        onClose()
    }
}
