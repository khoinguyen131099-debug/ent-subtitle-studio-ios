// Làm nhiều video một lượt: với từng video lần lượt lấy phụ đề → dịch → tạo giọng đọc → xuất video,
// dùng đúng các cài đặt đang chọn ở bước 1, 2, 3, 4. Mỗi video có dự án tạm riêng, không đụng phiên
// đang mở ở bước 2. Kết quả lưu ở Tệp > ENT Subtitle Studio > Làm nhiều video (và thư mục xuất của bước 4).
import Foundation
import UIKit

enum BatchStep: Int, Codable, CaseIterable {
    case capture, translate, voice, render
    var title: String {
        switch self {
        case .capture: return "Lấy phụ đề"
        case .translate: return "Dịch"
        case .voice: return "Giọng đọc"
        case .render: return "Xuất video"
        }
    }
}

enum BatchState: Equatable {
    case waiting
    case working(BatchStep)
    case done
    case failed(String)
    case stopped

    var finished: Bool {
        switch self {
        case .done, .failed, .stopped: return true
        default: return false
        }
    }
}

struct BatchJob: Identifiable {
    let id = UUID()
    let url: URL
    let name: String
    /// Video lấy từ mục 7. Video (để gắn phụ đề vào đúng video đó).
    var libraryID: UUID? = nil
    var state: BatchState = .waiting
    var progress: Double = 0
    var detail = ""
    var outputs: [URL] = []
    let scope = ScopedFile()
}

@MainActor
final class BatchRunner: ObservableObject {
    static let shared = BatchRunner()
    private let d = UserDefaults.standard

    @Published private(set) var jobs: [BatchJob] = []
    @Published private(set) var running = false
    @Published private(set) var stopping = false
    @Published var doTranslate: Bool { didSet { d.set(doTranslate, forKey: "batch.translate") } }
    @Published var doVoice: Bool { didSet { d.set(doVoice, forKey: "batch.voice") } }
    @Published var doRender: Bool { didSet { d.set(doRender, forKey: "batch.render") } }
    @Published var addToLibrary: Bool { didSet { d.set(addToLibrary, forKey: "batch.library") } }
    /// Trước khi dịch mỗi video, nhờ AI đọc lướt phụ đề và soạn lời dặn dịch riêng cho video đó.
    @Published var autoDraft: Bool { didSet { d.set(autoDraft, forKey: "batch.autoDraft") } }

    private let capture = CaptureEngine()
    private let translator = TranslationEngine()
    private let dub = DubEngine()
    private let render = RenderEngine()
    private var task: Task<Void, Never>? = nil

    static var folder: URL { AudioTools.documentsFolder("Làm nhiều video") }

    private init() {
        doTranslate = d.object(forKey: "batch.translate") as? Bool ?? true
        doVoice = d.object(forKey: "batch.voice") as? Bool ?? true
        doRender = d.object(forKey: "batch.render") as? Bool ?? true
        addToLibrary = d.object(forKey: "batch.library") as? Bool ?? false
        autoDraft = d.object(forKey: "batch.autoDraft") as? Bool ?? false
    }

    /// Ước tính token cho phần soạn lời dặn của các video đang chờ (theo độ dài video; phụ đề lấy mẫu tối đa
    /// \(PromptStore.maxSampleChars) ký tự mỗi video). Trả về (ước tính, tối đa).
    func draftEstimate() async -> (Int, Int) {
        let fixed = PromptStore.draftPrompt.count / 3 + 1000   // phần dặn AI + câu trả lời khoảng 2500 ký tự
        var est = 0, cap = 0
        for j in jobs where j.state == .waiting {
            let secs = (try? await AudioTools.duration(of: j.url)) ?? 0
            // Lời giảng khoảng 900 ký tự mỗi phút, tiếng Anh khoảng 4 ký tự một token.
            let chars = secs > 0 ? min(PromptStore.maxSampleChars, Int(secs / 60 * 900)) : PromptStore.maxSampleChars
            est += chars / 4 + fixed
            cap += PromptStore.maxSampleChars / 4 + fixed
        }
        return (est, cap)
    }

    // MARK: danh sách

    func add(_ urls: [URL]) {
        for u in urls where !jobs.contains(where: { $0.url == u }) {
            let j = BatchJob(url: u, name: u.deletingPathExtension().lastPathComponent)
            j.scope.set(u)
            jobs.append(j)
        }
    }

    func addFromLibrary(_ items: [VideoItem]) {
        for v in items {
            let u = VideoLibrary.shared.url(v)
            guard !jobs.contains(where: { $0.url == u }) else { continue }
            jobs.append(BatchJob(url: u, name: u.deletingPathExtension().lastPathComponent, libraryID: v.id))
        }
    }

    func remove(_ id: UUID) {
        guard !running || jobs.first(where: { $0.id == id })?.state == .waiting else { return }
        jobs.removeAll { $0.id == id }
    }

    func clearFinished() {
        jobs.removeAll { $0.state.finished }
    }

