// Giọng Piper chạy ngay trên iPad (không cần mạng), giống bản Windows.
// Dùng thư viện sherpa-onnx (bản 1.13.8, có sẵn espeak-ng để đổi chữ thành âm vị).
// Thư viện được tải khi dựng app bằng scripts/fetch-sherpa.sh. Nếu bản dựng thiếu thư viện,
// app vẫn chạy, chỉ báo là chưa có Piper.
import Foundation
#if canImport(SherpaOnnxC)
import SherpaOnnxC
#endif

// MARK: - Kho giọng Piper

/// Một giọng Piper đã nhập vào app.
struct PiperVoice: Identifiable, Hashable {
    let name: String          // tên hiển thị, ví dụ "vi_VN-chieuthanh-medium"
    let folder: URL
    let sampleRate: Int
    let speakers: [String]    // tên người đọc (giọng nhiều người đọc), rỗng nếu chỉ một
    var id: String { name }
    var model: URL { folder.appendingPathComponent("model.onnx") }
    var tokens: URL { folder.appendingPathComponent("tokens.txt") }
    var config: URL { folder.appendingPathComponent("config.json") }
}

enum PiperVoiceStore {
    /// Thư mục Tệp > ENT Subtitle Studio > Giọng Piper
    static var root: URL {
        let u = AudioTools.documentsFolder("Giọng Piper")
        return u
    }

    /// Thư mục espeak-ng-data đi kèm app (cần cho Piper đổi chữ ra âm vị).
    static var espeakData: URL? {
        guard let u = Bundle.main.url(forResource: "espeak-ng-data", withExtension: nil) else { return nil }
        return FileManager.default.fileExists(atPath: u.appendingPathComponent("phontab").path) ? u : nil
    }

