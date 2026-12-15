// Các công cụ đọc phụ: giọng có sẵn của iPad, Google Cloud TTS và CapCut online. Piper ở PiperSpeech.swift.
// Mỗi công cụ trả âm thanh Float đơn kênh 24 kHz. `rate` 1.0 = tốc độ thường, lớn hơn = nhanh hơn.
import Foundation
import AVFoundation
import Security

protocol SpeechEngine: AnyObject {
    var title: String { get }
    func speak(_ text: String, rate: Double) async throws -> [Float]
    func speakMany(_ texts: [String], rate: Double, progress: @escaping (Double) -> Void) async throws -> [String: [Float]]
}

extension SpeechEngine {
    /// Mặc định: đọc lần lượt từng câu.
    func speakMany(_ texts: [String], rate: Double, progress: @escaping (Double) -> Void) async throws -> [String: [Float]] {
        var out: [String: [Float]] = [:]
        for (i, t) in texts.enumerated() {
            try Task.checkCancellation()
            out[t] = try await speak(t, rate: rate)
            progress(Double(i + 1) / Double(max(1, texts.count)))
        }
        return out
    }
}

// MARK: - Giọng của iPad (AVSpeechSynthesizer)

final class AppleSpeech: SpeechEngine {
    let voiceID: String?
    var title: String { "Giọng của iPad" }

    init(voiceID: String?) { self.voiceID = voiceID }

    static func vietnameseVoices() -> [AVSpeechSynthesisVoice] {
        AVSpeechSynthesisVoice.speechVoices().filter { $0.language.lowercased().hasPrefix("vi") }
            .sorted { $0.quality.rawValue > $1.quality.rawValue }
    }

    static func label(_ v: AVSpeechSynthesisVoice) -> String {
        switch v.quality {
        case .enhanced: return "\(v.name) (nâng cao)"
        case .premium: return "\(v.name) (cao cấp)"
        default: return v.name
        }
    }

    func speak(_ text: String, rate: Double) async throws -> [Float] {
        let utt = AVSpeechUtterance(string: text)
        if let id = voiceID, let v = AVSpeechSynthesisVoice(identifier: id) {
            utt.voice = v
        } else {
            utt.voice = AVSpeechSynthesisVoice(language: "vi-VN")
        }
        let base = Double(AVSpeechUtteranceDefaultSpeechRate)
        let lo = Double(AVSpeechUtteranceMinimumSpeechRate), hi = Double(AVSpeechUtteranceMaximumSpeechRate)
        utt.rate = Float(min(hi, max(lo, base * rate)))
        let job = AppleSpeechJob()
        return try await job.run(utt)
    }
}

/// Một lần đọc bằng AVSpeechSynthesizer.write: gom các bộ đệm, xong khi gặp bộ đệm rỗng (hoặc lâu không có thêm).
private final class AppleSpeechJob {
    private let synth = AVSpeechSynthesizer()
    private var raw: [Float] = []
    private var rate: Double = 22050
    private var cont: CheckedContinuation<[Float], Error>?
    private var last = Date()
    private var started = Date()
    private var finished = false
    private let lock = NSLock()