    /// Cho chạy lại các video bị lỗi hoặc bị dừng.
    func retryFailed() {
        for i in jobs.indices where jobs[i].state != .done && jobs[i].state.finished {
            jobs[i].state = .waiting
            jobs[i].progress = 0
            jobs[i].detail = ""
        }
    }

    var waitingCount: Int { jobs.filter { $0.state == .waiting }.count }

    // MARK: chạy

    func start() {
        guard !running, waitingCount > 0 else { return }
        running = true
        stopping = false
        JobNotifier.shared.quiet = true
        JobNotifier.shared.begin("nhieu-video")
        UIApplication.shared.isIdleTimerDisabled = true
        task = Task { [weak self] in
            guard let self else { return }
            var done = 0, failed = 0
            while !self.stopping, let i = self.jobs.firstIndex(where: { $0.state == .waiting }) {
                await self.process(i)
                guard i < self.jobs.count else { continue }
                switch self.jobs[i].state {
                case .done: done += 1
                case .failed: failed += 1
                default: break
                }
                UIApplication.shared.isIdleTimerDisabled = true
            }
            self.running = false
            UIApplication.shared.isIdleTimerDisabled = false
            JobNotifier.shared.quiet = false
            let title: String? = self.stopping && done + failed == 0 ? nil : "Làm nhiều video: xong \(done) video"
            JobNotifier.shared.finish("nhieu-video", title: title,
                                      body: failed > 0 ? "\(failed) video bị lỗi, mở app để xem." : "Kết quả ở thư mục Làm nhiều video.",
                                      force: true)
            self.stopping = false
        }
    }

    func stop() {
        guard running else { return }
        stopping = true
        if capture.running { capture.stop() }
        if translator.running { translator.stop() }
        if dub.running { dub.stop() }
        if render.running { render.stop() }
    }

    private func set(_ i: Int, _ change: (inout BatchJob) -> Void) {
        guard jobs.indices.contains(i) else { return }
        change(&jobs[i])
    }

    /// Chờ một bước chạy xong, cập nhật tiến độ của video lên danh sách.
    private func wait(_ i: Int, running: () -> Bool, progress: () -> Double, stage: () -> String) async {
        while running() {
            set(i) { $0.progress = progress(); $0.detail = stage() }
            try? await Task.sleep(nanoseconds: 400_000_000)
        }
    }

    private func fail(_ i: Int, _ why: String) {
        set(i) { $0.state = self.stopping ? .stopped : .failed(why); $0.detail = self.stopping ? "Đã dừng" : why }
    }

    private func lastError(_ log: [LogLine]) -> String {
        log.last(where: { $0.isError })?.text ?? "Không rõ lỗi."
    }

    /// Soạn lời dặn dịch riêng cho video này (như nút "Nhờ AI soạn đề xuất cho file này" ở bước 2) và lưu
    /// làm yêu cầu riêng của file, để bước dịch dùng. Đã có yêu cầu riêng bạn tự viết thì giữ nguyên.
    /// Không soạn được thì dịch bằng yêu cầu chung, không dừng video.
    private func draftInstructions(_ i: Int, project: ProjectModel, name: String, folder: URL) async {
        let key = PromptStore.fileKey(project.doc)
        guard PromptStore.load(key).isEmpty else { return }
        set(i) { $0.state = .working(.translate); $0.progress = 0; $0.detail = "AI đang soạn lời dặn dịch cho video này…" }
        let s = TranslateSettings.shared
        let apiKey = KeyStore.shared.keys(for: s.provider).first(where: { $0.enabled }).flatMap { KeyStore.shared.secret(for: $0) } ?? ""
        guard !apiKey.isEmpty || s.provider == .openaiCompatible else { return }
        do {
            let text = try await PromptStore.draft(doc: project.doc, kind: s.provider, model: s.model, key: apiKey, baseURL: s.baseURL)
            PromptStore.save(key, text)
            let file = folder.appendingPathComponent(name + "_loi-dan-dich.txt")
            try? text.write(to: file, atomically: true, encoding: .utf8)
            set(i) { $0.outputs.append(file) }
            project.addLog("AI đã soạn lời dặn dịch riêng cho video này.")
        } catch let f as ProviderFailure {
            project.addLog("Không soạn được lời dặn dịch (\(f.status == -1 ? f.code : f.message)); dịch bằng yêu cầu chung.")
        } catch {
            project.addLog("Không soạn được lời dặn dịch (\(error.localizedDescription)); dịch bằng yêu cầu chung.")
        }
    }

