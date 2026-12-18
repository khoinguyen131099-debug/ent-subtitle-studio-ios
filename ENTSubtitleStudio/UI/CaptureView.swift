// Bước 1. Lấy phụ đề: từ CapCut online hoặc nhận dạng trên máy, xem video kèm phụ đề, chuyển sang bước 2.
import SwiftUI
import AVKit
import UniformTypeIdentifiers

final class CaptureSettings: ObservableObject {
    static let shared = CaptureSettings()
    private let d = UserDefaults.standard

    @Published var source: CaptureSource { didSet { d.set(source.rawValue, forKey: "cap.source") } }
    @Published var capcutLanguage: String { didSet { d.set(capcutLanguage, forKey: "cap.ccLang") } }
    @Published var localLanguage: String { didSet { d.set(localLanguage, forKey: "cap.localLang") } }
    @Published var onDevice: Bool { didSet { d.set(onDevice, forKey: "cap.onDevice") } }
    @Published var hintTopic: String { didSet { d.set(hintTopic, forKey: "cap.hints") } }
    @Published var maxChars: Double { didSet { d.set(maxChars, forKey: "cap.maxChars") } }
    @Published var maxLines: Double { didSet { d.set(maxLines, forKey: "cap.maxLines") } }
    @Published var maxDuration: Double { didSet { d.set(maxDuration, forKey: "cap.maxDur") } }
    @Published var pauseSplit: Double { didSet { d.set(pauseSplit, forKey: "cap.pause") } }

    private init() {
        source = CaptureSource(rawValue: d.string(forKey: "cap.source") ?? "") ?? .capcut
        capcutLanguage = d.string(forKey: "cap.ccLang") ?? "auto"
        localLanguage = d.string(forKey: "cap.localLang") ?? "en-US"
        onDevice = d.object(forKey: "cap.onDevice") as? Bool ?? true
        hintTopic = d.string(forKey: "cap.hints") ?? "tai"
        maxChars = d.object(forKey: "cap.maxChars") as? Double ?? 42
        maxLines = d.object(forKey: "cap.maxLines") as? Double ?? 2
        maxDuration = d.object(forKey: "cap.maxDur") as? Double ?? 7
        pauseSplit = d.object(forKey: "cap.pause") as? Double ?? 0.6
    }

    var limits: SegmentLimits {
        var l = SegmentLimits()
        l.maxChars = Int(maxChars)
        l.maxLines = Int(maxLines)
        l.maxDuration = maxDuration
        l.pauseSplit = pauseSplit
        return l
    }

    /// Từ tiếng Anh trong bảng thuật ngữ đã chọn: gợi ý cho bộ nhận dạng của Apple.
    var hints: [String] {
        guard !hintTopic.isEmpty, let topic = GlossaryStore.load(hintTopic) else { return [] }
        return topic.pairs.map { $0.0 }
    }
}

struct CaptureView: View {
    @Binding var step: AppStep
    @EnvironmentObject var project: ProjectModel
    @EnvironmentObject var media: MediaStore
    @StateObject private var engine = CaptureEngine()
    @StateObject private var settings = CaptureSettings.shared
    @StateObject private var player = PlayerModel()
    @Environment(\.horizontalSizeClass) private var hsc

    @State private var showPicker = false
    @State private var pickDraft = false
    @State private var showExporter = false
    @State private var exportDoc: BytesDocument? = nil
    @State private var askCapCut = false
    @State private var showSettings = false
    @State private var showVideo = true
    @State private var editing: Cue? = nil
    @State private var replaceAsk = false
    @State private var alertText: String? = nil
    @State private var showBatch = false
    @ObservedObject private var batch = BatchRunner.shared

    private var compact: Bool { hsc == .compact }