    func run(_ utt: AVSpeechUtterance) async throws -> [Float] {
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (c: CheckedContinuation<[Float], Error>) in
                lock.lock()
                cont = c
                started = Date()
                last = Date()
                lock.unlock()
                synth.write(utt) { [weak self] buffer in
                    guard let self else { return }
                    guard let pcm = buffer as? AVAudioPCMBuffer else { return }
                    if pcm.frameLength == 0 {
                        self.finish(nil)
                        return
                    }
                    let n = Int(pcm.frameLength)
                    var chunk = [Float](repeating: 0, count: n)
                    if let f = pcm.floatChannelData {
                        for i in 0..<n { chunk[i] = f[0][i] }
                    } else if let s = pcm.int16ChannelData {
                        for i in 0..<n { chunk[i] = Float(s[0][i]) / 32768 }
                    } else if let s = pcm.int32ChannelData {
                        for i in 0..<n { chunk[i] = Float(s[0][i]) / 2147483648 }
                    }
                    self.lock.lock()
                    self.rate = pcm.format.sampleRate
                    self.raw.append(contentsOf: chunk)
                    self.last = Date()
                    self.lock.unlock()
                }
                watch()
            }
        } onCancel: {
            self.synth.stopSpeaking(at: .immediate)
            self.finish(CancellationError())
        }
    }

    /// Một số bản iOS không gửi bộ đệm rỗng cuối: coi là xong khi 3 giây không có thêm âm thanh.
    private func watch() {
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.5) { [weak self] in
            guard let self else { return }
            self.lock.lock()
            let done = self.finished
            let idle = Date().timeIntervalSince(self.last)
            let total = Date().timeIntervalSince(self.started)
            let empty = self.raw.isEmpty
            self.lock.unlock()
            if done { return }
            if (!empty && idle > 3) || (empty && total > 20) {
                self.finish(empty ? AudioError.message("Giọng của iPad không đọc được câu này.") : nil)
            } else {
                self.watch()
            }
        }
    }

    private func finish(_ error: Error?) {
        lock.lock()
        if finished { lock.unlock(); return }
        finished = true
        let c = cont
        cont = nil
        let samples = raw
        let sr = rate
        lock.unlock()
        if let e = error {
            c?.resume(throwing: e)
        } else {
            c?.resume(returning: sr == AudioTools.sampleRate ? samples : AudioTools.resample(samples, from: sr))
        }
    }
}

// MARK: - Khóa Google TTS (lưu trong Keychain, không nằm trong tệp nào)

enum SecretStore {
    private static func query(_ account: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "vn.ent.subtitlestudio.tts",
         kSecAttrAccount as String: account]
    }

    static func save(_ value: String, account: String) {
        SecItemDelete(query(account) as CFDictionary)
        if value.isEmpty { return }
        var q = query(account)
        q[kSecValueData as String] = Data(value.utf8)
        q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(q as CFDictionary, nil)
    }

    static func load(account: String) -> String {
        var q = query(account)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return "" }
        return String(data: d, encoding: .utf8) ?? ""
    }

    /// Các khóa Google TTS, mỗi dòng một khóa.
    static var googleKeys: [String] {
        get { load(account: "google_tts").split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty } }
        set { save(newValue.joined(separator: "\n"), account: "google_tts") }
    }
}

// MARK: - Google Cloud Text-to-Speech (API chính thức, có thể tính tiền)

final class GoogleSpeech: SpeechEngine {
    static let base = "https://texttospeech.googleapis.com/v1"
    static let defaultLimit = 900_000

    let voice: String
    let keys: [String]
    let limit: Int
    private var dead = Set<Int>()
    private var next = 0
    private let lock = NSLock()
    var title: String { "Google TTS" }

    init(voice: String, keys: [String], limit: Int) {
        self.voice = voice
        self.keys = keys
        self.limit = limit
    }

    /// Google tính mức miễn phí riêng cho từng loại giọng.
    static func family(_ voice: String) -> String {
        let n = voice.lowercased()
        if n.contains("chirp3") { return "chirp3" }
        if n.contains("wavenet") || n.contains("standard") { return "wavenet" }
        if n.contains("neural2") || n.contains("polyglot") { return "neural2" }
        if n.contains("studio") { return "studio" }
        return "other"
    }