    static func list() -> [PiperVoice] {
        let fm = FileManager.default
        guard let dirs = try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil) else { return [] }
        var out: [PiperVoice] = []
        for d in dirs {
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: d.path, isDirectory: &isDir), isDir.boolValue else { continue }
            let m = d.appendingPathComponent("model.onnx")
            let t = d.appendingPathComponent("tokens.txt")
            let c = d.appendingPathComponent("config.json")
            guard fm.fileExists(atPath: m.path), fm.fileExists(atPath: t.path) else { continue }
            var rate = 22050
            var speakers: [String] = []
            if let data = try? Data(contentsOf: c),
               let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                rate = sampleRate(obj)
                speakers = speakerNames(obj)
            }
            out.append(PiperVoice(name: d.lastPathComponent, folder: d, sampleRate: rate, speakers: speakers))
        }
        return out.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    static func delete(_ v: PiperVoice) {
        try? FileManager.default.removeItem(at: v.folder)
    }

    /// Nhập các tệp người dùng chọn: mỗi giọng gồm tệp .onnx và tệp .onnx.json (hoặc .json) cùng tên.
    /// Trả về tên các giọng đã nhập; ném lỗi tiếng Việt nếu thiếu tệp.
    static func importFiles(_ urls: [URL]) throws -> [String] {
        var models: [URL] = []
        var configs: [URL] = []
        for u in urls {
            let n = u.lastPathComponent.lowercased()
            if n.hasSuffix(".onnx") { models.append(u) }
            else if n.hasSuffix(".json") { configs.append(u) }
        }
        if models.isEmpty {
            throw AudioError.message("Chưa chọn tệp .onnx. Hãy chọn cùng lúc tệp .onnx và tệp .onnx.json của giọng.")
        }
        var done: [String] = []
        var missing: [String] = []
        for m in models {
            let base = m.deletingPathExtension().lastPathComponent          // vi_VN-chieuthanh-medium
            let cfg = configs.first { c in
                let n = c.lastPathComponent
                return n == base + ".onnx.json" || n == base + ".json"
            }
            guard let cfg = cfg else { missing.append(m.lastPathComponent); continue }
            try importOne(model: m, config: cfg, name: base)
            done.append(base)
        }
        if done.isEmpty && !missing.isEmpty {
            throw AudioError.message("Thiếu tệp cấu hình đi kèm: \(missing.joined(separator: ", ")). Cần tệp cùng tên, đuôi .onnx.json.")
        }
        return done
    }

    private static func importOne(model: URL, config: URL, name: String) throws {
        let fm = FileManager.default
        let cfgData = try readScoped(config)
        guard let obj = try? JSONSerialization.jsonObject(with: cfgData) as? [String: Any],
              let idMap = obj["phoneme_id_map"] as? [String: Any] else {
            throw AudioError.message("Tệp \(config.lastPathComponent) không phải cấu hình giọng Piper.")
        }
        // Giọng dùng bính âm (tiếng Trung) không chạy được với espeak.
        if (obj["phoneme_type"] as? String) == "pinyin" {
            throw AudioError.message("Giọng \(name) dùng bính âm, app chưa hỗ trợ loại này.")
        }

        let dest = root.appendingPathComponent(safeName(name), isDirectory: true)
        let tmp = root.appendingPathComponent(".dang-nhap-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: tmp, withIntermediateDirectories: true)
        do {
            // 1. tokens.txt: mỗi dòng "âm-vị số", như công cụ chuyển đổi của sherpa-onnx.
            try tokensText(idMap).data(using: .utf8)!.write(to: tmp.appendingPathComponent("tokens.txt"))
            try cfgData.write(to: tmp.appendingPathComponent("config.json"))

            // 2. Chép mô hình rồi thêm thông tin mô tả mà sherpa-onnx cần.
            let out = tmp.appendingPathComponent("model.onnx")
            let ok = model.startAccessingSecurityScopedResource()
            defer { if ok { model.stopAccessingSecurityScopedResource() } }
            try fm.copyItem(at: model, to: out)
            if !hasSherpaMetadata(out) {
                let h = try FileHandle(forWritingTo: out)
                defer { try? h.close() }
                _ = try h.seekToEnd()
                try h.write(contentsOf: metadataBytes(obj))
            }

            if fm.fileExists(atPath: dest.path) { try fm.removeItem(at: dest) }
            try fm.moveItem(at: tmp, to: dest)
        } catch {
            try? fm.removeItem(at: tmp)
            throw error
        }
    }

    private static func readScoped(_ u: URL) throws -> Data {
        let ok = u.startAccessingSecurityScopedResource()
        defer { if ok { u.stopAccessingSecurityScopedResource() } }
        return try Data(contentsOf: u)
    }

    private static func safeName(_ s: String) -> String {
        let bad = CharacterSet(charactersIn: "/\\:?*\"<>|")
        let t = s.components(separatedBy: bad).joined(separator: "_").trimmingCharacters(in: .whitespaces)
        return t.isEmpty ? "giong-piper" : t
    }

    static func sampleRate(_ obj: [String: Any]) -> Int {
        var r = ((obj["audio"] as? [String: Any])?["sample_rate"] as? NSNumber)?.intValue ?? 22050
        if r == 22500 { r = 22050 }
        return r
    }

    static func speakerNames(_ obj: [String: Any]) -> [String] {
        let n = (obj["num_speakers"] as? NSNumber)?.intValue ?? 1
        guard n > 1 else { return [] }
        var names = Array(repeating: "", count: n)
        if let map = obj["speaker_id_map"] as? [String: Any] {
            for (k, v) in map {
                if let i = (v as? NSNumber)?.intValue, i >= 0, i < n { names[i] = k }
            }
        }
        for i in 0..<n where names[i].isEmpty { names[i] = "Người đọc \(i)" }
        return names
    }

    /// Giống generate_tokens() trong add_meta_data.py của sherpa-onnx.
    static func tokensText(_ idMap: [String: Any]) -> String {
        var lines: [(String, Int)] = []
        for (s, v) in idMap {
            if s == "\n" || s.unicodeScalars.count != 1 { continue }
            var id: Int? = nil
            if let arr = v as? [Any], let first = arr.first as? NSNumber { id = first.intValue }
            else if let num = v as? NSNumber { id = num.intValue }
            if let id = id { lines.append((s, id)) }
        }
        lines.sort { $0.1 < $1.1 }
        return lines.map { "\($0.0) \($0.1)\n" }.joined()
    }

    /// Mô hình đã có thông tin cho sherpa-onnx chưa (ví dụ tải sẵn từ sherpa-onnx)?
    /// Thông tin này nằm ở cuối tệp, nên chỉ đọc 64 KB cuối.
    private static func hasSherpaMetadata(_ u: URL) -> Bool {
        guard let h = try? FileHandle(forReadingFrom: u) else { return false }
        defer { try? h.close() }
        guard let size = try? h.seekToEnd() else { return false }
        let start = size > 65536 ? size - 65536 : 0
        try? h.seek(toOffset: start)
        guard let tail = try? h.readToEnd() else { return false }
        return tail.range(of: Data("model_type".utf8)) != nil && tail.range(of: Data("n_speakers".utf8)) != nil
    }

    /// Các mục metadata_props (trường số 14 của ModelProto) ghi nối vào cuối tệp .onnx.
    /// Protobuf gộp các trường lặp lại khi hai đoạn được nối với nhau, nên cách này tương đương onnx.save().
    private static func metadataBytes(_ obj: [String: Any]) -> Data {
        let espeak = obj["espeak"] as? [String: Any]
        let voice = (obj["lang_code"] as? String) ?? (espeak?["voice"] as? String) ?? "vi"
        let lang = obj["language"] as? [String: Any]
        let language = (lang?["name_english"] as? String) ?? languageName(lang?["family"] as? String ?? String(voice.prefix(2)))
        let speakers = (obj["num_speakers"] as? NSNumber)?.intValue ?? 1
        let meta: [(String, String)] = [
            ("model_type", "vits"),
            ("comment", "piper"),
            ("language", language),
            ("voice", voice == "pt-PT" ? "pt" : voice),
            ("version", "1"),
            ("has_espeak", "1"),
            ("has_g2pw", "0"),
            ("n_speakers", String(speakers)),
            ("sample_rate", String(sampleRate(obj)))
        ]
        var out = Data()
        for (k, v) in meta {
            var entry = Data()
            entry.append(0x0A); appendVarint(&entry, UInt64(k.utf8.count)); entry.append(contentsOf: Array(k.utf8))
            entry.append(0x12); appendVarint(&entry, UInt64(v.utf8.count)); entry.append(contentsOf: Array(v.utf8))
            out.append(0x72); appendVarint(&out, UInt64(entry.count)); out.append(entry)
        }
        return out
    }

    private static func appendVarint(_ d: inout Data, _ value: UInt64) {
        var v = value
        while v >= 0x80 {
            d.append(UInt8(v & 0x7F) | 0x80)
            v >>= 7
        }
        d.append(UInt8(v))
    }

    private static func languageName(_ code: String) -> String {
        let names = ["vi": "Vietnamese", "en": "English", "zh": "Chinese", "fr": "French", "de": "German",
                     "es": "Spanish", "ja": "Japanese", "ko": "Korean", "ru": "Russian", "pt": "Portuguese"]
        return names[code.lowercased()] ?? "Unknown"
    }
}

