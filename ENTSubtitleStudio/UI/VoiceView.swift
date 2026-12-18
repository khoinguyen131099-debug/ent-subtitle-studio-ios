// Bước 3. Giọng đọc: đọc bản dịch ở bước 2 thành rãnh giọng khớp mốc phụ đề.
import SwiftUI
import AVFoundation
import UniformTypeIdentifiers

struct VoiceView: View {
    @Binding var step: AppStep
    @EnvironmentObject var project: ProjectModel
    @EnvironmentObject var media: MediaStore
    @StateObject private var engine = DubEngine()
    @StateObject private var settings = VoiceSettings.shared
    @Environment(\.horizontalSizeClass) private var hsc

    @State private var askCapCut = false
    @State private var sampleAfterAsk = false
    @AppStorage("voice.previewText") private var previewText = VoiceView.previewDefault
    @AppStorage("voice.sampleFrom") private var sampleFrom = 1
    @State private var showSettings = false
    @State private var showRules = false
    @State private var onlyFixes = false
    @State private var editing: DubLine? = nil
    @State private var newKey = ""
    @State private var loadingVoices = false
    @State private var capcutLanguage = "vi"
    @State private var alertText: String? = nil
    @State private var piperVoices: [PiperVoice] = PiperVoiceStore.list()
    @State private var importingPiper = false
    @State private var importBusy = false
    @State private var piperToDelete: PiperVoice? = nil

    private var compact: Bool { hsc == .compact }

    private var lines: [DubLine] {
        let asSource = project.sourceIsVietnamese
        return DubBuilder.lines(from: project.doc.entries, text: { ProjectModel.spoken($0, asSource: asSource) })
    }

    private var spokenCount: Int {
        lines.filter { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }.count
    }

    private var resultsByPosition: [Int: LineResult] {
        var out: [Int: LineResult] = [:]
        for r in engine.results { out[r.position] = r }
        return out
    }

    private var outputName: String {
        if media.video != nil { return media.videoStem }
        if let n = project.doc.sourceName, !n.isEmpty { return (n as NSString).deletingPathExtension }
        return "giong_doc"
    }

    private var totalSeconds: Double {
        max(media.videoDuration, lines.map { $0.end }.max() ?? 0)
    }

    var body: some View {
        VStack(spacing: 0) {
            toolbar
            HStack(spacing: 0) {
                lineList
                if !compact {
                    Divider()
                    ScrollView { settingsPanel.padding(10) }.frame(width: 360).background(Theme.background)
                }
            }
            StepLogPanel(title: "Tiến độ", lines: engine.log, progress: engine.running ? engine.progress : nil,
                         stage: engine.stage)
                .frame(height: compact ? 150 : 180)
        }
        .alert("Gửi chữ lên mạng", isPresented: $askCapCut) {
            Button("Gửi lên CapCut") { if sampleAfterAsk { runSample() } else { start() } }
            Button("Hủy", role: .cancel) {}
        } message: {
            Text("Bản dịch sẽ được gửi lên máy chủ của CapCut để đọc thành giọng. Đây là cách gọi không chính thức, CapCut có thể đổi hoặc chặn bất cứ lúc nào. Đừng dùng với nội dung có thông tin bệnh nhân chưa được phép chia sẻ.")
        }
        .alert("ENT Subtitle Studio", isPresented: Binding(get: { alertText != nil }, set: { if !$0 { alertText = nil } })) {
            Button("Đóng", role: .cancel) {}
        } message: { Text(alertText ?? "") }
        .sheet(item: $editing) { line in
            LineEditSheet(line: line) { text in
                engine.forget(line.text, settings: settings)
                project.edit(position: line.position, text: text)
            }
        }
        .sheet(isPresented: $showRules) { TTSRulesSheet() }
        .sheet(isPresented: $showSettings) {
            NavigationStack {
                ScrollView { settingsPanel.padding(12) }
                    .background(Theme.background)
                    .navigationTitle("Cài đặt giọng đọc")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Xong") { showSettings = false } } }
            }
        }
    }

