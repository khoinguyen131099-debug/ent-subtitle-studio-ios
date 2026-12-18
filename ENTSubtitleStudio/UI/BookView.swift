// Tab Sách: thư viện sách và trình đọc bằng giọng Piper.
import SwiftUI
import UniformTypeIdentifiers

struct BookView: View {
    @ObservedObject private var player = BookPlayer.shared

    var body: some View {
        Group {
            if player.book != nil { BookReaderView() } else { BookLibraryView() }
        }
        .alert("Sách", isPresented: Binding(get: { player.errorText != nil }, set: { if !$0 { player.errorText = nil } })) {
            Button("Đóng", role: .cancel) {}
        } message: { Text(player.errorText ?? "") }
    }
}

// MARK: - Thư viện

struct BookLibraryView: View {
    @ObservedObject private var library = BookLibrary.shared
    @ObservedObject private var player = BookPlayer.shared
    @State private var importing = false
    @State private var pasting = false
    @State private var busy: String? = nil
    @State private var alertText: String? = nil
    @State private var toDelete: BookMeta? = nil
    @State private var renaming: BookMeta? = nil
    @State private var newName = ""
    @State private var showSettings = false

    private var types: [UTType] {
        var t: [UTType] = [.plainText, .utf8PlainText, .text, .html, .epub]
        if let md = UTType(filenameExtension: "md") { t.append(md) }
        return t
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                GroupBoxView(title: "Thêm sách") {
                    ViewThatFits(in: .horizontal) {
                        addButtons(voiceLabel: true)
                        addButtons(voiceLabel: false)
                    }
                    if let busy { HStack { ProgressView(); Text(busy).font(.footnote).foregroundColor(Theme.muted) } }
                    Text("Nhận tệp .txt, .epub, .html. Sách được chia chương và chia câu tự động, đọc bằng giọng Piper ngay trên máy, không cần mạng. Nghe tiếp được khi khóa màn hình; app nhớ chỗ bạn đang đọc.")
                        .font(.footnote).foregroundColor(Theme.muted)
                }
                GroupBoxView(title: "Thư viện (\(library.books.count) cuốn)") {
                    if library.books.isEmpty {
                        Text("Chưa có sách. Thêm tệp truyện .txt hoặc .epub từ ứng dụng Tệp, hoặc dán văn bản.")
                            .font(.subheadline).foregroundColor(Theme.muted)
                        Button("Thêm truyện mẫu để nghe thử") { addDemo() }
                            .buttonStyle(SoftButtonStyle())
                    } else {
                        ForEach(library.books) { b in row(b) }
                    }
                }
            }
            .padding(14)
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: types, allowsMultipleSelection: true) { r in
            switch r {
            case .success(let urls): importFiles(urls)
            case .failure(let e): alertText = e.localizedDescription
            }
        }
        .sheet(isPresented: $pasting) { PasteBookSheet { title, text in addPasted(title, text) } }
        .sheet(isPresented: $showSettings) { BookSettingsSheet() }
        .confirmationDialog("Xóa sách này khỏi máy?", isPresented: Binding(get: { toDelete != nil }, set: { if !$0 { toDelete = nil } }), titleVisibility: .visible) {
            Button("Xóa", role: .destructive) { if let b = toDelete { library.remove(b.id) }; toDelete = nil }
            Button("Hủy", role: .cancel) { toDelete = nil }
        } message: { Text(toDelete?.title ?? "") }
        .alert("Đổi tên sách", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("Tên sách", text: $newName)
            Button("Lưu") { if let b = renaming { library.rename(b.id, to: newName) }; renaming = nil }
            Button("Hủy", role: .cancel) { renaming = nil }
        }
        .alert("Sách", isPresented: Binding(get: { alertText != nil }, set: { if !$0 { alertText = nil } })) {
            Button("Đóng", role: .cancel) {}
        } message: { Text(alertText ?? "") }
    }

    private func row(_ b: BookMeta) -> some View {
        HStack(spacing: 10) {
            Button { Task { await player.open(b) } } label: {
                HStack(spacing: 12) {
                    Image(systemName: "book.closed.fill").font(.system(size: 22)).foregroundColor(Theme.primary)
                        .frame(width: 34)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(b.title).font(.system(size: 16, weight: .semibold)).foregroundColor(Theme.text).lineLimit(2)
                        let ch = b.chapters.isEmpty ? "" : b.chapters[b.chapterIndex(of: b.position)].title
                        Text("\(ch) · \(Int((b.progress * 100).rounded()))%").font(.footnote).foregroundColor(Theme.muted).lineLimit(1)
                        ProgressView(value: b.progress).tint(Theme.progress)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Menu {
                Button { newName = b.title; renaming = b } label: { Label("Đổi tên", systemImage: "pencil") }
                Button(role: .destructive) { toDelete = b } label: { Label("Xóa sách", systemImage: "trash") }
            } label: {
                Image(systemName: "ellipsis.circle").font(.system(size: 20)).foregroundColor(Theme.muted).frame(width: 36, height: 36)
            }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Theme.background))
    }

    private func addButtons(voiceLabel: Bool) -> some View {
        HStack(spacing: 8) {
            Button { importing = true } label: { Label("Thêm tệp", systemImage: "doc.badge.plus").lineLimit(1).fixedSize() }
                .buttonStyle(PrimaryButtonStyle())
            Button { pasting = true } label: { Label("Dán chữ", systemImage: "doc.on.clipboard").lineLimit(1).fixedSize() }
                .buttonStyle(SoftButtonStyle())
            Spacer(minLength: 0)
            Button { showSettings = true } label: {
                if voiceLabel {
                    Label("Giọng đọc", systemImage: "slider.horizontal.3").lineLimit(1).fixedSize()
                } else {
                    Image(systemName: "slider.horizontal.3")
                }
            }
            .buttonStyle(SoftButtonStyle())
            .accessibilityLabel("Giọng đọc")
        }
    }

    private func addDemo() {
        do {
            let b = try library.add(title: "Truyện mẫu: Cây khế", parts: [BookPart(title: nil, text: BookLibrary.demoText)])
            Task { await player.open(b) }
        } catch { alertText = error.localizedDescription }
    }

    private func addPasted(_ title: String, _ text: String) {
        let t = title.isEmpty ? String(text.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: "\n").first?.prefix(60) ?? "") : title
        do {
            let b = try library.add(title: t, parts: [BookPart(title: nil, text: text)])
            Task { await player.open(b) }
        } catch { alertText = error.localizedDescription }
    }

    private func importFiles(_ urls: [URL]) {
        busy = "Đang mở sách…"
        Task {
            var last: BookMeta? = nil
            var errors: [String] = []
            for u in urls {
                busy = "Đang mở \(u.lastPathComponent)…"
                let r: Result<(String, BookText.Built), Error> = await Task.detached(priority: .userInitiated) {
                    do {
                        let f = try BookText.read(u)
                        return .success((f.title, BookText.build(f.parts)))
                    } catch { return .failure(error) }
                }.value
                switch r {
                case .success(let (title, built)):
                    do { last = try library.add(title: title, built: built) } catch { errors.append("\(u.lastPathComponent): \(error.localizedDescription)") }
                case .failure(let e): errors.append("\(u.lastPathComponent): \(e.localizedDescription)")
                }
            }
            busy = nil
            if !errors.isEmpty { alertText = errors.joined(separator: "\n") }
            if urls.count == 1, let last { await player.open(last) }
        }
    }
}

