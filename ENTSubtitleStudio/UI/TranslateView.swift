// Tab "2. Dịch SRT": thanh công cụ, thanh rà soát, bảng phụ đề, khung Cài đặt dịch, khung Tiến độ/Nhật ký.
import SwiftUI
import UniformTypeIdentifiers

enum ImportMode { case srt, project, video }

enum ReviewTarget: String, CaseIterable, Identifiable {
    case review = "Cần xem lại", failed = "Dòng lỗi", untranslated = "Chưa dịch"
    var id: String { rawValue }

    func matches(_ e: SubtitleEntry) -> Bool {
        switch self {
        case .review: return e.status == .needsReview
        case .failed: return e.status == .failed || (e.parseError)
        case .untranslated: return e.isTranslatable && !e.hasTranslation
        }
    }
}

struct TranslateView: View {
    @EnvironmentObject var project: ProjectModel
    @EnvironmentObject var engine: TranslationEngine
    @Environment(\.horizontalSizeClass) private var hsc

    @State private var selected: Int? = nil
    @State private var scrollRequest: Int? = nil
    @State private var editing: EditTarget? = nil

    @State private var importMode: ImportMode = .srt
    @State private var showImporter = false
    @State private var exportDoc: BytesDocument? = nil
    @State private var exportName = ""
    @State private var exportType: UTType = .srtSubtitle
    @State private var showExporter = false

    @State private var showExportOptions = false
    @State private var showIssues = false
    @State private var showSettingsSheet = false
    @State private var showNewConfirm = false
    @State private var alertText: String? = nil
    @State private var findText = ""
    @State private var showVideo = false
    @StateObject private var player = PlayerModel()

    private var compact: Bool { hsc == .compact }

    var body: some View {
        VStack(spacing: 0) {
            toolbar
            if !project.isEmpty {
                ReviewBar(selected: $selected, scrollRequest: $scrollRequest)
            }
            HStack(spacing: 0) {
                VStack(spacing: 0) {
                    if showVideo, player.url != nil {
                        VideoPreview(player: player)
                            .frame(height: compact ? 210 : 300)
                            .padding(.horizontal, 10).padding(.top, 8)
                    }
                    if project.isEmpty {
                        emptyState
                    } else {
                        SubtitleTableView(selected: $selected, scrollRequest: $scrollRequest, onOpen: open(_:))
                    }
                }
                if !compact {
                    Divider()
                    ScrollView { SettingsPanelView(onOpenIssues: { showIssues = true }) .padding(10) }
                        .frame(width: 340)
                        .background(Theme.background)
                }
            }
            BottomPanelView()
                .frame(height: compact ? 150 : 190)
        }
        .fileImporter(isPresented: $showImporter, allowedContentTypes: importTypes) { result in
            handleImport(result)
        }
        .fileExporter(isPresented: $showExporter, document: exportDoc, contentType: exportType,
                      defaultFilename: exportName) { result in
            switch result {
            case .success(let url): project.addLog("Đã lưu \(url.lastPathComponent).")
            case .failure(let e): alertText = "Không lưu được tệp: \(e.localizedDescription)"
            }
            exportDoc = nil
        }
        .sheet(item: $editing) { t in
            EditSheet(position: t.position, onMove: { pos in
                selected = pos
                scrollRequest = pos
                seekVideo(pos)
            })
        }
        .sheet(isPresented: $showExportOptions) {
            ExportOptionsSheet { policy, encoding in
                showExportOptions = false
                export(policy: policy, encoding: encoding)
            }
        }
        .sheet(isPresented: $showIssues) {
            IssuesSheet { pos in
                showIssues = false
                selected = pos
                scrollRequest = pos
            }
        }
        .sheet(isPresented: $showSettingsSheet) {
            NavigationStack {
                ScrollView { SettingsPanelView(onOpenIssues: { showSettingsSheet = false; showIssues = true }).padding(12) }
                    .background(Theme.background)
                    .navigationTitle("Cài đặt dịch")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Xong") { showSettingsSheet = false } } }
            }
        }
        .confirmationDialog("Bắt đầu dự án mới? Bản dịch hiện tại đã được tự lưu trong phiên này sẽ bị xóa khỏi màn hình.",
                            isPresented: $showNewConfirm, titleVisibility: .visible) {
            Button("Dự án mới", role: .destructive) { project.newProject(); player.close(); showVideo = false }
            Button("Hủy", role: .cancel) {}
        }
        .alert("Thông báo", isPresented: Binding(get: { alertText != nil }, set: { if !$0 { alertText = nil } })) {
            Button("Đóng", role: .cancel) {}
        } message: {
            Text(alertText ?? "")
        }
    }