    private func process(_ i: Int) async {
        let job = jobs[i]
        let name = job.name
        let video = job.url
        let outFolder = Self.folder

        // 1. Lấy phụ đề theo cài đặt bước 1.
        set(i) { $0.state = .working(.capture); $0.progress = 0; $0.detail = "Đang lấy phụ đề…" }
        let cs = CaptureSettings.shared
        let opts = CaptureEngine.Options(source: cs.source, capcutLanguage: cs.capcutLanguage,
                                         localLanguage: cs.localLanguage, onDevice: cs.onDevice,
                                         hints: cs.source == .device ? cs.hints : [], limits: cs.limits)
        var cues: [Cue] = []
        capture.start(video: video, options: opts) { cues = $0 }
        await wait(i, running: { capture.running }, progress: { capture.progress }, stage: { capture.stage })
        guard !stopping else { return fail(i, "") }
        guard !cues.isEmpty else { return fail(i, "Lấy phụ đề: " + lastError(capture.log)) }
        let srcSRT = outFolder.appendingPathComponent(name + ".srt")
        try? SRTText.data(cues).write(to: srcSRT, options: .atomic)
        set(i) { $0.outputs.append(srcSRT) }

        // 2. Dịch bằng cài đặt bước 2 (bỏ qua nếu phụ đề đã là tiếng Việt).
        let project = ProjectModel(restore: false)
        do { try project.openSRT(data: SRTText.data(cues), name: name + ".srt") } catch {
            return fail(i, "Đọc phụ đề: \(error.localizedDescription)")
        }
        if doTranslate && !project.sourceIsVietnamese {
            if autoDraft { await draftInstructions(i, project: project, name: name, folder: outFolder) }
            guard !stopping else { return fail(i, "") }
            set(i) { $0.state = .working(.translate); $0.progress = 0; $0.detail = "Đang dịch…" }
            if let err = translator.start(project: project, config: TranslateSettings.shared.engineConfig) {
                return fail(i, "Dịch: " + err)
            }
            let total = Double(max(1, project.doc.entries.filter { $0.isTranslatable }.count))
            await wait(i, running: { translator.running },
                       progress: { Double(project.translatedCount) / total },
                       stage: { "Đã dịch \(project.translatedCount)/\(Int(total)) dòng" })
            guard !stopping else { return fail(i, "") }
            guard project.translatedCount > 0 else { return fail(i, "Dịch: " + lastError(project.log)) }
            let viSRT = outFolder.appendingPathComponent(name + "_vi.srt")
            try? SRTText.data(project.renderCues(bilingual: false)).write(to: viSRT, options: .atomic)
            set(i) { $0.outputs.append(viSRT) }
        }

        // 3. Giọng đọc theo cài đặt bước 3.
        var voice: URL? = nil
        var spans: [(Double, Double)] = []
        var warps: [Warp] = []
        let asSource = project.sourceIsVietnamese
        if doVoice && (asSource || project.translatedCount > 0) {
            set(i) { $0.state = .working(.voice); $0.progress = 0; $0.detail = "Đang tạo giọng…" }
            let lines = DubBuilder.lines(from: project.doc.entries, text: { ProjectModel.spoken($0, asSource: asSource) })
            let duration = (try? await AudioTools.duration(of: video)) ?? 0
            let total = max(duration, lines.map { $0.end }.max() ?? 0)
            dub.start(lines: lines, total: total, settings: VoiceSettings.shared, outputName: name) { url, results, w in
                voice = url
                warps = w
                spans = results.filter { !$0.skipped && $0.voiceSeconds > 0 }.map { ($0.placedAt, $0.placedAt + $0.voiceSeconds) }
            }
            await wait(i, running: { dub.running }, progress: { dub.progress }, stage: { dub.stage })
            guard !stopping else { return fail(i, "") }
            guard let v = voice else { return fail(i, "Giọng đọc: " + lastError(dub.log)) }
            set(i) { $0.outputs.append(v) }
        }

        // 4. Xuất video theo cài đặt bước 4.
        var rendered: URL? = nil
        if doRender {
            set(i) { $0.state = .working(.render); $0.progress = 0; $0.detail = "Đang xuất video…" }
            let rs = RenderSettings.shared
            let o: RenderOptions
            switch rs.makeOptions(music: nil) {
            case .success(let r): o = r.0
            case .failure(let e): return fail(i, "Xuất video: " + e.message)
            }
            let subCues = project.renderCues(bilingual: rs.bilingual)
            if spans.isEmpty { spans = TimeWarp.cues(subCues, warps).map { ($0.start, $0.end) } }
            let input = RenderInput(video: video, voice: voice, voiceSpans: spans, cues: subCues, warps: warps)
            render.start(input, options: o, name: name, saveToPhotos: rs.saveToPhotos, folder: rs.resolveFolder())
            await wait(i, running: { render.running }, progress: { render.progress }, stage: { render.stage })
            guard !stopping else { return fail(i, "") }
            guard let out = render.output else { return fail(i, "Xuất video: " + lastError(render.log)) }
            rendered = out
            set(i) { $0.outputs.append(out) }
        }

        // Thêm vào mục 7. Video nếu bạn chọn.
        if addToLibrary {
            let subs = jobs[safe: i]?.outputs.filter { $0.pathExtension.lowercased() == "srt" } ?? []
            if let r = rendered {
                _ = await VideoLibrary.shared.importFiles([r] + subs)
            } else if let id = job.libraryID {
                for s in subs {
                    VideoLibrary.shared.attachCues(VideoLibrary.loadCues(s), name: s.lastPathComponent, to: id)
                }
            } else {
                _ = await VideoLibrary.shared.importFiles([video] + subs)
            }
        }
        set(i) { $0.state = .done; $0.progress = 1; $0.detail = "Xong" }
    }
}