// MARK: - Công cụ đọc Piper

/// Bản dựng này có thư viện Piper hay không.
enum PiperSupport {
    static var available: Bool {
        #if canImport(SherpaOnnxC)
        return PiperVoiceStore.espeakData != nil
        #else
        return false
        #endif
    }
}

final class PiperSpeech: SpeechEngine {
    let voice: PiperVoice
    let speaker: Int
    let expressive: Bool
    /// Số bản mô hình đọc song song khi tạo cả rãnh (nil = tự chọn theo số nhân và bộ nhớ của máy).
    let workers: Int?
    var title: String { "Piper · \(voice.name)" }

    /// Giữ các bản mô hình đã nạp để lần sau không phải nạp lại (mỗi lần nạp mất vài giây).
    private static var loaded: [String: [PiperModel]] = [:]
    private static let lock = NSLock()

    init(voice: PiperVoice, speaker: Int, expressive: Bool, workers: Int? = nil) {
        self.voice = voice
        self.speaker = speaker
        self.expressive = expressive
        self.workers = workers
    }

    /// Chọn số bản đọc song song. Câu phụ đề ngắn nên một bản dùng nhiều luồng chạy kém;
    /// đo trên máy ảo: 3 bản mỗi bản 1 luồng nhanh gấp 3,7 lần một bản 4 luồng. Máy ít bộ nhớ thì bớt bản.
    static func autoWorkers() -> Int {
        let cores = ProcessInfo.processInfo.activeProcessorCount
        let gb = Double(ProcessInfo.processInfo.physicalMemory) / 1_073_741_824
        var n = max(1, min(6, cores - (cores >= 6 ? 1 : 0)))
        if gb < 2.5 { n = min(n, 2) } else if gb < 3.5 { n = min(n, 3) } else if gb < 5.5 { n = min(n, 4) }
        return n
    }

    static func threads(for workers: Int) -> Int {
        let cores = ProcessInfo.processInfo.activeProcessorCount
        return workers <= 1 ? max(1, min(4, cores)) : max(1, cores / (workers * 2))
    }