    // MARK: thanh công cụ

    private var toolbar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                Button { pick(.srt) } label: { Label("Nhập phụ đề", systemImage: "square.and.arrow.down") }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(engine.running)
                Menu {
                    ForEach(SRTParser.selectableEncodings, id: \.self) { c in
                        Button(c.rawValue) { reopen(c) }
                    }
                } label: { Label("Mở lại với bảng mã khác", systemImage: "textformat") }
                    .buttonStyle(SoftButtonStyle())
                    .disabled(project.isEmpty || engine.running || project.sourceBytes == nil)
                Button { showExportOptions = true } label: { Label("Xuất phụ đề", systemImage: "square.and.arrow.up") }
                    .buttonStyle(SoftButtonStyle())
                    .disabled(project.isEmpty)
                Menu {
                    Button { pick(.project) } label: { Label("Mở dự án…", systemImage: "folder") }
                    Button { saveProject() } label: { Label("Lưu dự án…", systemImage: "tray.and.arrow.down") }
                        .disabled(project.isEmpty)
                    Divider()
                    Button(role: .destructive) { showNewConfirm = true } label: { Label("Dự án mới", systemImage: "doc.badge.plus") }
                } label: { Label("Dự án", systemImage: "folder") }
                    .buttonStyle(SoftButtonStyle())
                    .disabled(engine.running)
                Button { project.undo() } label: { Label("Hoàn tác", systemImage: "arrow.uturn.backward") }
                    .buttonStyle(SoftButtonStyle()).disabled(!project.canUndo)
                Button { project.redo() } label: { Image(systemName: "arrow.uturn.forward") }
                    .buttonStyle(SoftButtonStyle()).disabled(!project.canRedo)
                Button {
                    if player.url == nil { pick(.video) } else { showVideo.toggle() }
                } label: { Label(showVideo ? "Ẩn video" : "Xem cùng video", systemImage: "play.rectangle") }
                    .buttonStyle(SoftButtonStyle()).disabled(project.isEmpty)
                if !project.isEmpty {
                    HStack(spacing: 4) {
                        Image(systemName: "magnifyingglass").foregroundColor(Theme.muted)
                        TextField("Tìm trong phụ đề", text: $findText)
                            .textInputAutocapitalization(.never).disableAutocorrection(true)
                            .frame(width: 170)
                            .onSubmit { findNext() }
                        Button { findNext() } label: { Image(systemName: "chevron.down") }.disabled(findText.isEmpty)
                    }
                    .padding(.horizontal, 10).frame(height: 36)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Theme.panel))
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(Theme.borderStrong))
                }
                if compact {
                    Button { showSettingsSheet = true } label: { Label("Cài đặt dịch", systemImage: "slider.horizontal.3") }
                        .buttonStyle(SoftButtonStyle())
                }
            }
            .padding(.horizontal, 10).padding(.vertical, 8)
        }
        .background(Theme.panel)
    }

    private var emptyState: some View {
        VStack(spacing: 14) {
            Image(systemName: "doc.text").font(.system(size: 44)).foregroundColor(Theme.progress)
            Text("Chưa có phụ đề").font(.title3.weight(.semibold))
            Text("Nhập file .srt tiếng Anh từ Tệp, iCloud Drive hoặc USB. App giữ nguyên ID, thời gian và bảng mã của file gốc.")
                .multilineTextAlignment(.center).foregroundColor(Theme.muted).frame(maxWidth: 420)
            Button { pick(.srt) } label: { Label("Nhập phụ đề", systemImage: "square.and.arrow.down") }
                .buttonStyle(PrimaryButtonStyle())
            Button { pick(.project) } label: { Label("Mở dự án đã lưu", systemImage: "folder") }
                .buttonStyle(SoftButtonStyle())
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.background)
    }

    // MARK: thao tác

    private var importTypes: [UTType] {
        switch importMode {
        case .srt: return [.srtSubtitle, .plainText, .text, .data]
        case .project: return [.entProject, .json, .data]
        case .video: return [.movie, .video, .mpeg4Movie, .quickTimeMovie]
        }
    }

    private func pick(_ mode: ImportMode) {
        importMode = mode
        showImporter = true
    }

    private func handleImport(_ result: Result<URL, Error>) {
        switch result {
        case .failure(let e):
            alertText = "Không mở được tệp: \(e.localizedDescription)"
        case .success(let url):
            do {
                switch importMode {
                case .srt:
                    try project.openSRT(data: try readPicked(url), name: url.lastPathComponent)
                    selected = nil
                    if project.doc.hasErrors { showIssues = true }
                case .project:
                    try project.openProject(data: try readPicked(url))
                    selected = nil
                case .video:
                    player.open(url)
                    showVideo = true
                }
            } catch let e as SRTParser.DecodeError {
                if case .failed(let name) = e { alertText = "Không đọc được tệp bằng bảng mã \(name)." }
            } catch {
                alertText = "Không đọc được tệp: \(error.localizedDescription)"
            }
        }
    }

    private func reopen(_ codec: TextCodec) {
        do { try project.reopen(with: codec) } catch { alertText = "Không đọc được với bảng mã \(codec.rawValue)." }
    }

    private func saveProject() {
        do {
            exportDoc = BytesDocument(data: try project.projectData())
            let base = ((project.doc.sourceName ?? "phu-de") as NSString).deletingPathExtension
            exportName = base
            exportType = .entProject
            showExporter = true
        } catch {
            alertText = "Không lưu được dự án: \(error.localizedDescription)"
        }
    }

    private func export(policy: UntranslatedPolicy, encoding: ExportEncoding) {
        var doc = project.doc
        switch SRTExporter.build(&doc, policy: policy, layout: .preserve, encoding: encoding) {
        case .success(let bytes):
            project.doc.issues = doc.issues
            let base = ((project.doc.sourceName ?? "phu-de") as NSString).deletingPathExtension
            exportDoc = BytesDocument(data: Data(bytes))
            exportName = base + ".vi"
            exportType = .srtSubtitle
            showExporter = true
            project.addLog("Đã dựng \(doc.entries.count) phụ đề để xuất.")
        case .failure(let e):
            project.doc.issues = doc.issues
            alertText = e.message
            if case .blocked = e { showIssues = true }
        }
    }

    private func open(_ position: Int) {
        selected = position
        seekVideo(position)
        editing = EditTarget(position: position)
    }

    private func seekVideo(_ position: Int) {
        guard showVideo, let i = project.index(of: position), let t = project.doc.entries[i].startSeconds else { return }
        player.seek(t)
    }

    private func findNext() {
        let q = findText.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return }
        let entries = project.doc.entries
        let start = selected.flatMap { project.index(of: $0) }.map { $0 + 1 } ?? 0
        let order = Array(entries.indices[start...]) + Array(entries.indices[..<start])
        if let i = order.first(where: {
            entries[$0].originalText.localizedCaseInsensitiveContains(q) || entries[$0].translatedText.localizedCaseInsensitiveContains(q)
        }) {
            selected = entries[i].position
            scrollRequest = entries[i].position
        } else {
            alertText = "Không tìm thấy \"\(q)\"."
        }
    }
}