    var body: some View {
        VStack(spacing: 0) {
            toolbar
            HStack(spacing: 0) {
                VStack(spacing: 0) {
                    if showVideo, player.url != nil {
                        preview.frame(height: compact ? 210 : 300).padding(.horizontal, 10).padding(.top, 8)
                    }
                    cueList
                }
                if !compact {
                    Divider()
                    ScrollView { settingsPanel.padding(10) }.frame(width: 340).background(Theme.background)
                }
            }
            StepLogPanel(title: "Tiến độ", lines: engine.log, progress: engine.running ? engine.progress : nil,
                         stage: engine.stage)
                .frame(height: compact ? 150 : 180)
        }
        .fileImporter(isPresented: $showPicker, allowedContentTypes: pickDraft ? [.json] : UTType.mediaFiles) { result in
            guard case .success(let url) = result else { return }
            if pickDraft {
                openDraft(url)
            } else {
                media.setVideo(url)
                player.open(url)
                engine.addLog("Đã chọn \(url.lastPathComponent).")
            }
        }
        .fileExporter(isPresented: $showExporter, document: exportDoc, contentType: .srtSubtitle,
                      defaultFilename: media.videoStem + ".srt") { result in
            switch result {
            case .success(let url): engine.addLog("Đã lưu \(url.lastPathComponent).")
            case .failure(let e): alertText = "Không lưu được tệp: \(e.localizedDescription)"
            }
            exportDoc = nil
        }
        .alert("Gửi âm thanh lên mạng", isPresented: $askCapCut) {
            Button("Gửi lên CapCut") { start() }
            Button("Hủy", role: .cancel) {}
        } message: {
            Text("Âm thanh của video sẽ được gửi lên máy chủ của CapCut để nhận dạng. Đây là cách gọi không chính thức, CapCut có thể đổi hoặc chặn bất cứ lúc nào. Đừng dùng với video có thông tin bệnh nhân chưa được phép chia sẻ.")
        }
        .alert("Thay phụ đề ở bước 2?", isPresented: $replaceAsk) {
            Button("Thay", role: .destructive) { sendToTranslate() }
            Button("Hủy", role: .cancel) {}
        } message: {
            Text("Bước 2 đang có phụ đề và bản dịch. Mở phụ đề mới sẽ thay chúng (bản cũ vẫn lưu được bằng Dự án > Lưu dự án trước).")
        }
        .alert("ENT Subtitle Studio", isPresented: Binding(get: { alertText != nil }, set: { if !$0 { alertText = nil } })) {
            Button("Đóng", role: .cancel) {}
        } message: { Text(alertText ?? "") }
        .sheet(item: $editing) { cue in
            CueEditSheet(cue: cue) { updated in
                if let i = media.capturedCues.firstIndex(where: { $0.id == updated.id }) { media.capturedCues[i] = updated }
            }
        }
        .sheet(isPresented: $showBatch) { BatchView() }
        .sheet(isPresented: $showSettings) {
            NavigationStack {
                ScrollView { settingsPanel.padding(12) }
                    .background(Theme.background)
                    .navigationTitle("Cài đặt nhận diện")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Xong") { showSettings = false } } }
            }
        }
        .onAppear {
            if player.url == nil, let v = media.video { player.open(v) }
        }
    }

    // MARK: thanh công cụ