    // MARK: thanh công cụ

    private var toolbar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                if engine.running || engine.sampling {
                    Button { engine.stop() } label: { Label("Dừng", systemImage: "stop.fill") }
                        .buttonStyle(PrimaryButtonStyle(color: Theme.danger))
                } else {
                    Button {
                        if settings.kind == .capcut { sampleAfterAsk = false; askCapCut = true } else { start() }
                    } label: { Label("Tạo giọng đọc", systemImage: "waveform") }
                        .buttonStyle(PrimaryButtonStyle())
                        .disabled(spokenCount == 0)
                }
                if let url = engine.trackURL ?? media.voiceTrack {
                    Button {
                        if engine.playing { engine.stopPlaying() } else { engine.play(url) }
                    } label: {
                        Label(engine.playing ? "Dừng nghe" : "Nghe cả rãnh", systemImage: engine.playing ? "stop.circle" : "play.circle")
                    }
                    .buttonStyle(SoftButtonStyle())
                    if engine.playing {
                        Button { engine.skip(by: -5) } label: { Image(systemName: "gobackward.5") }
                            .buttonStyle(SoftButtonStyle())
                            .accessibilityLabel("Tua lùi 5 giây")
                        Button { engine.skip(by: 5) } label: { Image(systemName: "goforward.5") }
                            .buttonStyle(SoftButtonStyle())
                            .accessibilityLabel("Tua tới 5 giây")
                    }
                    ShareLink(item: url) { Label("Lưu / chia sẻ tệp giọng", systemImage: "square.and.arrow.up") }
                        .buttonStyle(SoftButtonStyle())
                    Button { step = .video } label: { Label("Sang bước 4", systemImage: "arrow.right.circle") }
                        .buttonStyle(SoftButtonStyle())
                        .disabled(engine.running)
                }
                Button { showRules = true } label: { Label("Quy tắc đọc", systemImage: "textformat.abc") }
                    .buttonStyle(SoftButtonStyle())
                Toggle(isOn: $onlyFixes) { Text("Chỗ cần chỉnh") }
                    .toggleStyle(.button)
                    .disabled(engine.results.isEmpty)
                if compact {
                    Button { showSettings = true } label: { Label("Cài đặt", systemImage: "slider.horizontal.3") }
                        .buttonStyle(SoftButtonStyle())
                }
            }
            .padding(.horizontal, 10).padding(.vertical, 8)
        }
    }

    // MARK: danh sách câu

    private var lineList: some View {
        VStack(spacing: 0) {
            if !project.isEmpty {
                Toggle("File SRT này đã là tiếng Việt: đọc thẳng nội dung file", isOn: $project.sourceIsVietnamese)
                    .padding(.horizontal, 12).padding(.vertical, 8)
                    .background(Theme.header)
                Divider()
            }
            lineContent
        }
    }

    private var lineContent: some View {
        Group {
            if project.isEmpty || spokenCount == 0 {
                VStack(spacing: 10) {
                    Image(systemName: "waveform").font(.system(size: 40)).foregroundColor(Theme.progress)
                    Text(project.isEmpty ? "Chưa có phụ đề. Mở SRT ở bước 2 trước."
                                         : "Phụ đề chưa có bản dịch. Nếu tệp SRT đã là tiếng Việt, bật công tắc \"File SRT này đã là tiếng Việt\" ở trên. Nếu chưa, dịch ở bước 2 rồi quay lại đây.")
                        .foregroundColor(Theme.muted).multilineTextAlignment(.center)
                    Button("Sang bước 2") { step = .translate }.buttonStyle(SoftButtonStyle())
                }
                .padding().frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                let results = resultsByPosition
                let shown = onlyFixes ? lines.filter { results[$0.position]?.needsFix ?? false } : lines
                ScrollView {
                    LazyVStack(spacing: 0) {
                        if onlyFixes && shown.isEmpty {
                            Text("Không có câu nào bị lùi hay đè.").foregroundColor(Theme.muted).padding(20)
                        }
                        ForEach(Array(shown.enumerated()), id: \.element.position) { i, line in
                            row(line, result: results[line.position])
                                .background(i % 2 == 0 ? Theme.panel : Theme.background)
                        }
                    }
                }
            }
        }
    }

    private func row(_ line: DubLine, result: LineResult?) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text("\(line.position)").monospacedDigit().foregroundColor(Theme.muted).frame(width: 40, alignment: .trailing)
            VStack(alignment: .leading, spacing: 3) {
                Text("\(SRTText.timestamp(line.start)) → \(SRTText.timestamp(line.end))")
                    .font(.system(size: 12, design: .monospaced)).foregroundColor(Theme.muted)
                Text(line.text.isEmpty ? "(chưa dịch)" : line.text)
                    .foregroundColor(line.text.isEmpty ? Theme.muted2 : Theme.text)
                if let r = result, !r.skipped {
                    Text(resultText(r))
                        .font(.system(size: 12)).foregroundColor(r.needsFix ? Theme.danger : Theme.muted)
                }
            }
            Spacer(minLength: 0)
            Button {
                engine.preview(text: line.text, position: line.position, settings: settings)
            } label: {
                if engine.previewing == line.position { ProgressView() } else { Image(systemName: "speaker.wave.2") }
            }
            .buttonStyle(.borderless)
            .disabled(line.text.isEmpty || engine.previewing != nil)
            Button { editing = line } label: { Image(systemName: "pencil") }
                .buttonStyle(.borderless)
                .disabled(engine.running || !project.canEdit(line.position))
        }
        .padding(.horizontal, 10).padding(.vertical, 7)
    }

    private func resultText(_ r: LineResult) -> String {
        var parts = [String(format: "Giọng %.1f giây / chỗ trống %.1f giây", r.voiceSeconds, r.room)]
        if r.speed > 1.01 { parts.append(String(format: "đọc nhanh ×%.2f", r.speed)) }
        if r.slow > 1.005 { parts.append(String(format: "video chậm ×%.2f", r.slow)) }
        if r.lead > 0.005 { parts.append(String(format: "vào sớm %.1f giây", r.lead)) }
        if r.lend > 0.005 { parts.append(String(format: "tràn sang câu sau %.1f giây", r.lend)) }
        if r.delayedBy > 0.05 { parts.append(String(format: "lùi %.1f giây", r.delayedBy)) }
        if r.overflow > 0.05 { parts.append(String(format: "đè câu sau %.1f giây", r.overflow)) }
        return parts.joined(separator: " · ")
    }

    // MARK: cài đặt

    private var settingsPanel: some View {
        VStack(spacing: 12) {
            GroupBoxView(title: "Khi chạy lâu") { BackgroundJobRows() }
            GroupBoxView(title: "Giọng đọc") {
                Picker("", selection: $settings.kind) {
                    ForEach(VoiceKind.allCases) { k in Text(k.title).tag(k) }
                }
                .pickerStyle(.segmented)
                switch settings.kind {
                case .piper: piperSection
                case .apple: appleSection
                case .google: googleSection
                case .capcut: capcutSection
                }
            }
            GroupBoxView(title: "Nghe thử") { previewSection }
            GroupBoxView(title: "Tốc độ và cách xếp câu") {
                PercentRow(label: "Tốc độ đọc", value: $settings.speed, range: 0.5...2)
                Picker("Câu dài hơn chỗ trống", selection: $settings.fit) {
                    ForEach(FitMode.allCases) { f in Text(f.title).tag(f) }
                }
                if settings.fit != .natural {
                    NumberRow(label: "Nhanh tối đa", value: $settings.maxSpeed, range: 1.05...2.5, step: 0.05, format: "×%.2f")
                    Picker("Câu dài được tăng tốc bằng cách nào", selection: $settings.stretch) {
                        Text("Chỉnh tốc độ bằng app").tag(true)
                        Text("Cho giọng đọc lại").tag(false)
                    }
                    Text(settings.stretch
                         ? "Đọc câu một lần rồi app nén lại cho vừa, giữ nguyên cao độ giọng. Nhanh, giống mặc định của bản Windows."
                         : "Giọng đọc lại câu với tốc độ nhanh hơn (tối đa 3 lần thử). Tự nhiên hơn một chút nhưng chậm hơn, giọng Google/CapCut tốn thêm lượt.")
                        .font(.footnote).foregroundColor(Theme.muted)
                }
                if settings.fit == .slowVideo {
                    NumberRow(label: "Video giãn tối đa", value: $settings.maxSlow, range: 1...2, step: 0.05, format: "×%.2f")
                }
                NumberRow(label: "Lặng sau mỗi câu", value: $settings.tailSilence, range: 0...1, step: 0.05, format: "%.2f", suffix: " giây")
                Toggle("Nối dòng bị chẻ giữa câu", isOn: $settings.joinSentences)
                Toggle("Dùng bộ cách đọc từ y khoa", isOn: $settings.medicalPack)
                Text(settings.fit == .slowVideo
                     ? "Câu nào cũng vào đúng lúc diễn giả nói. Câu dài thì giọng đọc nhanh vừa phải, đoạn video đó chậm lại phần còn thiếu (không quá mức \"Video giãn tối đa\"). Bước 4 tự làm chậm đúng các đoạn này, video xuất sẽ dài hơn video gốc."
                     : "Câu nào dài hơn chỗ trống thì câu sau lùi lại, không bao giờ đè lên nhau.")
                    .font(.footnote).foregroundColor(Theme.muted)
            }
        }
    }

    static let previewDefault = "Xin chào, đây là giọng đọc thử của Piper."

    /// Nghe thử như bản Windows: một câu tự gõ, hoặc 20 câu của phụ đề từ dòng chọn.
    private var previewSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Nghe thử giọng").font(.subheadline).foregroundColor(Theme.muted)
            TextField(VoiceView.previewDefault, text: $previewText, axis: .vertical)
                .lineLimit(1...4)
                .textFieldStyle(.roundedBorder)
                .onChange(of: previewText) { v in if v.count > 1000 { previewText = String(v.prefix(1000)) } }
            HStack(spacing: 8) {
                Button {
                    let typed = previewText.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
                    engine.stopPlaying()
                    engine.preview(text: typed.isEmpty ? VoiceView.previewDefault : typed, position: 0, settings: settings)
                } label: {
                    if engine.previewing == 0 { ProgressView() } else { Label("Nghe thử", systemImage: "speaker.wave.2") }
                }
                .buttonStyle(SoftButtonStyle())
                .disabled(engine.previewing != nil || engine.running || engine.sampling)
                Button { showRules = true } label: { Label("Quy tắc đọc", systemImage: "textformat.abc") }
                    .buttonStyle(SoftButtonStyle())
            }
            Text("Chữ được xử lý theo quy tắc đọc và tốc độ đọc y như khi tạo giọng thật.")
                .font(.footnote).foregroundColor(Theme.muted)
            Divider()
            Text("Nghe thử trước khi tạo cả rãnh").font(.subheadline).foregroundColor(Theme.muted)
            Stepper(value: $sampleFrom, in: 1...999_999) {
                HStack {
                    Text("Từ dòng")
                    TextField("1", value: $sampleFrom, format: .number)
                        .keyboardType(.numberPad)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 80)
                }
            }
            HStack(spacing: 8) {
                Button {
                    if settings.kind == .capcut { sampleAfterAsk = true; askCapCut = true } else { runSample() }
                } label: {
                    if engine.sampling { ProgressView() } else { Label("Đọc thử 20 câu", systemImage: "play.rectangle") }
                }
                .buttonStyle(SoftButtonStyle())
                .disabled(engine.running || engine.sampling || spokenCount == 0)
                Button { engine.stopPlaying() } label: { Label("Dừng nghe", systemImage: "stop.circle") }
                    .buttonStyle(SoftButtonStyle())
            }
            Text("Đọc 20 câu liền nhau, xếp giờ y như khi tạo cả rãnh, rồi phát luôn. Câu đã đọc được nhớ lại nên lúc tạo cả rãnh không phải đọc lại.")
                .font(.footnote).foregroundColor(Theme.muted)
        }
    }

    private func runSample() {
        engine.sample(lines: lines, from: max(1, sampleFrom), settings: settings)
    }

    private var appleSection: some View {
        let voices = AppleSpeech.vietnameseVoices()
        return VStack(alignment: .leading, spacing: 8) {
            if voices.isEmpty {
                Text("iPad chưa có giọng tiếng Việt. Vào Cài đặt > Trợ năng > Nội dung được đọc > Giọng nói > Tiếng Việt để tải giọng, rồi mở lại app.")
                    .font(.footnote).foregroundColor(Theme.danger)
            } else {
                Picker("Giọng", selection: $settings.appleVoice) {
                    Text("Mặc định").tag("")
                    ForEach(voices, id: \.identifier) { v in Text(AppleSpeech.label(v)).tag(v.identifier) }
                }
            }
            Text("Đọc ngay trên iPad, không cần mạng, miễn phí. Là giọng phụ khi chưa có giọng Piper. Giọng \"Nâng cao\" tải trong Cài đặt nghe tự nhiên hơn.")
                .font(.footnote).foregroundColor(Theme.muted)
        }
    }

    private var piperSection: some View {
        let current = piperVoices.first(where: { $0.name == settings.piperVoice }) ?? piperVoices.first
        return VStack(alignment: .leading, spacing: 8) {
            if !PiperSupport.available {
                Text("Bản app này được dựng chưa kèm thư viện Piper (sherpa-onnx và espeak-ng-data). Hãy dựng lại app theo hướng dẫn; trong lúc chờ có thể chọn giọng khác.")
                    .font(.footnote).foregroundColor(Theme.danger)
            }
            if piperVoices.isEmpty {
                Text("Chưa có giọng Piper nào. Cách nhanh nhất: bấm một nút \"Tải giọng…\" bên dưới (cần mạng một lần). Hoặc chép hai tệp .onnx và .onnx.json trong thư mục data\\models\\piper của bản Windows sang iPad, rồi bấm \"Nhập giọng Piper\" và chọn cả hai tệp.")
                    .font(.footnote).foregroundColor(Theme.muted)
            } else {
                Picker("Giọng", selection: Binding(get: { current?.name ?? "" }, set: { settings.piperVoice = $0; settings.piperSpeaker = 0 })) {
                    ForEach(piperVoices) { v in Text(v.name).tag(v.name) }
                }
                if let cur = current, !cur.speakers.isEmpty {
                    Picker("Người đọc", selection: $settings.piperSpeaker) {
                        ForEach(Array(cur.speakers.enumerated()), id: \.offset) { item in
                            Text(item.element).tag(item.offset)
                        }
                    }
                }
                Toggle("Đọc diễn cảm hơn", isOn: $settings.piperExpressive)
                if let cur = current {
                    Button("Xóa giọng \(cur.name)", role: .destructive) { piperToDelete = cur }
                        .buttonStyle(.borderless)
                }
            }
            ForEach(PiperCatalog.voices.filter { c in !piperVoices.contains { $0.name == c.id } }) { c in
                Button(importBusy ? "Đang tải giọng…" : "Tải giọng \(c.title) (khoảng \(c.sizeMB) MB, cần mạng)") { downloadPiper(c) }
                    .buttonStyle(SoftButtonStyle())
                    .disabled(importBusy)
            }
            Button(importBusy ? "Đang nhập giọng…" : "Nhập giọng Piper (.onnx + .onnx.json)") { importingPiper = true }
                .buttonStyle(SoftButtonStyle())
                .disabled(importBusy)
            Text("Giống bản Windows: đọc ngay trên iPad, không cần mạng, miễn phí. Có thể nhập thêm giọng Piper khác, mỗi giọng gồm tệp .onnx và tệp .onnx.json cùng tên. Giọng được cất trong Tệp > ENT Subtitle Studio > Giọng Piper.")
                .font(.footnote).foregroundColor(Theme.muted)
        }
        .fileImporter(isPresented: $importingPiper, allowedContentTypes: [.item], allowsMultipleSelection: true) { result in
            switch result {
            case .success(let urls): importPiper(urls)
            case .failure(let e): alertText = e.localizedDescription
            }
        }
        .confirmationDialog("Xóa giọng Piper này khỏi iPad?", isPresented: Binding(get: { piperToDelete != nil }, set: { if !$0 { piperToDelete = nil } }), titleVisibility: .visible) {
            Button("Xóa", role: .destructive) {
                if let v = piperToDelete {
                    PiperSpeech.unloadAll()
                    PiperVoiceStore.delete(v)
                    engine.addLog("Đã xóa giọng Piper \(v.name).")
                }
                piperToDelete = nil
                piperVoices = PiperVoiceStore.list()
            }
            Button("Hủy", role: .cancel) { piperToDelete = nil }
        }
        .onAppear { piperVoices = PiperVoiceStore.list() }
    }

    private func importPiper(_ urls: [URL]) {
        importBusy = true
        engine.addLog("Đang nhập giọng Piper (chép tệp mô hình, có thể mất một lúc)…")
        Task {
            let result: Result<[String], Error> = await Task.detached(priority: .userInitiated) { () -> Result<[String], Error> in
                do { return .success(try PiperVoiceStore.importFiles(urls)) } catch { return .failure(error) }
            }.value
            finishPiperImport(result)
        }
    }

    private func downloadPiper(_ c: PiperCatalogVoice) {
        importBusy = true
        engine.addLog("Đang tải giọng \(c.title) (khoảng \(c.sizeMB) MB). Giữ app mở đến khi xong…")
        Task { @MainActor in
            let result: Result<[String], Error> = await Task.detached(priority: .userInitiated) { () -> Result<[String], Error> in
                do {
                    let names = try await PiperCatalog.download(c)
                    return .success(names)
                } catch {
                    return .failure(error)
                }
            }.value
            finishPiperImport(result)
        }
    }

    private func finishPiperImport(_ result: Result<[String], Error>) {
        importBusy = false
        PiperSpeech.unloadAll()
        piperVoices = PiperVoiceStore.list()
        switch result {
        case .success(let names):
            engine.addLog("Đã nhập giọng Piper: \(names.joined(separator: ", ")).")
            if let first = names.first {
                settings.piperVoice = first
                settings.piperSpeaker = 0
            }
            settings.kind = .piper
        case .failure(let e):
            engine.addLog(e.localizedDescription, error: true)
            alertText = e.localizedDescription
        }
    }

    private var googleSection: some View {
        let keys = SecretStore.googleKeys
        let used = settings.googleVoice.isEmpty ? 0 : GoogleSpeech.used(settings.googleVoice)
        return VStack(alignment: .leading, spacing: 8) {
            Text("Đã lưu \(keys.count) khóa API (cất trong Keychain của iPad).").font(.footnote).foregroundColor(Theme.muted)
            HStack {
                SecureField("Dán API key Google", text: $newKey)
                    .textFieldStyle(.roundedBorder)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                Button("Thêm") {
                    let k = newKey.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !k.isEmpty else { return }
                    var all = SecretStore.googleKeys
                    if !all.contains(k) { all.append(k) }
                    SecretStore.googleKeys = all
                    newKey = ""
                    engine.addLog("Đã lưu khóa Google TTS (tổng \(all.count) khóa).")
                }
                .buttonStyle(SoftButtonStyle())
            }
            if !keys.isEmpty {
                Button("Xóa hết khóa", role: .destructive) {
                    SecretStore.googleKeys = []
                    engine.addLog("Đã xóa các khóa Google TTS khỏi iPad.")
                }
                .buttonStyle(.borderless)
            }
            HStack {
                Picker("Giọng", selection: $settings.googleVoice) {
                    Text("Chưa chọn").tag("")
                    ForEach(settings.googleVoices, id: \.self) { v in Text(v).tag(v) }
                }
                Button(loadingVoices ? "Đang tải…" : "Tải danh sách giọng") { loadGoogleVoices() }
                    .buttonStyle(SoftButtonStyle())
                    .disabled(keys.isEmpty || loadingVoices)
            }
            NumberRow(label: "Giới hạn ký tự / tháng", value: $settings.googleLimit, range: 10_000...10_000_000,
                      step: 50_000, format: "%.0f")
            if !settings.googleVoice.isEmpty {
                Text("Tháng này đã dùng \(used) ký tự cho loại giọng \(GoogleSpeech.family(settings.googleVoice)) (app tự đếm trên iPad này).")
                    .font(.footnote).foregroundColor(Theme.muted)
            }
            Text("Google cho một mức miễn phí mỗi tháng tùy loại giọng; vượt mức thì Google tính tiền vào tài khoản của bạn. App dừng khi chạm giới hạn ở trên.")
                .font(.footnote).foregroundColor(Theme.muted)
        }
    }

    private var capcutSection: some View {
        let all = CapCutVoice.all()
        let langs = Array(Set(all.map { $0.lan })).sorted()
        let voices = all.filter { $0.lan == capcutLanguage }
        return VStack(alignment: .leading, spacing: 8) {
            Picker("Ngôn ngữ", selection: $capcutLanguage) {
                ForEach(langs, id: \.self) { l in Text(CapCutVoice.languageNames[l] ?? l).tag(l) }
            }
            Picker("Giọng", selection: $settings.capcutVoice) {
                ForEach(voices, id: \.voice_type) { v in Text(v.display_name).tag(v.voice_type) }
                if !voices.contains(where: { $0.voice_type == settings.capcutVoice }),
                   let cur = all.first(where: { $0.voice_type == settings.capcutVoice }) {
                    Text(cur.display_name).tag(cur.voice_type)
                }
            }
            Text("Miễn phí, cần mạng, đọc nhiều câu một lượt. Cách gọi không chính thức nên có thể ngừng chạy nếu CapCut thay đổi; app hỏi lại trước mỗi lần gửi.")
                .font(.footnote).foregroundColor(Theme.muted)
        }
        .onAppear {
            if let cur = all.first(where: { $0.voice_type == settings.capcutVoice }) { capcutLanguage = cur.lan }
        }
    }

    // MARK: hành động

    private func loadGoogleVoices() {
        guard let key = SecretStore.googleKeys.first else { return }
        loadingVoices = true
        Task {
            do {
                let list = try await GoogleSpeech.listVoices(key: key)
                settings.googleVoices = list.map { $0.0 }.sorted()
                if settings.googleVoice.isEmpty || !settings.googleVoices.contains(settings.googleVoice) {
                    settings.googleVoice = settings.googleVoices.first ?? ""
                }
                engine.addLog("Google có \(list.count) giọng tiếng Việt.")
            } catch {
                engine.addLog("Không tải được danh sách giọng Google: \(error.localizedDescription)", error: true)
            }
            loadingVoices = false
        }
    }

    private func start() {
        engine.stopPlaying()
        engine.start(lines: lines, total: totalSeconds, settings: settings, outputName: outputName) { url, results, warps in
            media.voiceTrack = url
            media.voiceWarps = warps
            media.voiceSpans = results.filter { !$0.skipped && $0.voiceSeconds > 0 }
                .map { ($0.placedAt, $0.placedAt + $0.voiceSeconds) }
        }
    }
}