struct EditTarget: Identifiable {
    let position: Int
    var id: Int { position }
}

// MARK: thanh rà soát (như review_bar.py)

struct ReviewBar: View {
    @EnvironmentObject var project: ProjectModel
    @Binding var selected: Int?
    @Binding var scrollRequest: Int?
    @State private var target: ReviewTarget = .review

    var body: some View {
        let matches = project.doc.entries.filter { target.matches($0) }.map { $0.position }
        HStack(spacing: 8) {
            Text("Đi đến").foregroundColor(Theme.muted)
            Picker("", selection: $target) {
                ForEach(ReviewTarget.allCases) { t in Text(t.rawValue).tag(t) }
            }
            .pickerStyle(.segmented)
            .frame(maxWidth: 360)
            Text("\(matches.count) dòng").foregroundColor(Theme.muted).monospacedDigit()
            Spacer(minLength: 4)
            Button { go(matches, forward: false) } label: { Text("◀ Trước") }
                .buttonStyle(SoftButtonStyle()).disabled(matches.isEmpty)
            Button { go(matches, forward: true) } label: { Text("Sau ▶") }
                .buttonStyle(SoftButtonStyle()).disabled(matches.isEmpty)
        }
        .font(.system(size: 14))
        .padding(.horizontal, 10).padding(.vertical, 6)
        .background(Theme.header)
    }

    private func go(_ list: [Int], forward: Bool) {
        guard !list.isEmpty else { return }
        let cur = selected ?? (forward ? 0 : Int.max)
        let next: Int
        if forward {
            next = list.first(where: { $0 > cur }) ?? list[0]
        } else {
            next = list.last(where: { $0 < cur }) ?? list[list.count - 1]
        }
        selected = next
        scrollRequest = next
    }
}