struct PasteBookSheet: View {
    @Environment(\.dismiss) private var dismiss
    let onSave: (String, String) -> Void
    @State private var title = ""
    @State private var text = ""
    var body: some View {
        NavigationStack {
            Form {
                Section("Tên sách (để trống thì lấy dòng đầu)") { TextField("Tên sách", text: $title) }
                Section("Nội dung") { TextEditor(text: $text).frame(minHeight: 260) }
            }
            .navigationTitle("Dán chữ").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Hủy") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Thêm") { onSave(title, text); dismiss() }
                        .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }
}

// MARK: - Trình đọc

struct BookReaderView: View {
    @ObservedObject private var player = BookPlayer.shared
    @ObservedObject private var settings = BookSettings.shared
    @State private var showSettings = false
    @State private var showCast = false
    /// Chữ tự cuộn theo câu đang đọc; tắt khi bạn tự lướt đi chỗ khác.
    @State private var following = true
    /// Vị trí câu đang đọc trên màn hình (nil: đã lướt ra xa, câu đó chưa được vẽ).
    @State private var currentRect: CGRect? = nil
    /// Phần chữ nhìn thấy được (từ dưới hàng nút trên tới trên thanh nghe), theo tọa độ của khung cuộn.
    @State private var visible: ClosedRange<CGFloat> = 0...0
    @State private var lastAbove = false
    /// Câu đang đọc lần trước, để biết câu mới có nằm ngay cạnh hay nhảy xa.
    @State private var lastIndex = -1
    /// Dải tô sáng dùng chung để trượt từ câu này sang câu kế.
    @Namespace private var highlight
    /// Thanh nghe thu nhỏ thành bong bóng nổi để lướt cả trang; bấm bong bóng để mở lại.
    @AppStorage("book.miniBar") private var miniBar = false
    @AppStorage("book.bubbleLeft") private var bubbleLeft = false
    @AppStorage("book.bubbleLift") private var bubbleLift: Double = 0
    @State private var bubbleDrag: CGSize = .zero

