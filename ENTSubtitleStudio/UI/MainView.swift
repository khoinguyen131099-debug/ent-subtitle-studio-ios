// Khung chính: thanh tiêu đề có nút ☰; các bước nằm trong menu trượt từ trái (giống menu kênh của Claude Duet).
import SwiftUI

enum AppStep: Int, CaseIterable, Identifiable {
    case capture = 1, translate, voice, video, books, preview, videos, french
    var id: Int { rawValue }

    var title: String {
        switch self {
        case .capture: return "1. Lấy phụ đề"
        case .translate: return "2. Dịch SRT"
        case .voice: return "3. Giọng đọc"
        case .video: return "4. Xuất video"
        case .books: return "5. Sách"
        case .preview: return "6. Xem thử"
        case .videos: return "7. Video"
        case .french: return "8. Tiếng Pháp"
        }
    }

    var subtitle: String {
        switch self {
        case .capture: return "Lấy phụ đề từ video bằng CapCut hoặc ngay trên máy"
        case .translate: return "Dịch phụ đề sang tiếng Việt bằng AI"
        case .voice: return "Đọc phụ đề bằng giọng Piper, tạo rãnh giọng"
        case .video: return "Ghép giọng và phụ đề vào video"
        case .books: return "Nghe sách .txt, .epub bằng giọng Piper"
        case .preview: return "Xem video kèm phụ đề và giọng đọc, chưa cần xuất"
        case .videos: return "Thư viện video của bạn, xem kèm phụ đề SRT"
        case .french: return "Học tiếng Pháp A1: Leçon, từ vựng, động từ, bài tập"
        }
    }

    var icon: String {
        switch self {
        case .capture: return "captions.bubble"
        case .translate: return "character.bubble"
        case .voice: return "waveform"
        case .video: return "film"
        case .books: return "books.vertical"
        case .preview: return "play.rectangle.on.rectangle"
        case .videos: return "play.tv"
        case .french: return "text.book.closed"
        }
    }

    var tint: Color {
        switch self {
        case .capture: return Color(hex: 0xA0456B)
        case .translate: return Color(hex: 0x3D6F95)
        case .voice: return Color(hex: 0x5E9483)
        case .video: return Color(hex: 0xC0702E)
        case .books: return Color(hex: 0x8A6A2E)
        case .preview: return Color(hex: 0x6A4FA0)
        case .videos: return Color(hex: 0xD0262E)
        case .french: return Color(hex: 0x254A9E)
        }
    }
}

struct MainView: View {
    @EnvironmentObject var project: ProjectModel
    @EnvironmentObject var engine: TranslationEngine
    @ObservedObject private var fullScreen = FullScreenPresenter.shared
    @ObservedObject private var frenchLook = FrenchLook.shared
    @State private var step: AppStep = .translate
    @State private var showKeys = false
    @State private var showFrenchSync = false
    @State private var showAbout = false
    @State private var visited: Set<AppStep> = [.translate]

    @State private var menuOpen = false
    @State private var drag: CGFloat = 0

    /// Mục Video và cả mục Tiếng Pháp nền tối kiểu Netflix.
    private var darkStep: Bool { step == .videos || (step == .french && !frenchLook.light) }