    private var toolbar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                Button { pickDraft = false; showPicker = true } label: { Label("Chọn video/audio", systemImage: "film") }
                    .buttonStyle(SoftButtonStyle())
                Button { showBatch = true } label: {
                    Label(batch.running ? "Làm nhiều video (đang chạy)" : "Làm nhiều video", systemImage: "square.stack.3d.down.forward")
                }
                .buttonStyle(SoftButtonStyle())
                Button { pickDraft = true; showPicker = true } label: {
                    Label("Mở project CapCut", systemImage: "doc.badge.arrow.up")
                }
                .buttonStyle(SoftButtonStyle())
                .disabled(engine.running)
                if engine.running {
                    Button { engine.stop() } label: { Label("Dừng", systemImage: "stop.fill") }
                        .buttonStyle(PrimaryButtonStyle(color: Theme.danger))
                } else {
                    Button {
                        if settings.source == .capcut { askCapCut = true } else { start() }
                    } label: { Label("Bắt đầu lấy SRT", systemImage: "play.fill") }
                        .buttonStyle(PrimaryButtonStyle())
                        .disabled(media.video == nil)
                }
                Button {
                    if project.isEmpty || project.translatedCount == 0 { sendToTranslate() } else { replaceAsk = true }
                } label: { Label("Mở ở bước 2 để dịch", systemImage: "arrow.right.circle") }
                    .buttonStyle(SoftButtonStyle())
                    .disabled(media.capturedCues.isEmpty || engine.running)
                Button {
                    exportDoc = BytesDocument(data: SRTText.data(media.capturedCues))
                    showExporter = true
                } label: { Label("Lưu file SRT", systemImage: "square.and.arrow.down") }
                    .buttonStyle(SoftButtonStyle())
                    .disabled(media.capturedCues.isEmpty)
                Button { showVideo.toggle() } label: {
                    Label(showVideo ? "Ẩn video" : "Xem video", systemImage: "play.rectangle")
                }
                .buttonStyle(SoftButtonStyle())
                .disabled(player.url == nil)
                if compact {
                    Button { showSettings = true } label: { Label("Cài đặt", systemImage: "slider.horizontal.3") }
                        .buttonStyle(SoftButtonStyle())
                }
            }
            .padding(.horizontal, 10).padding(.vertical, 8)
        }
    }

    // MARK: xem video kèm phụ đề vừa lấy

    private var preview: some View {
        let t = player.time
        let text = media.capturedCues.first(where: { $0.start <= t && t <= $0.end })?.text ?? ""
        return ZStack(alignment: .bottom) {
            VideoPlayer(player: player.player)
            if !text.isEmpty {
                Text(text)
                    .font(.system(size: 17, weight: .semibold)).multilineTextAlignment(.center).foregroundColor(.white)
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .background(RoundedRectangle(cornerRadius: 6).fill(Color.black.opacity(0.6)))
                    .padding(.bottom, 48).allowsHitTesting(false)
            }
        }
        .overlay(alignment: .topLeading) {
            SkipButtons(player: player, fullScreenText: { t in
                media.capturedCues.first(where: { $0.start <= t && t <= $0.end })?.text ?? ""
            })
        }
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }

    // MARK: danh sách phụ đề

    private var cueList: some View {
        Group {
            if media.capturedCues.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "captions.bubble").font(.system(size: 40)).foregroundColor(Theme.progress)
                    Text(media.video == nil ? "Chọn video hoặc tệp âm thanh để lấy phụ đề." : "Bấm \"Bắt đầu lấy SRT\".")
                        .foregroundColor(Theme.muted)
                    if let v = media.video {
                        Text("\(v.lastPathComponent)  ·  \(clockText(media.videoDuration))").font(.footnote).foregroundColor(Theme.muted2)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(Array(media.capturedCues.enumerated()), id: \.element.id) { i, cue in
                            HStack(alignment: .top, spacing: 10) {
                                    Text("\(i + 1)").monospacedDigit().foregroundColor(Theme.muted).frame(width: 40, alignment: .trailing)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("\(SRTText.timestamp(cue.start)) → \(SRTText.timestamp(cue.end))")
                                            .font(.system(size: 12, design: .monospaced)).foregroundColor(Theme.muted)
                                        Text(cue.text).foregroundColor(Theme.text).multilineTextAlignment(.leading)
                                    }
                                    Spacer(minLength: 0)
                                    Button { editing = cue } label: { Image(systemName: "pencil") }
                                        .buttonStyle(.borderless)
                                }
                                .padding(.horizontal, 10).padding(.vertical, 7)
                                .background(i % 2 == 0 ? Theme.panel : Theme.background)
                                .contentShape(Rectangle())
                                .onTapGesture { player.seek(cue.start) }
                        }
                    }
                }
            }
        }
    }

    // MARK: cài đặt

    private var settingsPanel: some View {
        VStack(spacing: 12) {
            GroupBoxView(title: "Nguồn") {
                Picker("", selection: $settings.source) {
                    ForEach(CaptureSource.allCases) { s in Text(s.title).tag(s) }
                }
                .pickerStyle(.segmented)
                if settings.source == .capcut {
                    Picker("Ngôn ngữ video", selection: $settings.capcutLanguage) {
                        ForEach(CapCutASR.languages, id: \.0) { l in Text(l.1).tag(l.0) }
                    }
                    Text("Miễn phí, cần mạng. Âm thanh được gửi lên CapCut; app hỏi lại trước mỗi lần gửi.")
                        .font(.footnote).foregroundColor(Theme.muted)
                } else {
                    Picker("Ngôn ngữ video", selection: $settings.localLanguage) {
                        ForEach(LocalASR.languages, id: \.0) { l in Text(l.1).tag(l.0) }
                    }
                    Toggle("Chỉ nhận dạng trên máy", isOn: $settings.onDevice)
                    Text(LocalASR.onDeviceSupported(settings.localLanguage)
                         ? "iPad có gói nhận dạng trên máy cho ngôn ngữ này: âm thanh không rời khỏi máy."
                         : "iPad chưa có gói nhận dạng trên máy cho ngôn ngữ này. Tắt ô trên thì âm thanh được gửi lên Apple để nhận dạng.")
                        .font(.footnote).foregroundColor(Theme.muted)
                    Picker("Gợi ý thuật ngữ", selection: $settings.hintTopic) {
                        Text("Không dùng").tag("")
                        ForEach(TopicItem.all()) { t in
                            Text(t.name).tag(t.id)
                        }
                    }
                }
            }
            GroupBoxView(title: "Chia phụ đề") {
                NumberRow(label: "Ký tự mỗi dòng", value: $settings.maxChars, range: 20...80, step: 1, format: "%.0f")
                NumberRow(label: "Số dòng tối đa", value: $settings.maxLines, range: 1...3, step: 1, format: "%.0f")
                NumberRow(label: "Dài tối đa", value: $settings.maxDuration, range: 2...15, step: 0.5, suffix: " giây")
                NumberRow(label: "Ngắt khi lặng", value: $settings.pauseSplit, range: 0.2...2, step: 0.1, suffix: " giây")
            }
        }
    }

    // MARK: hành động

    private func start() {
        guard let v = media.video else { return }
        let opts = CaptureEngine.Options(source: settings.source, capcutLanguage: settings.capcutLanguage,
                                         localLanguage: settings.localLanguage, onDevice: settings.onDevice,
                                         hints: settings.source == .device ? settings.hints : [], limits: settings.limits)
        engine.start(video: v, options: opts) { cues in
            media.capturedCues = cues
            media.capturedName = v.deletingPathExtension().lastPathComponent
        }
    }

    /// Đọc phụ đề từ draft_content.json của CapCut/Jianying (chép từ máy tính sang).
    private func openDraft(_ url: URL) {
        do {
            let cues = try CapCutDraft.cues(from: readPicked(url))
            media.capturedCues = cues
            media.capturedName = url.deletingLastPathComponent().lastPathComponent
            engine.addLog("Đã lấy \(cues.count) phụ đề từ project CapCut (\(url.lastPathComponent)).")
        } catch {
            alertText = error.localizedDescription
        }
    }

    private func sendToTranslate() {
        do {
            try project.openSRT(data: SRTText.data(media.capturedCues), name: media.videoStem + ".srt")
            project.videoURL = media.video
            step = .translate
        } catch {
            alertText = "Không mở được phụ đề: \(error.localizedDescription)"
        }
    }
}

/// Sửa chữ của một phụ đề vừa lấy.
struct CueEditSheet: View {
    @State var cue: Cue
    let onSave: (Cue) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section("Thời gian") {
                    Text("\(SRTText.timestamp(cue.start)) → \(SRTText.timestamp(cue.end))").monospacedDigit()
                }
                Section("Chữ") {
                    TextEditor(text: $cue.text).frame(minHeight: 120)
                }
            }
            .navigationTitle("Sửa phụ đề")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Hủy") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Lưu") { onSave(cue); dismiss() }
                }
            }
        }
    }
}