    private var book: BookMeta? { player.book }

    var body: some View {
        // Chữ cuộn chạy bên dưới hàng nút trên và thanh nghe nổi ở dưới.
        text
            .safeAreaInset(edge: .top, spacing: 0) { topBar }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if !miniBar {
                    playerBar.transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .overlay {
                if miniBar {
                    GeometryReader { g in
                        bubble(maxLift: max(0, g.size.height - 150))
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: bubbleLeft ? .bottomLeading : .bottomTrailing)
                    }
                    .transition(.scale(scale: 0.4, anchor: bubbleLeft ? .bottomLeading : .bottomTrailing).combined(with: .opacity))
                }
            }
            .animation(.spring(response: 0.38, dampingFraction: 0.82), value: miniBar)
            .sheet(isPresented: $showSettings, onDismiss: { player.settingsChanged() }) { BookSettingsSheet() }
            .sheet(isPresented: $showCast, onDismiss: { player.applyCastChanges() }) { BookCastSheet() }
            #if DEBUG
            .onAppear {
                if ProcessInfo.processInfo.arguments.contains("-castsheet") {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 3) { showCast = true }
                }
                if ProcessInfo.processInfo.arguments.contains("-minibar") { miniBar = true }
            }
            #endif
    }

    /// Bong bóng nghe sách: vòng ngoài là phần sách đã nghe, chấm xanh khi đang đọc.
    /// Bấm để mở lại thanh nghe, nhấn giữ để đọc hoặc tạm dừng, kéo để dời chỗ.
    private func bubble(maxLift: CGFloat) -> some View {
        let progress = book.map { Double(player.current + 1) / Double(max(1, $0.count)) } ?? 0
        return Button {
            miniBar = false
        } label: {
            ZStack {
                Circle().stroke(Theme.muted.opacity(0.25), lineWidth: 4)
                Circle().trim(from: 0, to: min(1, max(0.02, progress)))
                    .stroke(Theme.primary, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Image(systemName: player.playing ? "headphones" : "book.fill")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundColor(Theme.primary)
            }
            .padding(7)
            .frame(width: 64, height: 64)
            .glass(Circle())
            .overlay(alignment: .topTrailing) {
                Image(systemName: player.playing ? "speaker.wave.2.fill" : "pause.fill")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundColor(.white)
                    .frame(width: 22, height: 22)
                    .background(Circle().fill(player.playing ? Theme.progress : Theme.muted))
                    .overlay(Circle().stroke(Color.white.opacity(0.9), lineWidth: 1.5))
                    .offset(x: 2, y: -2)
            }
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button { player.toggle() } label: {
                Label(player.playing ? "Tạm dừng" : "Đọc", systemImage: player.playing ? "pause.fill" : "play.fill")
            }
            Button { player.skip(seconds: -5) } label: { Label("Tua lùi 5 giây", systemImage: "gobackward.5") }
            Button { player.skip(seconds: 5) } label: { Label("Tua tới 5 giây", systemImage: "goforward.5") }
            Button { miniBar = false } label: { Label("Mở thanh nghe", systemImage: "rectangle.expand.vertical") }
        }
        .accessibilityLabel(player.playing ? "Đang đọc. Mở thanh nghe" : "Đang dừng. Mở thanh nghe")
        .padding(.horizontal, 16).padding(.bottom, 14)
        .offset(x: bubbleDrag.width, y: bubbleDrag.height - CGFloat(min(bubbleLift, Double(maxLift))))
        .gesture(
            DragGesture(minimumDistance: 8)
                .onChanged { v in bubbleDrag = v.translation }
                .onEnded { v in
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                        let dx = v.predictedEndTranslation.width
                        if bubbleLeft && dx > 80 { bubbleLeft = false }
                        else if !bubbleLeft && dx < -80 { bubbleLeft = true }
                        bubbleLift = Double(min(maxLift, max(0, CGFloat(min(bubbleLift, Double(maxLift))) - v.translation.height)))
                        bubbleDrag = .zero
                    }
                }
        )
    }

    private var topBar: some View {
        HStack(spacing: 8) {
            Button {
                player.close()
            } label: { Label("Thư viện", systemImage: "chevron.left") }
                .buttonStyle(SoftButtonStyle())
            Text(book?.title ?? "").font(.system(size: 15, weight: .semibold)).lineLimit(1)
                .padding(.horizontal, 14).frame(height: 38)
                .glass(Capsule(), shadow: false)
                .layoutPriority(-1)
            Spacer(minLength: 4)
            Button { showCast = true } label: {
                Image(systemName: "person.2.wave.2").font(.system(size: 15, weight: .semibold))
            }
            .buttonStyle(SoftButtonStyle())
            .accessibilityLabel("Nhân vật và giọng đọc")
            if let b = book, b.chapters.count > 1 {
                Menu {
                    ForEach(Array(b.chapters.enumerated()), id: \.offset) { item in
                        Button(item.element.title) { player.jump(to: item.element.start) }
                    }
                } label: {
                    Label("Chương", systemImage: "list.bullet").labelStyle(.titleAndIcon)
                }
                .buttonStyle(SoftButtonStyle())
            }
        }
        .padding(.horizontal, 14).padding(.top, 2).padding(.bottom, 8)
        .contentShape(Rectangle())
        .onTapGesture {}
    }

    /// Các đoạn của chương đang đọc, mỗi đoạn là các câu (chạm câu để đọc từ đó).
    /// Câu trong trang đọc; lời thoại tô màu theo nam/nữ khi đọc bằng giọng nhân vật.
    private func sentenceText(_ i: Int) -> Text {
        if let a = player.coloredSentence(i) { return Text(a) }
        return Text(player.sentences.indices.contains(i) ? player.sentences[i] : "")
    }

    private func paragraphs(_ r: Range<Int>) -> [[Int]] {
        var out: [[Int]] = []
        var cur: [Int] = []
        for i in r {
            cur.append(i)
            if player.paragraphEnds.indices.contains(i) && player.paragraphEnds[i] { out.append(cur); cur = [] }
        }
        if !cur.isEmpty { out.append(cur) }
        return out
    }

    private var text: some View {
        let b = book
        let k = b?.chapterIndex(of: player.current) ?? 0
        let range = b?.chapterRange(k) ?? 0..<0
        return ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    if let b, b.chapters.indices.contains(k) {
                        Text(b.chapters[k].title).font(.system(size: settings.fontSize + 4, weight: .bold))
                            .foregroundColor(Theme.groupTitle).padding(.bottom, 4)
                    }
                    // Mỗi đoạn mang mã riêng (số âm) để danh sách biết trước cả những đoạn chưa vẽ,
                    // nhờ vậy cuộn được tới đoạn ở rất xa.
                    ForEach(paragraphs(range), id: \.[0].paragraphID) { para in
                        VStack(alignment: .leading, spacing: 2) {
                            ForEach(para, id: \.self) { i in
                                sentenceText(i)
                                    .font(.system(size: settings.fontSize))
                                    .lineSpacing(4)
                                    .foregroundColor(Theme.text)
                                    .padding(.horizontal, 6).padding(.vertical, 3)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .background {
                                        if i == player.current {
                                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                                .fill(Theme.promptButton.opacity(0.55))
                                                .matchedGeometryEffect(id: "toSang", in: highlight)
                                        }
                                    }
                                    .contentShape(Rectangle())
                                    .onTapGesture { player.jump(to: i, play: true) }
                                    .contextMenu { CastSpeakerMenu(sentence: i) }
                                    .background {
                                        if i == player.current {
                                            GeometryReader { g in
                                                Color.clear.preference(key: CurrentSentenceFrame.self, value: g.frame(in: .named("reader")))
                                            }
                                        }
                                    }
                                    .id(i)
                            }
                        }
                    }
                    if let b {
                        HStack {
                            if k > 0 {
                                Button("‹ Chương trước") { player.jump(to: b.chapters[k - 1].start) }.buttonStyle(SoftButtonStyle())
                            }
                            Spacer()
                            if k + 1 < b.chapters.count {
                                Button("Chương sau ›") { player.jump(to: b.chapters[k + 1].start) }.buttonStyle(SoftButtonStyle())
                            }
                        }
                        .padding(.top, 8)
                    }
                }
                .padding(.horizontal, 16).padding(.vertical, 14)
                // Đổi câu: dải tô sáng trượt êm sang câu mới.
                .animation(.spring(response: 0.45, dampingFraction: 0.9), value: player.current)
                .frame(maxWidth: 820)
                .frame(maxWidth: .infinity)
            }
            .coordinateSpace(name: "reader")
            .background(GeometryReader { g in
                let top = g.safeAreaInsets.top, bottom = max(top + 1, g.size.height - g.safeAreaInsets.bottom)
                Color.clear
                    .onAppear { visible = top...bottom }
                    .onChange(of: g.size) { _ in visible = top...bottom }
                    .onChange(of: g.safeAreaInsets) { _ in visible = top...bottom }
            })
            .onPreferenceChange(CurrentSentenceFrame.self) { r in
                currentRect = r
                if let r { lastAbove = r.maxY < visible.lowerBound }
                if !awayFromCurrent { following = true }
            }
            .simultaneousGesture(DragGesture().onChanged { _ in following = false })
            .onChange(of: player.current) { i in
                defer { lastIndex = i }
                guard following else { return }
                follow(i, from: lastIndex, proxy)
            }
            .overlay(alignment: .bottom) {
                if awayFromCurrent && book != nil {
                    Button {
                        following = true
                        reveal(player.current, proxy, anchor: .center, duration: 0.35)
                    } label: {
                        Label("Về chỗ đang đọc", systemImage: currentAbove ? "arrow.up" : "arrow.down")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundColor(.white)
                            .padding(.horizontal, 18).padding(.vertical, 11)
                            .background(Capsule().fill(Theme.primary))
                            .shadow(color: .black.opacity(0.18), radius: 10, y: 4)
                    }
                    .buttonStyle(.plain)
                    .padding(.bottom, 12)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(.easeInOut(duration: 0.2), value: awayFromCurrent)
            .onAppear {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { reveal(player.current, proxy, anchor: .center, duration: nil) }
                #if DEBUG
                BookReaderView.debugLog("mở trang đọc: \(player.sentences.count) câu, đang ở \(player.current)")
                // Chụp ảnh: lướt xuống cuối chương để hiện nút "Về chỗ đang đọc".
                if ProcessInfo.processInfo.arguments.contains("-scrollaway") {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
                        following = false
                        guard let b = player.book else { return }
                        let r = b.chapterRange(b.chapterIndex(of: player.current))
                        BookReaderView.debugLog("lướt đi: câu đang đọc \(player.current), lướt tới \(r.upperBound - 1)")
                        reveal(max(0, r.upperBound - 1), proxy, anchor: .bottom, duration: nil)
                    }
                }
                #endif
            }
        }
    }

    /// Cuộn tới một câu. Danh sách chỉ vẽ các đoạn gần màn hình, nên câu ở xa chưa có chỗ để cuộn tới:
    /// cuộn tới đoạn chứa câu trước (đoạn nào cũng biết được), rồi mới tới đúng câu.
    private func reveal(_ i: Int, _ proxy: ScrollViewProxy, anchor: UnitPoint, duration: Double?) {
        // Câu đang đọc ở phía trên chỗ sắp cuộn tới thì nút Về chỗ đang đọc chỉ mũi tên lên.
        if i != player.current { lastAbove = player.current < i }
        var p = i
        let start = book.map { $0.chapterRange($0.chapterIndex(of: i)).lowerBound } ?? 0
        while p > start, player.paragraphEnds.indices.contains(p - 1), !player.paragraphEnds[p - 1] { p -= 1 }
        func go(_ id: Int) {
            if let d = duration { withAnimation(.easeInOut(duration: d)) { proxy.scrollTo(id, anchor: anchor) } }
            else { proxy.scrollTo(id, anchor: anchor) }
        }
        // Cuộn tới đoạn trước (đoạn nào danh sách cũng biết), chờ vẽ xong rồi mới tới đúng câu.
        proxy.scrollTo(p.paragraphID, anchor: anchor)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { go(i) }
    }

    /// Đọc tới câu kế: chữ đứng yên khi câu mới còn nằm thoải mái trong tầm mắt; câu xuống gần đáy
    /// thì trang cuộn chậm, đưa câu lên khoảng một phần ba màn hình. Nhảy xa thì cuộn thẳng tới.
    private func follow(_ i: Int, from last: Int, _ proxy: ScrollViewProxy) {
        let h = visible.upperBound - visible.lowerBound
        let nearby = last >= 0 && abs(i - last) <= 2
        guard nearby, let r = currentRect, h > 0 else {
            reveal(i, proxy, anchor: .center, duration: 0.35)
            return
        }
        let top = visible.lowerBound, bottom = visible.lowerBound + h * 0.62
        if i > last, r.minY > top + 8, r.maxY < bottom { return }
        if i < last, r.minY > top + h * 0.12, r.maxY < visible.upperBound - 8 { return }
        withAnimation(.easeInOut(duration: 0.7)) {
            proxy.scrollTo(i, anchor: UnitPoint(x: 0.5, y: 0.3))
        }
    }

    /// Câu đang đọc không còn nằm trong phần chữ nhìn thấy (giữa hàng nút trên và thanh nghe dưới).
    private var awayFromCurrent: Bool {
        guard visible.upperBound > 0 else { return false }
        guard let r = currentRect else { return true }
        return r.maxY < visible.lowerBound + 16 || r.minY > visible.upperBound - 16
    }

    private var currentAbove: Bool { lastAbove }

    #if DEBUG
    static func debugLog(_ line: String) { PlayerModel.debug(line) }
    #endif


    private var status: String {
        guard let b = book else { return "" }
        var s = "Câu \(player.current + 1)/\(b.count)"
        if player.loadingVoice { s += " · Đang mở giọng…" }
        else if player.waiting { s += " · Đang chuẩn bị câu…" }
        else if player.playing || player.bufferedSeconds > 0 {
            s += " · Đã chuẩn bị trước \(BookReaderView.time(player.bufferedSeconds / settings.rate))"
        } else { s += " · Bấm ▶ để nghe" }
        return s
    }

    static func time(_ sec: Double) -> String {
        let t = max(0, Int(sec.rounded()))
        return t >= 3600 ? "\(t / 3600) giờ \((t % 3600) / 60) phút" : String(format: "%d:%02d", t / 60, t % 60)
    }

    private var sleepLabel: String {
        if player.sleepChapter { return "Hết chương" }
        if let e = player.sleepEnd { return "\(max(1, Int((e.timeIntervalSinceNow / 60).rounded(.up)))) phút" }
        return "Hẹn giờ"
    }

    private func chip<L: View>(_ label: L) -> some View {
        label.font(.system(size: 13, weight: .semibold))
            .lineLimit(1).fixedSize()
            .padding(.horizontal, 9).frame(minWidth: 34).frame(height: 32)
    }

    private var playerBar: some View {
        VStack(spacing: 8) {
            HStack(spacing: 6) {
                Text(player.message ?? status).font(.footnote).foregroundColor(Theme.muted).lineLimit(1)
                Spacer(minLength: 0)
                Menu {
                    ForEach(BookSettings.rates, id: \.self) { r in
                        Button(BookSettingsSheet.rateText(r)) { player.setRate(r) }
                    }
                } label: {
                    chip(Text(BookSettingsSheet.rateText(settings.rate)))
                        .glass(Capsule(), shadow: false)
                }
                .accessibilityLabel("Tốc độ đọc")
                Menu {
                    Button("Tắt hẹn giờ") { player.setSleep(minutes: 0) }
                    ForEach([15, 30, 45, 60], id: \.self) { m in Button("\(m) phút") { player.setSleep(minutes: m) } }
                    Button("Hết chương này") { player.setSleep(minutes: -1) }
                } label: {
                    chip(Image(systemName: "moon.zzz"))
                        .glass(Capsule(), tint: player.sleepEnd != nil || player.sleepChapter ? Theme.selectedTab : nil, shadow: false)
                }
                .accessibilityLabel(sleepLabel)
                Button { showSettings = true } label: {
                    chip(Image(systemName: "slider.horizontal.3"))
                        .glass(Capsule(), shadow: false)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Giọng đọc và cài đặt")
                Button { miniBar = true } label: {
                    chip(Image(systemName: "chevron.down"))
                        .glass(Capsule(), shadow: false)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Thu nhỏ thanh nghe thành bong bóng")
            }
            ProgressView(value: min(1, player.bufferedSeconds / Double(max(1, settings.aheadMinutes * 60)))).tint(Theme.progress)
            HStack(spacing: 4) {
                Spacer(minLength: 0)
                Button { player.previous() } label: { Image(systemName: "backward.end.fill").font(.system(size: 18)).frame(width: 42, height: 44) }
                    .accessibilityLabel("Câu trước")
                Button { player.skip(seconds: -5) } label: { Image(systemName: "gobackward.5").font(.system(size: 23, weight: .medium)).frame(width: 50, height: 48) }
                    .accessibilityLabel("Tua lùi 5 giây")
                Button { player.toggle() } label: {
                    Image(systemName: player.playing ? "pause.fill" : "play.fill")
                        .font(.system(size: 24, weight: .semibold)).foregroundColor(.white)
                        .frame(width: 58, height: 58)
                        .background(Circle().fill(Theme.primary))
                        .shadow(color: Theme.primary.opacity(0.35), radius: 8, y: 3)
                }
                .padding(.horizontal, 6)
                .accessibilityLabel(player.playing ? "Tạm dừng" : "Đọc")
                Button { player.skip(seconds: 5) } label: { Image(systemName: "goforward.5").font(.system(size: 23, weight: .medium)).frame(width: 50, height: 48) }
                    .accessibilityLabel("Tua tới 5 giây")
                Button { player.nextSentence() } label: { Image(systemName: "forward.end.fill").font(.system(size: 18)).frame(width: 42, height: 44) }
                    .accessibilityLabel("Câu sau")
                Spacer(minLength: 0)
            }
            .foregroundColor(Theme.text)
            if player.sleepEnd != nil || player.sleepChapter {
                Text("Tự tạm dừng: \(sleepLabel)").font(.caption).foregroundColor(Theme.groupTitle)
            }
        }
        .foregroundColor(Theme.text)
        .padding(.horizontal, 14).padding(.top, 12).padding(.bottom, 10)
        .glass(RoundedRectangle(cornerRadius: 28, style: .continuous))
        .frame(maxWidth: 700)
        .padding(.horizontal, 8).padding(.bottom, 6).padding(.top, 4)
        .frame(maxWidth: .infinity)
        .background(EdgeFade(top: false))
        // Chạm vào chỗ trống trên thanh nghe không được lọt xuống câu chữ phía sau.
        .contentShape(Rectangle())
        .onTapGesture {}
    }
}

// MARK: - Giọng đọc và cài đặt

struct BookSettingsSheet: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var settings = BookSettings.shared
    @ObservedObject private var player = BookPlayer.shared
    @State private var voices: [PiperVoice] = []
    @State private var downloading: String? = nil
    @State private var showRules = false
    @State private var showUnknown = false
    @State private var alertText: String? = nil

    static func rateText(_ r: Double) -> String {
        var s = String(format: "%.2f", r)
        while s.hasSuffix("0") { s.removeLast() }
        if s.hasSuffix(".") { s.removeLast() }
        return s.replacingOccurrences(of: ".", with: ",") + "×"
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if voices.isEmpty {
                        Text("Chưa có giọng Piper. Tải một giọng bên dưới (cần mạng một lần).").foregroundColor(Theme.muted)
                    } else {
                        let cur = settings.resolvedVoice(voices)
                        Picker("Giọng", selection: Binding(get: { cur?.name ?? "" }, set: { settings.voice = $0; settings.speaker = 0 })) {
                            ForEach(voices) { v in Text(v.name).tag(v.name) }
                        }
                        if let cur, !cur.speakers.isEmpty {
                            Picker("Người đọc", selection: $settings.speaker) {
                                ForEach(Array(cur.speakers.enumerated()), id: \.offset) { Text($0.element).tag($0.offset) }
                            }
                        }
                        Button { player.sample() } label: { Label("Nghe thử giọng", systemImage: "play.circle") }
                    }
                    ForEach(PiperCatalog.voices.filter { c in !voices.contains { $0.name == c.id } }) { c in
                        Button(downloading == c.id ? "Đang tải giọng \(c.title)…" : "Tải giọng \(c.title) (khoảng \(c.sizeMB) MB)") { download(c) }
                            .disabled(downloading != nil)
                    }
                } header: { Text("Giọng đọc") } footer: {
                    Text("Dùng chung kho giọng Piper với bước 3. Giọng nhập thêm (ví dụ Bông Cúc) ở bước 3 cũng hiện ở đây.")
                }
                Section {
                    Picker("Cách đọc", selection: $settings.style) {
                        ForEach(BookStyle.allCases) { Text($0.title).tag($0) }
                    }
                    Text(settings.style.note).font(.footnote).foregroundColor(Theme.muted)
                } header: { Text("Cách đọc") }
                Section("Tốc độ và khoảng nghỉ") {
                    sliderRow("Tốc độ", value: $settings.rate, range: 0.8...2.0, step: 0.05, text: Self.rateText(settings.rate))
                        .onChange(of: settings.rate) { player.setRate($0) }
                    sliderRow("Nghỉ giữa câu", value: $settings.pauseSentence, range: 0...1, step: 0.05,
                              text: String(format: "%.2f giây", settings.pauseSentence))
                    sliderRow("Nghỉ giữa đoạn", value: $settings.pauseParagraph, range: 0...2, step: 0.05,
                              text: String(format: "%.2f giây", settings.pauseParagraph))
                    Stepper("Chuẩn bị trước \(settings.aheadMinutes) phút", value: $settings.aheadMinutes, in: 1...10)
                }
                Section("Chữ") {
                    sliderRow("Cỡ chữ", value: $settings.fontSize, range: 14...32, step: 1, text: "\(Int(settings.fontSize))")
                }
                Section {
                    Button { showRules = true } label: { Label("Quy tắc đọc (từ điển viết = cách đọc)", systemImage: "text.book.closed") }
                    Button { showUnknown = true } label: { Label("Tìm từ lạ trong sách", systemImage: "magnifyingglass") }
                        .disabled(player.book == nil)
                } header: { Text("Cách đọc từ") } footer: {
                    Text("Dùng chung quy tắc đọc với bước 3, gồm cả bộ từ y khoa. Từ lạ là chữ viết tắt và từ nước ngoài; thêm cách đọc để máy đọc đúng.")
                }
            }
            .navigationTitle("Giọng đọc sách").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Xong") { dismiss() } } }
            .onAppear { voices = PiperVoiceStore.list() }
            .sheet(isPresented: $showRules) { TTSRulesSheet() }
            .sheet(isPresented: $showUnknown) { UnknownWordsSheet() }
            .alert("Giọng đọc", isPresented: Binding(get: { alertText != nil }, set: { if !$0 { alertText = nil } })) {
                Button("Đóng", role: .cancel) {}
            } message: { Text(alertText ?? "") }
        }
    }

    private func sliderRow(_ title: String, value: Binding<Double>, range: ClosedRange<Double>, step: Double, text: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack { Text(title); Spacer(); Text(text).foregroundColor(Theme.muted) }
            Slider(value: value, in: range, step: step)
        }
    }

    private func download(_ c: PiperCatalogVoice) {
        downloading = c.id
        Task {
            let r: Result<[String], Error> = await Task.detached(priority: .userInitiated) {
                do { return .success(try await PiperCatalog.download(c)) } catch { return .failure(error) }
            }.value
            downloading = nil
            voices = PiperVoiceStore.list()
            switch r {
            case .success(let names): if let n = names.first { settings.voice = n; settings.speaker = 0 }
            case .failure(let e): alertText = e.localizedDescription
            }
        }
    }
}