    var body: some View {
        // Đọc vùng an toàn (tai thỏ, thanh Home) rồi vẽ toàn màn hình: nội dung chạy dưới tai thỏ,
        // các nút nổi và trong suốt nằm trên.
        GeometryReader { outer in
            let ins = outer.safeAreaInsets
            GeometryReader { geo in
                let w = min(geo.size.width * 0.84, 360 + ins.leading)
                let base: CGFloat = menuOpen ? w : 0
                let offset = min(w, max(0, base + drag))
                let progress = w > 0 ? offset / w : 0
                ZStack(alignment: .topLeading) {
                    sideMenu(width: w - ins.leading)
                        .padding(.top, ins.top).padding(.bottom, ins.bottom).padding(.leading, ins.leading)
                        .frame(width: w, height: geo.size.height, alignment: .top)
                        .opacity(Double(0.4 + 0.6 * progress))
                    content(ins)
                        .frame(width: geo.size.width, height: geo.size.height)
                        .background(darkStep ? Color.black : Theme.background)
                        .overlay(
                            Color.black.opacity(0.28 * Double(progress))
                                .allowsHitTesting(menuOpen)
                                .onTapGesture { setMenu(false) }
                        )
                        .clipShape(RoundedRectangle(cornerRadius: progress > 0 ? max(26 * progress, 12) : 0, style: .continuous))
                        .shadow(color: .black.opacity(0.18 * Double(progress)), radius: 14, x: -4)
                        .scaleEffect(1 - 0.06 * progress, anchor: .leading)
                        .offset(x: offset)
                        .gesture(closeDrag(w), including: menuOpen ? .all : .subviews)
                    // Vuốt từ mép trái để mở menu.
                    if !menuOpen {
                        Color.clear
                            .frame(width: 12 + ins.leading)
                            .frame(maxHeight: .infinity)
                            .contentShape(Rectangle())
                            .gesture(openDrag(w))
                    }
                }
            }
            .ignoresSafeArea(.container)
        }
        // Xem thử toàn màn hình phủ lên mọi thứ, kể cả các nút nổi.
        .overlay {
            if let full = fullScreen.content {
                full.transition(.opacity)
            }
        }
        .statusBarHidden(fullScreen.content != nil)
        // Trang nền tối thì giờ, sóng, pin ở thanh trạng thái chuyển sang màu sáng.
        .onAppear { AppLook.shared.dark = darkStep }
        .onChange(of: darkStep) { AppLook.shared.dark = $0 }
        .background(Color(hex: 0xEDEAE4).ignoresSafeArea())
        .foregroundColor(Theme.text)
        .onChange(of: step) { s in
            visited.insert(s)
            UserDefaults.standard.set(s.rawValue, forKey: "app.step")
        }
        .onAppear {
            restoreLastSession()
            #if DEBUG
            applyDebugLaunchArgs()
            #endif
        }
        .sheet(isPresented: $showKeys) { KeysSheet() }
        .sheet(isPresented: $showFrenchSync) { FrenchSyncSheet() }
        .alert("ENT Subtitle Studio", isPresented: $showAbout) {
            Button("Đóng", role: .cancel) {}
        } message: {
            Text("Phiên bản 5.0 cho iPad và iPhone.\nBản dịch y khoa cần người có chuyên môn rà soát.")
        }
    }

    private func setMenu(_ open: Bool) {
        withAnimation(.spring(response: 0.32, dampingFraction: 0.86)) {
            menuOpen = open
            drag = 0
        }
    }