    /// Lấy `count` bản mô hình; nạp thêm (song song) nếu còn thiếu. Bản đầu dùng cho nghe thử từng câu.
    private func models(_ count: Int) throws -> [PiperModel] {
        let key = voice.folder.path + "|" + (expressive ? "1" : "0") + "|" + String(count)
        PiperSpeech.lock.lock()
        defer { PiperSpeech.lock.unlock() }
        if let m = PiperSpeech.loaded[key] { return m }
        PiperSpeech.loaded = [:]    // chỉ giữ một bộ để tiết kiệm bộ nhớ
        let t = PiperSpeech.threads(for: count)
        var made = [PiperModel?](repeating: nil, count: count)
        var failure: Error? = nil
        let guardLock = NSLock()
        let v = voice, ex = expressive
        DispatchQueue.concurrentPerform(iterations: count) { i in
            do {
                let m = try PiperModel(voice: v, expressive: ex, threads: t)
                guardLock.lock(); made[i] = m; guardLock.unlock()
            } catch {
                guardLock.lock(); failure = error; guardLock.unlock()
            }
        }
        if let failure { throw failure }
        let list = made.compactMap { $0 }
        PiperSpeech.loaded[key] = list
        return list
    }

    static func unloadAll() {
        lock.lock()
        loaded = [:]
        lock.unlock()
    }

    private func currentModels() -> [PiperModel]? {
        PiperSpeech.lock.lock(); defer { PiperSpeech.lock.unlock() }
        let prefix = voice.folder.path + "|" + (expressive ? "1" : "0") + "|"
        return PiperSpeech.loaded.first(where: { $0.key.hasPrefix(prefix) })?.value
    }

    private func loadModels(_ count: Int) async throws -> [PiperModel] {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<[PiperModel], Error>) in
            DispatchQueue.global(qos: .userInitiated).async {
                do { cont.resume(returning: try self.models(count)) } catch { cont.resume(throwing: error) }
            }
        }
    }

    /// Đọc một câu (nghe thử, đọc lại câu dài): dùng bộ mô hình đang nạp, không nạp thêm.
    func speak(_ text: String, rate: Double) async throws -> [Float] {
        let current = currentModels()
        let m: PiperModel
        if let c = current, !c.isEmpty {
            m = c.min(by: { $0.busy < $1.busy }) ?? c[0]
        } else {
            m = try await loadModels(1)[0]
        }
        return try await m.generate(text, speaker: speaker, speed: rate)
    }

    /// Tạo cả rãnh: chia các câu cho nhiều bản mô hình đọc cùng lúc.
    func speakMany(_ texts: [String], rate: Double, progress: @escaping (Double) -> Void) async throws -> [String: [Float]] {
        let want = texts.count < 6 ? 1 : min(texts.count, workers ?? PiperSpeech.autoWorkers())
        let pool: [PiperModel]
        if let c = currentModels(), c.count >= want { pool = c } else { pool = try await loadModels(max(1, want)) }
        // Câu dài đọc trước để các bản xong gần cùng lúc.
        let order = texts.sorted { $0.count > $1.count }
        var out: [String: [Float]] = [:]
        var next = 0
        var done = 0
        let sid = speaker
        try await withThrowingTaskGroup(of: (Int, String, [Float]).self) { group in
            func feed(_ w: Int) {
                guard next < order.count else { return }
                let t = order[next]
                next += 1
                let m = pool[w]
                group.addTask {
                    let a = try await m.generate(t, speaker: sid, speed: rate)
                    return (w, t, a)
                }
            }
            for w in pool.indices { feed(w) }
            while let (w, t, a) = try await group.next() {
                out[t] = a
                done += 1
                progress(Double(done) / Double(max(1, order.count)))
                feed(w)
            }
        }
        return out
    }
}

/// Một mô hình Piper đã nạp. Mỗi bản chỉ đọc một câu một lúc (an toàn); nhiều bản thì đọc song song.
final class PiperModel {
    let sampleRate: Double
    private let queue = DispatchQueue(label: "vn.ent.piper", qos: .userInitiated)
    private let countLock = NSLock()
    private var pending = 0
    var busy: Int { countLock.lock(); defer { countLock.unlock() }; return pending }
    private func track(_ d: Int) { countLock.lock(); pending += d; countLock.unlock() }
    #if canImport(SherpaOnnxC)
    private let tts: OpaquePointer
    #endif