/// Danh sách từ lạ trong sách đang mở, gõ cách đọc rồi lưu vào quy tắc đọc.
struct UnknownWordsSheet: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var player = BookPlayer.shared
    @State private var words: [(word: String, count: Int)]? = nil
    @State private var spoken: [String: String] = [:]
    @State private var saved: Set<String> = []

    var body: some View {
        NavigationStack {
            List {
                if let words {
                    if words.isEmpty {
                        Text("Không có từ lạ.").foregroundColor(Theme.muted)
                    } else {
                        Section {
                            ForEach(words, id: \.word) { w in
                                HStack(spacing: 8) {
                                    VStack(alignment: .leading) {
                                        Text(w.word).font(.system(size: 16, weight: .semibold))
                                        Text("\(w.count) lần").font(.caption).foregroundColor(Theme.muted)
                                    }
                                    .frame(width: 120, alignment: .leading)
                                    TextField("cách đọc", text: Binding(get: { spoken[w.word] ?? "" }, set: { spoken[w.word] = $0 }))
                                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                                    if saved.contains(w.word) {
                                        Image(systemName: "checkmark.circle.fill").foregroundColor(Theme.primary)
                                    } else {
                                        Button("Lưu") { save(w.word) }
                                            .buttonStyle(.borderless)
                                            .disabled((spoken[w.word] ?? "").trimmingCharacters(in: .whitespaces).isEmpty)
                                    }
                                }
                            }
                        } footer: {
                            Text("Những từ này không phải âm tiết tiếng Việt nên máy đọc phỏng theo. Ví dụ: MRI = cộng hưởng từ.")
                        }
                    }
                } else {
                    HStack { ProgressView(); Text("Đang tìm…").foregroundColor(Theme.muted) }
                }
            }
            .navigationTitle("Từ lạ trong sách").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Xong") { dismiss(); if !saved.isEmpty { player.settingsChanged() } } } }
            .task {
                let s = player.sentences
                let rules = VoiceSettings.shared.rules
                let r = await Task.detached(priority: .userInitiated) { BookPlayer.unknownWords(s, rules: rules) }.value
                words = r
            }
        }
    }

    private func save(_ w: String) {
        let v = (spoken[w] ?? "").trimmingCharacters(in: .whitespaces)
        guard !v.isEmpty else { return }
        var r = VNText.loadRules()
        r.pronunciation[w] = v
        try? VNText.saveRules(r)
        saved.insert(w)
    }
}

/// Khung của câu đang đọc trong trình đọc sách (để biết bạn đã lướt đi chỗ khác chưa).
private struct CurrentSentenceFrame: PreferenceKey {
    static var defaultValue: CGRect? = nil
    static func reduce(value: inout CGRect?, nextValue: () -> CGRect?) { value = value ?? nextValue() }
}

private extension Int {
    /// Mã của đoạn văn bắt đầu bằng câu này, khác hẳn mã của từng câu.
    var paragraphID: Int { -1 - self }
}