    private func openDrag(_ w: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 8)
            .onChanged { v in drag = max(0, v.translation.width) }
            .onEnded { v in setMenu(v.translation.width > w * 0.3 || v.predictedEndTranslation.width > w * 0.5) }
    }

    private func closeDrag(_ w: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 8)
            .onChanged { v in drag = min(0, v.translation.width) }
            .onEnded { v in setMenu(!(v.translation.width < -w * 0.25 || v.predictedEndTranslation.width < -w * 0.5)) }
    }

    private func content(_ ins: EdgeInsets) -> some View {
        // Giữ các bước đã mở (như các tab của bản Windows): đổi bước không mất việc đang chạy.
        ZStack {
            ForEach(AppStep.allCases) { s in
                if visited.contains(s) {
                    stepView(s)
                        .opacity(step == s ? 1 : 0)
                        .allowsHitTesting(step == s)
                        .accessibilityHidden(step != s)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.leading, ins.leading).padding(.trailing, ins.trailing)
        // Thanh nút nổi ở trên: nội dung cuộn chạy bên dưới nó và dưới tai thỏ.
        .safeAreaInset(edge: .top, spacing: 0) { header(ins) }
        .safeAreaInset(edge: .bottom, spacing: 0) { Color.clear.frame(height: ins.bottom) }
    }

    private func sideMenu(width: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                Image(systemName: "ear")
                    .font(.system(size: 20, weight: .semibold)).foregroundColor(.white)
                    .frame(width: 42, height: 42)
                    .background(Circle().fill(Theme.primary))
                Text("ENT Subtitle Studio").font(.system(size: 22, weight: .semibold))
                    .lineLimit(1).minimumScaleFactor(0.7)
            }
            .padding(.horizontal, 22).padding(.top, 22).padding(.bottom, 18)
            Rectangle().fill(Theme.borderStrong).frame(height: 1).padding(.horizontal, 18)
            ScrollView {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(AppStep.allCases) { s in menuRow(s) }
                    Rectangle().fill(Theme.border).frame(height: 1).padding(.horizontal, 8).padding(.vertical, 10)
                    menuAction("Khóa API", subtitle: "Khóa cho dịch AI và đọc giọng online", icon: "key") { showKeys = true }
                    menuAction("Đồng bộ tiếng Pháp", subtitle: "Tiến độ mục 8 giữa iPhone và iPad qua iCloud Drive", icon: "arrow.triangle.2.circlepath.icloud") { showFrenchSync = true }
                    menuAction("Giới thiệu", subtitle: "Phiên bản 5.0 cho iPad và iPhone", icon: "info.circle") { showAbout = true }
                }
                .padding(.horizontal, 12).padding(.top, 14)
            }
        }
        .foregroundColor(Color(hex: 0x2B2A28))
    }

    private func menuRow(_ s: AppStep) -> some View {
        Button {
            step = s
            setMenu(false)
        } label: {
            HStack(alignment: .center, spacing: 14) {
                Image(systemName: s.icon)
                    .font(.system(size: 21, weight: .medium)).foregroundColor(s.tint)
                    .frame(width: 34)
                VStack(alignment: .leading, spacing: 3) {
                    Text(s.title).font(.system(size: 18, weight: .semibold)).foregroundColor(Color(hex: 0x2B2A28))
                    Text(s.subtitle).font(.system(size: 13.5)).foregroundColor(Color(hex: 0x6E6A63)).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14).padding(.vertical, 12)
            .background(RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(step == s ? Color(hex: 0xD8D4CC) : Color.clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(step == s ? .isSelected : [])
    }

    private func menuAction(_ title: String, subtitle: String, icon: String, _ action: @escaping () -> Void) -> some View {
        Button {
            setMenu(false)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { action() }
        } label: {
            HStack(spacing: 14) {
                Image(systemName: icon).font(.system(size: 19)).foregroundColor(Color(hex: 0x6E6A63)).frame(width: 34)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.system(size: 16, weight: .medium))
                    Text(subtitle).font(.system(size: 13)).foregroundColor(Color(hex: 0x6E6A63)).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14).padding(.vertical, 9)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// Tắt hẳn app rồi mở lại: về đúng mục đang dùng, và mở lại sách đang nghe dở (không tự đọc).
    private func restoreLastSession() {
        let args = ProcessInfo.processInfo.arguments
        if args.contains("-demo") || args.contains("-tab") { return }
        if let s = AppStep(rawValue: UserDefaults.standard.integer(forKey: "app.step")), s != step {
            visited.insert(s)
            step = s
        }
        Task { await BookPlayer.shared.restoreLastBook() }
    }

    #if DEBUG
    /// Thử giọng theo nhân vật: sách có lời thoại, ghi kết quả phân tích vào nhật ký.
    static func debugCastBook() {
        let text = """
        Chương 1. Chuyến xe sớm
        Trời còn tối, Lan đã dậy nhóm bếp. Mẹ ngồi bên hiên, tay cầm chiếc quạt nan.
        “Con đi sớm thế à?” mẹ hỏi.
        “Dạ, con phải ra bến xe trước sáu giờ,” Lan đáp.
        Ngoài ngõ có tiếng xe máy. Anh Minh dừng lại trước cổng.
        – Lan ơi, nhanh lên kẻo lỡ chuyến! – Minh gọi với vào.
        – Em ra ngay đây – cô nói.
        Mẹ đứng dậy, dúi vào tay Lan gói xôi còn ấm.
        “Đi đường cẩn thận nhé.”
        “Con biết rồi mà mẹ.”
        Chương 2. Bến xe
        Bến xe đông nghịt người. Một cô gái bán vé ngồi sau ô cửa nhỏ.
        “Anh chị đi đâu ạ?” cô gái hỏi.
        Minh đưa tiền qua ô cửa: “Hai vé lên Sa Pa.”
        “Xe chạy lúc sáu giờ mười lăm, anh nhé.”
        Ông lão ngồi cạnh khẽ lẩm bẩm: “Năm nào cũng đông thế này.”
        Lan quay sang hỏi: “Ông cũng lên Sa Pa ạ?”
        “Ừ, ta về thăm con gái,” ông lão cười.
        """
        do {
            let b = try BookLibrary.shared.add(title: "Thử nhân vật", parts: [BookPart(title: nil, text: text)])
            Task {
                await BookPlayer.shared.open(b)
                for _ in 0..<40 where BookPlayer.shared.cast == nil { try? await Task.sleep(nanoseconds: 250_000_000) }
                guard let c = BookPlayer.shared.cast else { PlayerModel.debug("nhân vật: chưa phân tích xong"); return }
                PlayerModel.debug("nhân vật: \(c.characters.map { "\($0.name) (\($0.gender.title), \($0.lines) câu)" }.joined(separator: "; "))")
                for i in c.segments.keys.sorted() {
                    let line = c.segments[i]!.map { s -> String in
                        let who = s.talk ? (c.character(s.who)?.name ?? (s.gender?.title ?? "dẫn")) : "dẫn"
                        return "[\(who)\(s.sure ? "" : "?")] \(s.text)"
                    }.joined(separator: " | ")
                    PlayerModel.debug("câu \(i): \(line)")
                }
                let k = b.chapters.count
                PlayerModel.debug("số chương: \(k)")
                // Thử hạ giọng.
                let sine = (0..<24000).map { Float(sin(Double($0) * 2 * .pi * 440 / 24000)) * 0.3 }
                do {
                    let out = try PitchShift.apply(sine, semitones: -4)
                    let rms = sqrt(out.reduce(0) { $0 + $1 * $1 } / Float(max(1, out.count)))
                    PlayerModel.debug("hạ giọng: vào \(sine.count) mẫu, ra \(out.count) mẫu, rms \(rms)")
                } catch {
                    PlayerModel.debug("hạ giọng lỗi: \(error.localizedDescription)")
                }
                if let p = BookPlayer.shared.aiPlan(chapter: 0) {
                    PlayerModel.debug("AI chương 1: \(p.lines) câu, khoảng \(p.tokens) token")
                }
            }
        } catch {
            PlayerModel.debug("không thêm được sách thử: \(error.localizedDescription)")
        }
    }

    /// Chỉ dùng khi chụp ảnh màn hình trên máy ảo: -demo nạp phụ đề mẫu, -tab N mở bước N, -keys mở bảng khóa API.
    private func applyDebugLaunchArgs() {
        PlayerModel.debug("tham số: \(ProcessInfo.processInfo.arguments.dropFirst().joined(separator: " "))")
        let args = ProcessInfo.processInfo.arguments
        if args.contains("-demo"), project.isEmpty {
            let srt = """
            1
            00:00:01,000 --> 00:00:04,200
            Today we will look at the anatomy of the middle ear.

            2
            00:00:04,400 --> 00:00:08,100
            The tympanic membrane separates the external and middle ear.

            3
            00:00:08,300 --> 00:00:12,000
            Behind it are the three ossicles: malleus, incus and stapes.

            4
            00:00:12,200 --> 00:00:16,500
            Otitis media with effusion is common in young children.

            5
            00:00:16,700 --> 00:00:20,900
            Tympanometry usually shows a flat, type B curve.

            6
            00:00:21,100 --> 00:00:25,000
            Persistent cases may need ventilation tubes.

            """
            try? project.openSRT(data: Data(srt.utf8), name: "tai-giua-demo.srt")
            project.edit(position: 1, text: "Hôm nay chúng ta sẽ tìm hiểu giải phẫu tai giữa.")
            project.edit(position: 2, text: "Màng nhĩ ngăn cách tai ngoài và tai giữa.")
            project.edit(position: 3, text: "Phía sau là ba xương con: xương búa, xương đe và xương bàn đạp.")
        }
        if args.contains("-demovi") {
            // SRT đã là tiếng Việt, chưa dịch: app phải tự bật "File SRT này đã là tiếng Việt".
            let srt = """
            1
            00:00:01,000 --> 00:00:04,200
            Hôm nay chúng ta sẽ tìm hiểu giải phẫu tai giữa.

            2
            00:00:04,400 --> 00:00:08,100
            Màng nhĩ ngăn cách tai ngoài và tai giữa.

            3
            00:00:08,300 --> 00:00:12,000
            Phía sau là ba xương con: xương búa, xương đe và xương bàn đạp.

            4
            00:00:12,200 --> 00:00:16,500
            Viêm tai giữa ứ dịch thường gặp ở trẻ nhỏ.

            """
            try? project.openSRT(data: Data(srt.utf8), name: "tai-giua-tieng-viet.srt")
        }
        if let i = args.firstIndex(of: "-tab"), i + 1 < args.count,
           let n = Int(args[i + 1]), let s = AppStep(rawValue: n) {
            visited.insert(s)
            step = s
        }
        if args.contains("-demobook") {
            if BookLibrary.shared.books.isEmpty {
                var text = BookLibrary.demoText
                if args.contains("-longbook") {
                    let body = BookLibrary.demoText.components(separatedBy: "Chương 2.")[0]
                        .replacingOccurrences(of: "Chương 1. Cây khế", with: "")
                    text = "Chương 1. Cây khế\n" + Array(repeating: body, count: 6).joined(separator: "\n")
                }
                _ = try? BookLibrary.shared.add(title: "Truyện mẫu: Cây khế", parts: [BookPart(title: nil, text: text)])
            }
            if args.contains("-openbook"), let b = BookLibrary.shared.books.first {
                Task {
                    PlayerModel.debug("mở sách mẫu…")
                    await BookPlayer.shared.open(b)
                    PlayerModel.debug("đã mở sách: \(BookPlayer.shared.sentences.count) câu")
                    BookPlayer.shared.jump(to: 2)
                    // Quay video thử: tự chuyển câu mỗi 1,4 giây như đang nghe.
                    if args.contains("-autoadvance") {
                        try? await Task.sleep(nanoseconds: 2_000_000_000)
                        for _ in 0..<14 {
                            BookPlayer.shared.jump(to: BookPlayer.shared.current + 1, play: false)
                            try? await Task.sleep(nanoseconds: 1_400_000_000)
                        }
                    }
                }
            }
        }
        if args.contains("-castbook") { Self.debugCastBook() }
        if args.contains("-playvideo") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
                VideoLibrary.shared.rescan()
                if let v = VideoLibrary.shared.alphabetical.first {
                    PlayerModel.debug("mở video: \(v.title), phụ đề: \(v.subtitles)")
                    VideoPlayerScreen.present(v)
                } else {
                    PlayerModel.debug("thư viện video trống")
                }
            }
        }
        if args.contains("-videodetail") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
                NotificationCenter.default.post(name: .init("video.debug.detail"), object: nil)
            }
        }
        if args.contains("-menu") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { setMenu(true) }
        }
        if args.contains("-keys") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { showKeys = true }
        }
    }
    #endif

    @ViewBuilder
    private func stepView(_ s: AppStep) -> some View {
        switch s {
        case .capture: CaptureView(step: $step)
        case .translate: TranslateView()
        case .voice: VoiceView(step: $step)
        case .video: RenderView(step: $step)
        case .books: BookView()
        case .preview: PreviewView(active: step == .preview)
        case .videos: VideoView()
        case .french: FrenchView()
        }
    }

    private func header(_ ins: EdgeInsets) -> some View {
        HStack(spacing: 10) {
            Button { setMenu(!menuOpen) } label: {
                Image(systemName: "line.3.horizontal")
                    .font(.system(size: 19, weight: .medium))
                    .foregroundColor(darkStep ? .white : Theme.text)
                    .frame(width: 48, height: 48)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .glass(Circle(), interactive: true)
            .accessibilityLabel("Mở menu các bước")
            HStack(spacing: 8) {
                Image(systemName: step.icon).font(.system(size: 17, weight: .medium)).foregroundColor(step.tint)
                Text(step.title).font(.system(size: 17, weight: .semibold)).lineLimit(1)
            }
            .padding(.horizontal, 16)
            .frame(height: 48)
            .glass(Capsule())
            Spacer(minLength: 0)
            Button { showKeys = true } label: {
                Image(systemName: "key")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundColor(darkStep ? .white : Theme.text)
                    .frame(width: 48, height: 48)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .glass(Circle(), interactive: true)
            .accessibilityLabel("Khóa API")
        }
        .padding(.horizontal, 14)
        .padding(.top, ins.top + 4).padding(.bottom, 8)
        .padding(.leading, ins.leading).padding(.trailing, ins.trailing)
        .background(EdgeFade(top: true, dark: darkStep))
        // Mục Video nền tối như Netflix: các nút nổi đổi sang kính tối, chữ trắng.
        .foregroundColor(darkStep ? .white : Theme.text)
        .environment(\.colorScheme, darkStep ? .dark : .light)
    }
}


/// Màu thanh trạng thái theo trang đang mở (nền tối thì chữ sáng).
final class AppLook: ObservableObject {
    static let shared = AppLook()
    @Published var dark = false
}