    /// noise: (noise_scale, noise_w) riêng (tab Sách chọn cách đọc); nil thì theo `expressive`.
    init(voice: PiperVoice, expressive: Bool, threads: Int = 4, noise: (Float, Float)? = nil) throws {
        #if canImport(SherpaOnnxC)
        guard let espeak = PiperVoiceStore.espeakData else {
            throw AudioError.message("Bản app này thiếu dữ liệu espeak-ng-data nên chưa đọc được giọng Piper. Hãy dựng lại app theo hướng dẫn.")
        }
        let strings = CStrings()
        var vits = SherpaOnnxOfflineTtsVitsModelConfig()
        vits.model = strings.make(voice.model.path)
        vits.lexicon = strings.make("")
        vits.tokens = strings.make(voice.tokens.path)
        vits.data_dir = strings.make(espeak.path)
        vits.dict_dir = strings.make("")
        // Giống bản Windows: chế độ "diễn cảm" dùng noise 0.9 / 1.0, thường dùng 0.667 / 0.8.
        vits.noise_scale = noise?.0 ?? (expressive ? 0.9 : 0.667)
        vits.noise_scale_w = noise?.1 ?? (expressive ? 1.0 : 0.8)
        vits.length_scale = 1.0

        var modelConfig = SherpaOnnxOfflineTtsModelConfig()
        modelConfig.vits = vits
        modelConfig.num_threads = Int32(max(1, threads))
        modelConfig.debug = 0
        modelConfig.provider = strings.make("cpu")

        var config = SherpaOnnxOfflineTtsConfig()
        config.model = modelConfig
        config.rule_fsts = strings.make("")
        config.rule_fars = strings.make("")
        config.max_num_sentences = 1
        config.silence_scale = 0.2

        guard let t = SherpaOnnxCreateOfflineTts(&config) else {
            throw AudioError.message("Không nạp được giọng \(voice.name). Tệp có thể hỏng hoặc không phải giọng Piper; hãy nhập lại cả tệp .onnx và .onnx.json.")
        }
        tts = t
        sampleRate = Double(SherpaOnnxOfflineTtsSampleRate(t))
        withExtendedLifetime(strings) {}
        #else
        throw AudioError.message("Bản app này được dựng chưa kèm thư viện Piper. Hãy dựng lại app theo hướng dẫn (bước tải sherpa-onnx).")
        #endif
    }

    deinit {
        #if canImport(SherpaOnnxC)
        SherpaOnnxDestroyOfflineTts(tts)
        #endif
    }

    /// Đọc một câu. speed 1.0 = thường, lớn hơn = nhanh hơn. Trả Float đơn kênh 24 kHz.
    func generate(_ text: String, speaker: Int, speed: Double) async throws -> [Float] {
        try Task.checkCancellation()
        #if canImport(SherpaOnnxC)
        let rate = sampleRate
        track(1)
        defer { track(-1) }
        let samples: [Float] = try await withCheckedThrowingContinuation { (cont: CheckedContinuation<[Float], Error>) in
            queue.async {
                let s = Float(min(3.0, max(0.3, speed)))
                guard let audio = SherpaOnnxOfflineTtsGenerate(self.tts, text, Int32(speaker), s) else {
                    cont.resume(throwing: AudioError.message("Piper không đọc được câu: \(text.prefix(40))"))
                    return
                }
                let n = Int(audio.pointee.n)
                var out: [Float] = []
                if n > 0, let p = audio.pointee.samples {
                    out = Array(UnsafeBufferPointer(start: p, count: n))
                }
                SherpaOnnxDestroyOfflineTtsGeneratedAudio(audio)
                cont.resume(returning: out)
            }
        }
        try Task.checkCancellation()
        if samples.isEmpty { return [] }
        return rate == AudioTools.sampleRate ? samples : AudioTools.resample(samples, from: rate)
        #else
        throw AudioError.message("Bản app này chưa kèm thư viện Piper.")
        #endif
    }
}

/// Giữ chuỗi C sống đến khi sherpa-onnx đọc xong cấu hình.
private final class CStrings {
    private var ptrs: [UnsafeMutablePointer<CChar>] = []
    func make(_ s: String) -> UnsafePointer<CChar>? {
        guard let p = strdup(s) else { return nil }
        ptrs.append(p)
        return UnsafePointer(p)
    }
    deinit { for p in ptrs { free(p) } }
}
