// Mục 7. Video: thư viện video kiểu Netflix (nền tối, ảnh lớn, các hàng cuộn ngang).
import SwiftUI
import PhotosUI
import UniformTypeIdentifiers

enum NetflixStyle {
    static let red = Color(hex: 0xE50914)
    static let card = Color(white: 0.14)
    static let panel = Color(white: 0.11)
    static let secondary = Color(white: 0.68)
}

/// Ảnh bìa của video (khung hình trích từ video), có màu nền khi chưa có ảnh.
struct VideoPoster: View {
    let item: VideoItem
    @ObservedObject private var library = VideoLibrary.shared
    var body: some View {
        // Đọc lại khi thư viện báo đổi (ảnh bìa vừa tạo xong).
        let _ = library.items.count
        if let img = UIImage(contentsOfFile: VideoLibrary.posterURL(item.id).path) {
            Image(uiImage: img).resizable().aspectRatio(contentMode: .fill)
        } else {
            ZStack {
                LinearGradient(colors: [Color(white: 0.22), Color(white: 0.1)], startPoint: .topLeading, endPoint: .bottomTrailing)
                Image(systemName: "film").font(.system(size: 28)).foregroundColor(.white.opacity(0.35))
            }
        }
    }
}

struct VideoView: View {
    @EnvironmentObject var project: ProjectModel
    @ObservedObject private var library = VideoLibrary.shared
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.horizontalSizeClass) private var hSize

    enum Filter: String, CaseIterable, Identifiable {
        case all = "Tất cả", watching = "Đang xem", subtitled = "Có phụ đề"
        var id: String { rawValue }
    }

    @State private var filter: Filter? = nil
    @State private var importing = false
    @State private var showPhotos = false
    @State private var photoItem: PhotosPickerItem? = nil
    @State private var searching = false
    @State private var query = ""
    @State private var detail: VideoItem? = nil
    @State private var alertText: String? = nil
    @FocusState private var searchFocused: Bool

    private var wide: Bool { hSize == .regular }
    private var cardWidth: CGFloat { wide ? 250 : 168 }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if library.items.isEmpty {
                emptyState
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 24) {
                        toolbar
                        if searching && !query.trimmingCharacters(in: .whitespaces).isEmpty {
                            grid("Kết quả tìm", searchResults)
                        } else if let filter {
                            grid(filter.rawValue, filtered(filter))
                        } else {
                            if let f = library.featured { hero(f) }
                            if !library.continueWatching.isEmpty {
                                row("Xem tiếp", library.continueWatching, continueStyle: true)
                            }
                            row("Mới thêm", Array(library.recentlyAdded.prefix(12)))
                            if !library.withSubtitles.isEmpty { row("Có phụ đề", library.withSubtitles) }
                            grid("Tất cả video", library.alphabetical)
                        }
                    }
                    .padding(.top, 6).padding(.bottom, 40)
                    .frame(maxWidth: 1200)
                    .frame(maxWidth: .infinity)
                }
            }
            if let busy = library.busy {
                VStack(spacing: 12) {
                    ProgressView().tint(.white)
                    Text(busy).font(.system(size: 15, weight: .medium)).multilineTextAlignment(.center)
                }
                .padding(24)
                .background(RoundedRectangle(cornerRadius: 18).fill(Color(white: 0.12).opacity(0.95)))
            }
        }
        .foregroundColor(.white)
        .environment(\.colorScheme, .dark)
        .fileImporter(isPresented: $importing, allowedContentTypes: VideoLibrary.movieTypes + [.srtSubtitle],
                      allowsMultipleSelection: true) { r in
            switch r {
            case .success(let urls): Task { report(await library.importFiles(urls)) }
            case .failure(let e): alertText = e.localizedDescription
            }
        }
        .photosPicker(isPresented: $showPhotos, selection: $photoItem, matching: .videos)
        .onChange(of: photoItem) { item in
            guard let item else { return }
            photoItem = nil
            library.busy = "Đang lấy video từ Ảnh…"
            Task {
                do {
                    if let m = try await item.loadTransferable(type: PickedMovie.self) {
                        if let e = await library.importMovie(at: m.url, name: m.name) { alertText = e }
                    } else {
                        library.busy = nil
                        alertText = "Không lấy được video này."
                    }
                } catch {
                    library.busy = nil
                    alertText = "Không lấy được video: \(error.localizedDescription)"
                }
            }
        }
        .sheet(item: $detail) { v in
            VideoDetailSheet(id: v.id, play: { item, fromStart in
                detail = nil
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { VideoPlayerScreen.present(item, fromStart: fromStart) }
            })
            .environmentObject(project)
        }
        .alert("Video", isPresented: Binding(get: { alertText != nil }, set: { if !$0 { alertText = nil } })) {
            Button("Đóng", role: .cancel) {}
        } message: { Text(alertText ?? "") }
        .onAppear { library.rescan() }
        // Chỉ dùng khi chụp ảnh thử trên máy ảo.
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name("video.debug.detail"))) { _ in
            detail = library.alphabetical.first
        }
        .onChange(of: scenePhase) { p in if p == .active { library.rescan() } }
    }

    private func report(_ errors: [String]) {
        var lines = errors
        if !library.unmatchedSubtitles.isEmpty {
            lines.append("Chưa biết gắn phụ đề này vào video nào: \(library.unmatchedSubtitles.joined(separator: ", ")). Mở thông tin video rồi chọn Thêm phụ đề.")
        }
        if !lines.isEmpty { alertText = lines.joined(separator: "\n") }
    }

    private var searchResults: [VideoItem] {
        let q = query.trimmingCharacters(in: .whitespaces)
        return library.alphabetical.filter { $0.title.localizedCaseInsensitiveContains(q) }
    }

    private func filtered(_ f: Filter) -> [VideoItem] {
        switch f {
        case .all: return library.alphabetical
        case .watching: return library.continueWatching
        case .subtitled: return library.withSubtitles
        }
    }

    // MARK: Thanh trên cùng

    private var addMenu: some View {
        Menu {
            Button { importing = true } label: { Label("Chọn từ ứng dụng Tệp", systemImage: "folder") }
            Button { showPhotos = true } label: { Label("Chọn từ thư viện Ảnh", systemImage: "photo.on.rectangle") }
        } label: {
            Image(systemName: "plus").font(.system(size: 19, weight: .semibold))
                .frame(width: 40, height: 40).contentShape(Rectangle())
        }
        .accessibilityLabel("Thêm video")
    }

    private var toolbar: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 6) {
                if searching {
                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass").foregroundColor(NetflixStyle.secondary)
                        TextField("Tìm video", text: $query)
                            .focused($searchFocused)
                            .textInputAutocapitalization(.never)
                            .disableAutocorrection(true)
                        Button("Hủy") {
                            query = ""
                            withAnimation { searching = false }
                        }
                        .foregroundColor(.white)
                    }
                    .padding(.horizontal, 12).frame(height: 40)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Color(white: 0.18)))
                } else {
                    Text("Video của tôi").font(.system(size: 28, weight: .heavy))
                    Spacer()
                    Button {
                        withAnimation { searching = true }
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { searchFocused = true }
                    } label: {
                        Image(systemName: "magnifyingglass").font(.system(size: 19, weight: .semibold))
                            .frame(width: 40, height: 40).contentShape(Rectangle())
                    }
                    .accessibilityLabel("Tìm video")
                    addMenu
                }
            }
            if !searching {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(Filter.allCases) { f in
                            let on = filter == f
                            Button {
                                withAnimation(.easeInOut(duration: 0.2)) { filter = on ? nil : f }
                            } label: {
                                HStack(spacing: 6) {
                                    if on { Image(systemName: "xmark").font(.system(size: 11, weight: .bold)) }
                                    Text(f.rawValue).font(.system(size: 14, weight: .semibold))
                                }
                                .padding(.horizontal, 14).frame(height: 34)
                                .background(Capsule().fill(on ? Color.white : Color.clear))
                                .overlay(Capsule().strokeBorder(Color.white.opacity(on ? 0 : 0.45), lineWidth: 1))
                                .foregroundColor(on ? .black : .white)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 16)
    }

    // MARK: Ảnh lớn đầu trang

    private func hero(_ v: VideoItem) -> some View {
        let h: CGFloat = wide ? 420 : 300
        return ZStack(alignment: .bottomLeading) {
            // Khung cố định theo bề ngang màn hình rồi mới đặt ảnh vào, để ảnh rộng
            // không đẩy cả trang tràn ra ngoài (lỗi trên iPhone).
            Color.clear
                .frame(maxWidth: .infinity).frame(height: h)
                .overlay(VideoPoster(item: v))
                .clipped()
            LinearGradient(colors: [.clear, .black.opacity(0.35), .black.opacity(0.92)], startPoint: .top, endPoint: .bottom)
            VStack(alignment: .leading, spacing: 10) {
                if v.inProgress {
                    Text("XEM TIẾP").font(.system(size: 12, weight: .heavy)).kerning(1.5).foregroundColor(NetflixStyle.red)
                } else {
                    Text("MỚI THÊM").font(.system(size: 12, weight: .heavy)).kerning(1.5).foregroundColor(NetflixStyle.red)
                }
                Text(v.title).font(.system(size: wide ? 38 : 28, weight: .heavy)).lineLimit(2)
                    .shadow(color: .black.opacity(0.5), radius: 6)
                meta(v).font(.system(size: 14, weight: .medium)).foregroundColor(Color(white: 0.85))
                if v.inProgress {
                    progressBar(v.progress).frame(width: 220)
                }
                HStack(spacing: 10) {
                    Button { VideoPlayerScreen.present(v) } label: {
                        Label(v.inProgress ? "Xem tiếp" : "Phát", systemImage: "play.fill")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundColor(.black)
                            .padding(.horizontal, 22).frame(height: 44)
                            .background(RoundedRectangle(cornerRadius: 6).fill(Color.white))
                    }
                    Button { detail = v } label: {
                        Label("Thông tin", systemImage: "info.circle")
                            .font(.system(size: 16, weight: .bold))
                            .padding(.horizontal, 20).frame(height: 44)
                            .background(RoundedRectangle(cornerRadius: 6).fill(Color.white.opacity(0.22)))
                    }
                }
                .buttonStyle(.plain)
            }
            .padding(20)
        }
        .frame(height: h)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.white.opacity(0.12), lineWidth: 1))
        .shadow(color: .black, radius: 18, y: 8)
        .padding(.horizontal, 16)
        .contextMenu { contextItems(v) }
    }

    private func meta(_ v: VideoItem) -> some View {
        HStack(spacing: 8) {
            if v.inProgress {
                Text("Còn \(VideoLibrary.lengthText(v.remaining))")
            } else if v.duration > 0 {
                Text(VideoLibrary.lengthText(v.duration))
            }
            if !v.subtitles.isEmpty {
                Text("CC").font(.system(size: 10, weight: .heavy))
                    .padding(.horizontal, 4).padding(.vertical, 1)
                    .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(Color.white.opacity(0.7), lineWidth: 1))
                Text(v.subtitles.count == 1 ? "Có phụ đề" : "\(v.subtitles.count) phụ đề")
            }
        }
    }

    private func progressBar(_ p: Double) -> some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Rectangle().fill(Color.white.opacity(0.28))
                Rectangle().fill(NetflixStyle.red).frame(width: g.size.width * p)
            }
        }
        .frame(height: 3)
    }

    // MARK: Hàng cuộn ngang

    private func row(_ title: String, _ list: [VideoItem], continueStyle: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.system(size: 19, weight: .bold)).padding(.horizontal, 16)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 10) {
                    ForEach(list) { v in card(v, continueStyle: continueStyle) }
                }
                .padding(.horizontal, 16)
            }
        }
    }

    private func grid(_ title: String, _ list: [VideoItem]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.system(size: 19, weight: .bold))
            if list.isEmpty {
                Text("Chưa có video nào ở đây.").foregroundColor(NetflixStyle.secondary).padding(.vertical, 20)
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: cardWidth - 10), spacing: 10, alignment: .top)],
                          alignment: .leading, spacing: 16) {
                    ForEach(list) { v in card(v, continueStyle: v.inProgress, flexible: true) }
                }
            }
        }
        .padding(.horizontal, 16)
    }

    private func card(_ v: VideoItem, continueStyle: Bool, flexible: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Color.clear
                .aspectRatio(16 / 9, contentMode: .fit)
                .overlay(VideoPoster(item: v))
                .clipped()
                .overlay(LinearGradient(colors: [.clear, .black.opacity(0.75)], startPoint: .center, endPoint: .bottom))
                .overlay {
                    if continueStyle {
                        Image(systemName: "play.fill")
                            .font(.system(size: 18, weight: .bold))
                            .frame(width: 42, height: 42)
                            .background(Circle().fill(Color.black.opacity(0.45)))
                            .overlay(Circle().strokeBorder(Color.white, lineWidth: 1.5))
                    }
                }
                .overlay(alignment: .bottom) {
                    VStack(spacing: 4) {
                        HStack {
                            if !v.subtitles.isEmpty {
                                Text("CC").font(.system(size: 9, weight: .heavy))
                                    .padding(.horizontal, 3).padding(.vertical, 1)
                                    .background(RoundedRectangle(cornerRadius: 2).fill(Color.black.opacity(0.55)))
                            }
                            Spacer()
                            if v.duration > 0 {
                                Text(VideoLibrary.timeText(v.duration)).font(.system(size: 11, weight: .semibold))
                                    .padding(.horizontal, 4).padding(.vertical, 1)
                                    .background(RoundedRectangle(cornerRadius: 3).fill(Color.black.opacity(0.55)))
                            }
                        }
                        .padding(.horizontal, 6)
                        if continueStyle { progressBar(v.progress) } else { Color.clear.frame(height: 2) }
                    }
                }
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            HStack(alignment: .top, spacing: 4) {
                Text(v.title).font(.system(size: 13, weight: .semibold)).lineLimit(2)
                    .foregroundColor(Color(white: 0.9))
                Spacer(minLength: 0)
                if continueStyle {
                    Button { detail = v } label: {
                        Image(systemName: "info.circle").font(.system(size: 16))
                            .foregroundColor(NetflixStyle.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .frame(width: flexible ? nil : cardWidth)
        .contentShape(Rectangle())
        .onTapGesture {
            if continueStyle { VideoPlayerScreen.present(v) } else { detail = v }
        }
        .contextMenu { contextItems(v) }
    }

    @ViewBuilder
    private func contextItems(_ v: VideoItem) -> some View {
        Button { VideoPlayerScreen.present(v) } label: {
            Label(v.inProgress ? "Xem tiếp" : "Phát", systemImage: "play.fill")
        }
        if v.inProgress {
            Button { VideoPlayerScreen.present(v, fromStart: true) } label: {
                Label("Xem từ đầu", systemImage: "backward.end")
            }
        }
        Button { detail = v } label: { Label("Thông tin, phụ đề, đổi tên", systemImage: "info.circle") }
    }

    // MARK: Chưa có video

    private var emptyState: some View {
        VStack(spacing: 18) {
            Image(systemName: "play.tv")
                .font(.system(size: 64, weight: .light))
                .foregroundColor(NetflixStyle.red)
            Text("Thư viện video của bạn").font(.system(size: 24, weight: .heavy))
            Text("Thêm video từ ứng dụng Tệp hoặc thư viện Ảnh. Chọn kèm tệp .srt cùng tên để bật phụ đề khi xem. Video được lưu trong máy, ở thư mục Video của app.")
                .font(.system(size: 15))
                .foregroundColor(NetflixStyle.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 460)
            VStack(spacing: 10) {
                Button { importing = true } label: {
                    Label("Chọn từ ứng dụng Tệp", systemImage: "folder")
                        .font(.system(size: 16, weight: .bold)).foregroundColor(.white)
                        .frame(maxWidth: 300).frame(height: 46)
                        .background(RoundedRectangle(cornerRadius: 6).fill(NetflixStyle.red))
                }
                Button { showPhotos = true } label: {
                    Label("Chọn từ thư viện Ảnh", systemImage: "photo.on.rectangle")
                        .font(.system(size: 16, weight: .bold))
                        .frame(maxWidth: 300).frame(height: 46)
                        .background(RoundedRectangle(cornerRadius: 6).fill(Color.white.opacity(0.18)))
                }
            }
            .buttonStyle(.plain)
            .padding(.top, 6)
        }
        .padding(28)
    }
}

// MARK: - Thông tin video

struct VideoDetailSheet: View {
    let id: UUID
    var play: (VideoItem, Bool) -> Void
    @EnvironmentObject var project: ProjectModel
    @ObservedObject private var library = VideoLibrary.shared
    @Environment(\.dismiss) private var dismiss
    @State private var addingSub = false
    @State private var renaming = false
    @State private var newTitle = ""
    @State private var confirmDelete = false
    @State private var alertText: String? = nil

    var body: some View {
        Group {
            if let v = library.item(id) {
                content(v)
            } else {
                Color.black.onAppear { dismiss() }
            }
        }
        .background(Color(white: 0.09).ignoresSafeArea())
        .foregroundColor(.white)
        .environment(\.colorScheme, .dark)
    }

    private func content(_ v: VideoItem) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                ZStack(alignment: .topTrailing) {
                    Color.clear.aspectRatio(16 / 9, contentMode: .fit)
                        .overlay(VideoPoster(item: v)).clipped()
                        .overlay(
                            Button { play(v, false) } label: {
                                Image(systemName: "play.fill").font(.system(size: 26, weight: .bold))
                                    .frame(width: 64, height: 64)
                                    .background(Circle().fill(Color.black.opacity(0.5)))
                                    .overlay(Circle().strokeBorder(Color.white, lineWidth: 2))
                            }
                            .buttonStyle(.plain)
                        )
                    Button { dismiss() } label: {
                        Image(systemName: "xmark").font(.system(size: 14, weight: .bold))
                            .frame(width: 32, height: 32)
                            .background(Circle().fill(Color.black.opacity(0.6)))
                    }
                    .buttonStyle(.plain)
                    .padding(10)
                    .accessibilityLabel("Đóng")
                }

                VStack(alignment: .leading, spacing: 14) {
                    Text(v.title).font(.system(size: 24, weight: .heavy))
                    HStack(spacing: 10) {
                        if v.duration > 0 { Text(VideoLibrary.lengthText(v.duration)) }
                        Text("Thêm ngày \(v.addedAt.formatted(.dateTime.day().month().year()))")
                    }
                    .font(.system(size: 14)).foregroundColor(NetflixStyle.secondary)

                    Button { play(v, false) } label: {
                        Label(v.inProgress ? "Xem tiếp từ \(VideoLibrary.timeText(v.position))" : "Phát", systemImage: "play.fill")
                            .font(.system(size: 16, weight: .bold)).foregroundColor(.black)
                            .frame(maxWidth: .infinity).frame(height: 46)
                            .background(RoundedRectangle(cornerRadius: 6).fill(Color.white))
                    }
                    .buttonStyle(.plain)
                    if v.inProgress {
                        VStack(alignment: .leading, spacing: 6) {
                            GeometryReader { g in
                                ZStack(alignment: .leading) {
                                    Rectangle().fill(Color.white.opacity(0.25))
                                    Rectangle().fill(NetflixStyle.red).frame(width: g.size.width * v.progress)
                                }
                            }
                            .frame(height: 3)
                            Text("Còn \(VideoLibrary.lengthText(v.remaining))").font(.system(size: 13)).foregroundColor(NetflixStyle.secondary)
                        }
                        Button { play(v, true) } label: {
                            Label("Xem từ đầu", systemImage: "backward.end.fill")
                                .font(.system(size: 16, weight: .bold))
                                .frame(maxWidth: .infinity).frame(height: 46)
                                .background(RoundedRectangle(cornerRadius: 6).fill(Color.white.opacity(0.16)))
                        }
                        .buttonStyle(.plain)
                    }

                    subtitles(v)

                    HStack(spacing: 0) {
                        action("Đổi tên", "pencil") { newTitle = v.title; renaming = true }
                        if v.position > 0 {
                            action("Chưa xem", "arrow.uturn.backward") { library.markUnwatched(v.id) }
                        }
                        action("Xóa", "trash", tint: Color(hex: 0xFF6B6B)) { confirmDelete = true }
                    }
                    .padding(.top, 6)
                }
                .padding(.horizontal, 18)
            }
            .padding(.bottom, 30)
        }
        .fileImporter(isPresented: $addingSub, allowedContentTypes: [.srtSubtitle], allowsMultipleSelection: true) { r in
            switch r {
            case .success(let urls):
                Task {
                    let errs = await library.importFiles(urls, attachTo: v.id)
                    if !errs.isEmpty { alertText = errs.joined(separator: "\n") }
                }
            case .failure(let e): alertText = e.localizedDescription
            }
        }
        .alert("Đổi tên video", isPresented: $renaming) {
            TextField("Tên video", text: $newTitle)
            Button("Lưu") { library.rename(v.id, newTitle) }
            Button("Hủy", role: .cancel) {}
        }
        .confirmationDialog("Xóa video này khỏi máy?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Xóa video và phụ đề đi kèm", role: .destructive) {
                library.remove(v.id)
                dismiss()
            }
            Button("Hủy", role: .cancel) {}
        } message: { Text(v.title) }
        .alert("Video", isPresented: Binding(get: { alertText != nil }, set: { if !$0 { alertText = nil } })) {
            Button("Đóng", role: .cancel) {}
        } message: { Text(alertText ?? "") }
    }

    private func subtitles(_ v: VideoItem) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Phụ đề").font(.system(size: 18, weight: .bold)).padding(.bottom, 8)
            subRow("Tắt phụ đề", on: v.chosenSubtitle == nil) { library.setChosenSubtitle(v.id, nil) }
            ForEach(v.subtitles, id: \.self) { s in
                HStack {
                    subRow(VideoPlaybackModel.subtitleLabel(s, video: v), on: v.chosenSubtitle == s) {
                        library.setChosenSubtitle(v.id, s)
                    }
                    Button { library.removeSubtitle(v.id, s) } label: {
                        Image(systemName: "minus.circle").foregroundColor(NetflixStyle.secondary)
                            .frame(width: 36, height: 36)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Bỏ phụ đề \(s)")
                }
            }
            ForEach(library.unmatchedSubtitles, id: \.self) { s in
                Button { library.attachExisting(s, to: v.id) } label: {
                    Label("Gắn \(s)", systemImage: "link").font(.system(size: 15))
                        .frame(maxWidth: .infinity, alignment: .leading).frame(height: 40)
                }
                .buttonStyle(.plain)
            }
            Button { addingSub = true } label: {
                Label("Thêm tệp phụ đề .srt", systemImage: "plus").font(.system(size: 15, weight: .semibold))
                    .frame(maxWidth: .infinity, alignment: .leading).frame(height: 42)
            }
            .buttonStyle(.plain)
            if !project.isEmpty {
                Button {
                    library.attachCues(projectCues, name: project.doc.sourceName ?? v.title, to: v.id)
                } label: {
                    Label("Dùng phụ đề đang mở ở bước 2", systemImage: "character.bubble").font(.system(size: 15, weight: .semibold))
                        .frame(maxWidth: .infinity, alignment: .leading).frame(height: 42)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.white.opacity(0.06)))
    }

    private var projectCues: [Cue] {
        project.doc.entries.compactMap { e in
            guard !e.parseError, let s = e.startSeconds, let end = e.endSeconds else { return nil }
            let t = (e.hasTranslation ? e.translatedText : e.originalText).trimmingCharacters(in: .whitespacesAndNewlines)
            return t.isEmpty ? nil : Cue(start: s, end: end, text: t)
        }
    }

    private func subRow(_ title: String, on: Bool, _ tap: @escaping () -> Void) -> some View {
        Button(action: tap) {
            HStack(spacing: 10) {
                Image(systemName: "checkmark").font(.system(size: 14, weight: .bold)).opacity(on ? 1 : 0).frame(width: 18)
                Text(title).font(.system(size: 15, weight: on ? .bold : .regular)).lineLimit(1)
                Spacer()
            }
            .frame(height: 40).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func action(_ title: String, _ icon: String, tint: Color = .white, _ tap: @escaping () -> Void) -> some View {
        Button(action: tap) {
            VStack(spacing: 6) {
                Image(systemName: icon).font(.system(size: 20))
                Text(title).font(.system(size: 12, weight: .medium))
            }
            .foregroundColor(tint)
            .frame(maxWidth: .infinity).frame(height: 60)
        }
        .buttonStyle(.plain)
    }
}