extension DubLine: Identifiable {
    var id: Int { position }
}

/// Sửa bản dịch của một câu ngay ở bước 3 (ghi thẳng vào bước 2).
struct LineEditSheet: View {
    let line: DubLine
    let onSave: (String) -> Void
    @State private var text = ""
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section("Câu \(line.position) · \(SRTText.timestamp(line.start)) → \(SRTText.timestamp(line.end))") {
                    TextEditor(text: $text).frame(minHeight: 120)
                }
                Section {
                    Text("Chỗ trống của câu này: \(String(format: "%.1f", line.end - line.start)) giây. Câu bị lùi hay đè thì rút ngắn bản dịch là cách gọn nhất.")
                        .font(.footnote).foregroundColor(Theme.muted)
                }
            }
            .navigationTitle("Sửa bản dịch")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Hủy") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Lưu") { onSave(text); dismiss() } }
            }
            .onAppear { text = line.text }
        }
    }
}

/// Quy tắc đọc: từ bỏ qua, cách đọc riêng, các dạng số/ngày giờ được đọc thành chữ.
struct TTSRulesSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var fillers = ""
    @State private var pronunciation = ""
    @State private var disabled: Set<String> = []
    @State private var units: [String: String]? = nil
    @State private var sample = "Bệnh nhân 45 tuổi, ừm, đo được 120/80 mmHg lúc 9:30, khám ngày 14/3, viêm tai giai đoạn II."
    @State private var error: String? = nil

    private var current: TTSRules {
        var r = TTSRules()
        r.filterWords = fillers.split(whereSeparator: { $0.isNewline }).map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        var p: [String: String] = [:]
        for raw in pronunciation.split(whereSeparator: { $0.isNewline }) {
            let line = String(raw)
            guard let eq = line.firstIndex(of: "=") else { continue }
            let k = line[..<eq].trimmingCharacters(in: .whitespaces)
            let v = line[line.index(after: eq)...].trimmingCharacters(in: .whitespaces)
            if !k.isEmpty && !v.isEmpty { p[k] = v }
        }
        r.pronunciation = p
        r.disabled = Array(disabled).sorted()
        r.units = units
        return r
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Thử") {
                    TextField("Câu thử", text: $sample, axis: .vertical)
                    Text(VNText.normalize(sample, current)).foregroundColor(Theme.muted)
                }
                Section {
                    TextEditor(text: $fillers).frame(minHeight: 90)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                } header: { Text("Từ đệm bỏ qua khi đọc (mỗi dòng một từ)") }
                Section {
                    TextEditor(text: $pronunciation).frame(minHeight: 140)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                } header: { Text("Cách đọc riêng (mỗi dòng: chữ = cách đọc)") } footer: {
                    Text("Bộ từ y khoa đi kèm app được bật ở phần cài đặt; dòng bạn viết ở đây được ưu tiên hơn.")
                }
                Section("Đọc thành chữ") {
                    ForEach(VNText.forms, id: \.0) { f in
                        Toggle(f.1, isOn: Binding(get: { !disabled.contains(f.0) },
                                                  set: { on in if on { disabled.remove(f.0) } else { disabled.insert(f.0) } }))
                    }
                }
                Section {
                    Button("Khôi phục quy tắc mặc định", role: .destructive) {
                        try? FileManager.default.removeItem(at: VNText.userRulesURL)
                        load()
                    }
                }
            }
            .navigationTitle("Quy tắc đọc")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Hủy") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Lưu") {
                        do {
                            try VNText.saveRules(current)
                            dismiss()
                        } catch {
                            self.error = "Không lưu được: \(error.localizedDescription)"
                        }
                    }
                }
            }
            .alert("ENT Subtitle Studio", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
                Button("Đóng", role: .cancel) {}
            } message: { Text(error ?? "") }
            .onAppear { load() }
        }
    }

    private func load() {
        let r = VNText.loadRules()
        fillers = r.filterWords.joined(separator: "\n")
        pronunciation = r.pronunciation.keys.sorted().map { "\($0) = \(r.pronunciation[$0] ?? "")" }.joined(separator: "\n")
        disabled = Set(r.disabled)
        units = r.units
    }
}