    static func usageKey(_ family: String) -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM"
        f.locale = Locale(identifier: "en_US_POSIX")
        return "gtts.usage.\(f.string(from: Date())).\(family)"
    }

    static func used(_ voice: String) -> Int { UserDefaults.standard.integer(forKey: usageKey(family(voice))) }

    private static let usageLock = NSLock()

    /// Ghi thêm số ký tự (âm = trả lại). Vượt giới hạn thì báo lỗi, không gửi.
    static func addUsage(_ chars: Int, voice: String, limit: Int?) throws {
        usageLock.lock()
        defer { usageLock.unlock() }
        let key = usageKey(family(voice))
        let total = UserDefaults.standard.integer(forKey: key) + chars
        if chars > 0, let l = limit, total > l {
            throw AudioError.message("Đã tới giới hạn \(l) ký tự Google TTS trong tháng. Muốn đọc tiếp (có thể bị tính tiền) thì tăng giới hạn.")
        }
        UserDefaults.standard.set(max(0, total), forKey: key)
    }

    static func listVoices(key: String) async throws -> [(String, String)] {
        var req = URLRequest(url: URL(string: "\(base)/voices?languageCode=vi-VN")!, timeoutInterval: 30)
        req.setValue(key, forHTTPHeaderField: "X-Goog-Api-Key")
        let (data, resp) = try await URLSession.shared.data(for: req)
        let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
        let obj = (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
        guard status == 200 else { throw AudioError.message(errorText(status, obj)) }
        let genders = ["MALE": "Nam", "FEMALE": "Nữ"]
        let voices = obj["voices"] as? [[String: Any]] ?? []
        return voices.compactMap { v -> (String, String)? in
            guard let name = v["name"] as? String, name.hasPrefix("vi-VN") else { return nil }
            return (name, genders[(v["ssmlGender"] as? String) ?? ""] ?? "?")
        }.sorted { $0.0 < $1.0 }
    }

    static func errorText(_ status: Int, _ obj: [String: Any]) -> String {
        let msg = ((obj["error"] as? [String: Any])?["message"] as? String) ?? ""
        return "Google TTS lỗi \(status): \(msg.prefix(200))"
    }

    private func pick(skip: Set<Int>) -> Int? {
        lock.lock()
        defer { lock.unlock() }
        for _ in keys.indices {
            let i = next % keys.count
            next += 1
            if !dead.contains(i) && !skip.contains(i) { return i }
        }
        return nil
    }

    private func markDead(_ i: Int) {
        lock.lock()
        dead.insert(i)
        lock.unlock()
    }

    func speak(_ text: String, rate: Double) async throws -> [Float] {
        guard !keys.isEmpty else { throw AudioError.message("Chưa có API key Google TTS.") }
        let body: [String: Any] = [
            "input": ["text": text],
            "voice": ["languageCode": "vi-VN", "name": voice],
            "audioConfig": ["audioEncoding": "LINEAR16", "sampleRateHertz": 24000,
                            "speakingRate": (min(2.0, max(0.25, rate)) * 1000).rounded() / 1000],
        ]
        let chars = text.count
        try Self.addUsage(chars, voice: voice, limit: limit)
        do {
            return try await send(body)
        } catch {
            try? Self.addUsage(-chars, voice: voice, limit: nil)   // không đọc được thì Google không tính
            throw error
        }
    }

    private func send(_ body: [String: Any]) async throws -> [Float] {
        var waits: [Double] = [5, 10, 20, 30, 60]
        var limited = Set<Int>()
        var lastError = "Mọi API key Google TTS đều không dùng được."
        let payload = try JSONSerialization.data(withJSONObject: body)
        while true {
            try Task.checkCancellation()
            guard let i = pick(skip: limited) else {
                if limited.isEmpty || waits.isEmpty { throw AudioError.message(lastError) }
                let pause = waits.removeFirst()
                try await Task.sleep(nanoseconds: UInt64(pause * 1_000_000_000))
                limited = []
                continue
            }
            var req = URLRequest(url: URL(string: "\(Self.base)/text:synthesize")!, timeoutInterval: 60)
            req.httpMethod = "POST"
            req.httpBody = payload
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.setValue(keys[i], forHTTPHeaderField: "X-Goog-Api-Key")
            let data: Data
            let status: Int
            do {
                let (d, resp) = try await URLSession.shared.data(for: req)
                data = d
                status = (resp as? HTTPURLResponse)?.statusCode ?? 0
            } catch {
                if Task.isCancelled { throw CancellationError() }
                throw AudioError.message("Không kết nối được Google TTS (\(error.localizedDescription)).")
            }
            let obj = (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
            if status == 200 {
                guard let b64 = obj["audioContent"] as? String, let wav = Data(base64Encoded: b64) else {
                    throw AudioError.message("Google TTS trả về âm thanh không đọc được.")
                }
                return try AudioTools.decodeWAV(wav)
            }
            lastError = Self.errorText(status, obj)
            if status == 429 || status >= 500 {
                limited.insert(i)
            } else if status == 401 || status == 403 || (status == 400 && lastError.contains("API key")) {
                markDead(i)
            } else {
                throw AudioError.message(lastError)
            }
        }
    }

    /// Đọc nhiều câu song song (4 câu cùng lúc), giữ đúng câu nào ra âm thanh nấy.
    func speakMany(_ texts: [String], rate: Double, progress: @escaping (Double) -> Void) async throws -> [String: [Float]] {
        var out: [String: [Float]] = [:]
        var index = 0
        var finished = 0
        try await withThrowingTaskGroup(of: (String, [Float]).self) { group in
            func addNext() {
                guard index < texts.count else { return }
                let t = texts[index]
                index += 1
                group.addTask {
                    let audio = try await self.speak(t, rate: rate)
                    return (t, audio)
                }
            }
            for _ in 0..<min(4, texts.count) { addNext() }
            while let item = try await group.next() {
                out[item.0] = item.1
                finished += 1
                progress(Double(finished) / Double(max(1, texts.count)))
                addNext()
            }
        }
        return out
    }
}

// MARK: - CapCut online (không chính thức, miễn phí)

struct CapCutVoice: Codable, Identifiable, Hashable {
    let voice_type: String
    let display_name: String
    let resource_id: String
    let lan: String
    var id: String { voice_type }

    static func all() -> [CapCutVoice] {
        guard let url = Bundle.main.url(forResource: "capcut_voices", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let list = try? JSONDecoder().decode([CapCutVoice].self, from: data) else { return [] }
        return list
    }

    static let languageNames: [String: String] = ["vi": "Tiếng Việt", "en": "Tiếng Anh", "zh": "Tiếng Trung", "ja": "Tiếng Nhật",
                                                  "jp": "Tiếng Nhật", "th": "Tiếng Thái", "id": "Tiếng Indonesia",
                                                  "fr": "Tiếng Pháp", "de": "Tiếng Đức", "es": "Tiếng Tây Ban Nha",
                                                  "pt": "Tiếng Bồ Đào Nha", "br": "Tiếng Bồ Đào Nha (Brazil)"]
}

final class CapCutSpeech: SpeechEngine {
    let voice: CapCutVoice
    let batch = 30
    let parallel = 4
    var log: (String) -> Void = { _ in }
    var title: String { "CapCut" }

    init(voice: CapCutVoice) { self.voice = voice }

    func speak(_ text: String, rate: Double) async throws -> [Float] {
        let got = try await batchWithSplit([text], rate: rate)
        guard let a = got[text] else { throw AudioError.message("CapCut không đọc được câu này.") }
        return a
    }

    func speakMany(_ texts: [String], rate: Double, progress: @escaping (Double) -> Void) async throws -> [String: [Float]] {
        let unique = Array(NSOrderedSet(array: texts).array as? [String] ?? texts).filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        var groups: [[String]] = []
        var i = 0
        while i < unique.count {
            groups.append(Array(unique[i..<min(unique.count, i + batch)]))
            i += batch
        }
        if !groups.isEmpty {
            log("Giọng CapCut: \(unique.count) câu, \(groups.count) lượt (\(batch) câu/lượt), gửi \(min(parallel, groups.count)) lượt cùng lúc.")
        }
        var out: [String: [Float]] = [:]
        var next = 0
        var done = 0
        try await withThrowingTaskGroup(of: [String: [Float]].self) { group in
            func addNext() {
                guard next < groups.count else { return }
                let g = groups[next]
                next += 1
                group.addTask { try await self.batchWithSplit(g, rate: rate) }
            }
            for _ in 0..<min(parallel, groups.count) { addNext() }
            while let part = try await group.next() {
                out.merge(part) { a, _ in a }
                done += part.count
                progress(Double(done) / Double(max(1, unique.count)))
                addNext()
            }
        }
        return out
    }

    /// Một lượt lỗi thì chia đôi và gửi lại phần còn thiếu (như synth.py).
    private func batchWithSplit(_ texts: [String], rate: Double, depth: Int = 0) async throws -> [String: [Float]] {
        do {
            let audio = try await CapCut.retrying(log: log) { try await self.once(texts, rate: rate) }
            var out: [String: [Float]] = [:]
            for (t, a) in zip(texts, audio) { out[t] = a }
            return out
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            if texts.count == 1 || depth >= 6 {
                throw AudioError.message("CapCut không đọc được: \(error.localizedDescription.prefix(200))")
            }
            log("Giọng CapCut: lượt \(texts.count) câu lỗi, chia đôi để thử lại.")
            let mid = texts.count / 2
            var out = try await batchWithSplit(Array(texts[0..<mid]), rate: rate, depth: depth + 1)
            out.merge(try await batchWithSplit(Array(texts[mid...]), rate: rate, depth: depth + 1)) { a, _ in a }
            return out
        }
    }

    private func once(_ texts: [String], rate: Double) async throws -> [[Float]] {
        let device = CapCutDevice.random()
        let rateText = String(format: "%.2f", min(2.0, max(0.5, rate)))
        let babi: [(String, Any)] = [("feature_entrance", "editor"), ("feature_entrance_detail", "editor-feature-text_to_speech"),
                                     ("feature_key", "text_to_speech"), ("scenario", "video_editor")]
        let blocks = texts.map { t -> String in
            "<voice name=\"\(CapCut.escapeXML(voice.voice_type))\" mock_tone_info=\"\" platform=\"sami\" "
            + "resource_id=\"\(voice.resource_id)\" emotion=\"\" emotion_scale=\"0\" style=\"\" role=\"\" "
            + "moyin_emotion=\"\" is_clone_tone=\"false\" need_subtitle_timestamp=\"false\">\n"
            + "<prosody rate=\"\(rateText)\">\(CapCut.escapeXML(t.trimmingCharacters(in: .whitespacesAndNewlines)))</prosody>\n</voice>"
        }
        let ssml = "<speak version=\"1.0\" xmlns=\"http://www.w3.org/2001/10/synthesis\" xml:lang=\"en-US\">\n"
            + blocks.joined(separator: "\n") + "\n</speak>"
        let extraInfo = CapCut.compactJSON([("benefit_info", [String: Any]())] as [(String, Any)])
        let signText = "appid:\(device["aid"])&did:\(device["device_id"])&creditDisable:false&ssml:\(CapCut.md5Hex(ssml))&extraInfo:\(extraInfo)"
        let sign = try CapCut.rsaEncryptBase64(signText)
        let payload: [(String, Any)] = [
            ("audio_format", "mp3"), ("babi_param", CapCut.compactJSON(babi)), ("credit_disable", false),
            ("extra_info", extraInfo), ("need_merge_voice", false), ("need_subtitle_timestamp", false),
            ("scene", "text_to_speech"), ("ssml", ssml), ("sign", sign),
        ]
        let body: [(String, Any)] = [
            ("bind_id", UUID().uuidString.lowercased()), ("can_queue", true), ("enter_from", "text_to_speech"),
            ("tasks", [[("context", UUID().uuidString.lowercased()), ("payload", CapCut.compactJSON(payload)),
                        ("req_key", "sami_text_to_speech"), ("task_version", "v3")] as [(String, Any)]] as [Any]),
        ]
        try Task.checkCancellation()
        let created = try await CapCut.post(device, path: "/lv/v1/common_task/new", body: body, babi: babi, appid: true)
        let cdata = created["data"] as? [String: Any] ?? [:]
        guard let tasks = cdata["tasks"] as? [[String: Any]], let first = tasks.first,
              let idAny = first["id"], let token = first["token"] as? String else {
            throw CapCutError.message("CapCut không nhận yêu cầu đọc (không có mã việc)")
        }
        let taskID = "\(idAny)"
        let bindID = (first["bind_id"] as? String) ?? (cdata["bind_id"] as? String) ?? ""
        let query: [(String, Any)] = [("tasks", [[("bind_id", bindID), ("id", taskID), ("req_key", "sami_text_to_speech"),
                                                  ("task_version", "v3"), ("token", token)] as [(String, Any)]] as [Any])]
        let limit = max(60.0, Double(texts.count) * 2.5)
        let started = Date()
        while Date().timeIntervalSince(started) < limit {
            try Task.checkCancellation()
            let res = try await CapCut.post(device, path: "/lv/v1/common_task/query", body: query, includeRegion: false, appid: true)
            let task = try CapCut.matchingTask(res, id: taskID)
            let status = CapCut.taskStatus(task)
            if CapCut.failed.contains(status) {
                let msg = (task["err_msg"] as? String) ?? (task["errmsg"] as? String) ?? status
                throw CapCutError.message("CapCut báo đọc thất bại: \(msg.prefix(160))")
            }
            if CapCut.succeeded.contains(status) {
                let p = try CapCut.payload(task, stage: "đọc giọng")
                guard let results = p["audio_subtitles"] as? [[String: Any]], results.count == texts.count else {
                    throw CapCutError.message("CapCut trả thiếu âm thanh")
                }
                var urls: [URL] = []
                for (k, item) in results.enumerated() {
                    guard let s = item["speech_url"] as? String, let u = URL(string: s), u.scheme == "https",
                          let host = u.host, host.contains("."), host != "localhost" else {
                        throw CapCutError.message("CapCut không trả âm thanh cho câu \(k + 1)")
                    }
                    urls.append(u)
                }
                return try await download(urls)
            }
            try await Task.sleep(nanoseconds: 500_000_000)
        }
        throw CapCutError.transient("CapCut đọc quá \(Int(limit)) giây chưa xong")
    }

    private func download(_ urls: [URL]) async throws -> [[Float]] {
        var out = [[Float]](repeating: [], count: urls.count)
        var next = 0
        try await withThrowingTaskGroup(of: (Int, [Float]).self) { group in
            func addNext() {
                guard next < urls.count else { return }
                let k = next
                next += 1
                group.addTask {
                    var lastError: Error = AudioError.message("Không tải được âm thanh CapCut")
                    for attempt in 0..<2 {
                        do {
                            let (data, resp) = try await CapCut.session.data(from: urls[k])
                            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
                            guard code < 400 else { throw AudioError.message("Tải âm thanh CapCut lỗi HTTP \(code)") }
                            let audio = try AudioTools.decodeData(data, ext: "mp3")
                            return (k, audio)
                        } catch {
                            lastError = error
                            if attempt == 0 { try await Task.sleep(nanoseconds: 1_000_000_000) }
                        }
                    }
                    throw lastError
                }
            }
            for _ in 0..<min(8, urls.count) { addNext() }
            while let item = try await group.next() {
                out[item.0] = item.1
                addNext()
            }
        }
        return out
    }
}
