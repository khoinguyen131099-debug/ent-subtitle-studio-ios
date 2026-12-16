// Ghép giọng đọc từng câu thành một rãnh giọng theo mốc thời gian phụ đề (viết lại theo media/tts.py).
// Chế độ thường: không bao giờ để hai câu đè nhau, câu dài hơn chỗ trống thì câu sau lùi lại.
// Chế độ làm chậm video: câu nào cũng vào đúng lúc diễn giả nói; giọng đọc nhanh vừa phải, đoạn video đó chậm lại phần còn thiếu.
import Foundation

enum FitMode: String, CaseIterable, Identifiable {
    case natural, slowVideo, speedUp
    var id: String { rawValue }
    var title: String {
        switch self {
        case .natural: return "Giữ tốc độ tự nhiên"
        case .slowVideo: return "Tăng tốc giọng + làm chậm nhẹ đoạn video (khuyên dùng)"
        case .speedUp: return "Đọc nhanh hơn câu dài"
        }
    }
}

struct DubOptions {
    var fit: FitMode = .natural
    var speed = 1.0          // tốc độ chung
    var maxSpeed = 1.4       // câu dài được đọc nhanh tối đa bấy nhiêu lần
    var maxSlow = 1.2        // đoạn video dài ra tối đa bấy nhiêu lần (1.2 = phát ở 0,83×)
    var tailSilence = 0.0    // khoảng lặng tối thiểu sau mỗi câu
    var joinSentences = false
    var stretch = true       // true = chỉnh tốc độ bằng app (mặc định bản Windows); false = cho giọng đọc lại nhanh hơn
}

struct DubLine: Hashable {
    let position: Int
    let start: Double
    let end: Double
    let text: String
}

struct LineResult: Identifiable, Hashable {
    let position: Int
    let slotStart: Double
    let slotEnd: Double
    let placedAt: Double
    let voiceSeconds: Double
    let speed: Double
    let delayedBy: Double
    let overflow: Double
    let spoken: String
    let room: Double
    let skipped: Bool
    var slow: Double = 1      // đoạn video của câu này dài ra bao nhiêu lần
    var lead: Double = 0      // giây đặt giọng SỚM hơn (mượn khoảng lặng của câu trước)
    var lend: Double = 0      // giây giọng tràn sang câu sau (câu sau lùi giọng đúng bấy nhiêu)
    var pushed: Double = 0    // giây giọng bị lùi vì câu trước mượn chỗ
    var id: Int { position }
    var needsFix: Bool { delayedBy > 0.05 || overflow > 0.05 }
}

struct DubTrack {
    let samples: [Float]
    let lines: [LineResult]
    var warps: [Warp] = []    // các đoạn video cần làm chậm (giây trên video gốc)
    var duration: Double { AudioTools.seconds(samples) }
}

/// Nhớ âm thanh theo (câu, tốc độ): sửa vài câu rồi tạo lại thì chỉ đọc lại các câu đó.
/// Lưu xuống ổ (thư mục Caches, 16 bit) chứ không giữ trong bộ nhớ: tệp hàng nghìn câu không làm app bị tắt,
/// và app bị tắt giữa chừng hay bấm Dừng thì lần sau đọc tiếp từ chỗ dừng.
final class SpeechCache {
    let engineKey: String
    private let folder: URL

    static var root: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("giong-doc", isDirectory: true)
    }

    init(engineKey: String) {
        self.engineKey = engineKey
        let fm = FileManager.default
        folder = SpeechCache.root.appendingPathComponent(SpeechCache.hash(engineKey), isDirectory: true)
        try? fm.createDirectory(at: folder, withIntermediateDirectories: true)
        // Dọn bộ nhớ của giọng khác không dùng quá 7 ngày.
        let old = Date().addingTimeInterval(-7 * 86400)
        for d in (try? fm.contentsOfDirectory(at: SpeechCache.root, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        where d != folder {
            let m = (try? d.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
            if m < old { try? fm.removeItem(at: d) }
        }
        try? fm.setAttributes([.modificationDate: Date()], ofItemAtPath: folder.path)
        // Câu đọc từ hơn 14 ngày trước thì bỏ, để thư mục không lớn mãi.
        let stale = Date().addingTimeInterval(-14 * 86400)
        for f in (try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? [] {
            let m = (try? f.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
            if m < stale { try? fm.removeItem(at: f) }
        }
    }

    func has(_ text: String, _ rate: Double) -> Bool {
        FileManager.default.fileExists(atPath: url(text, rate).path)
    }

    /// FNV-1a 64 bit: đủ để đặt tên tệp, không cần mã hóa.
    static func hash(_ s: String) -> String {
        var h: UInt64 = 0xcbf29ce484222325
        for b in s.utf8 { h = (h ^ UInt64(b)) &* 0x100000001b3 }
        return String(h, radix: 16)
    }

    /// Tên tệp: phần đầu theo câu gốc (để xóa mọi bản của một câu), phần sau theo tốc độ và cách nén.
    private func url(_ text: String, _ rate: Double) -> URL {
        var base = text
        var qual = ""
        if text.hasPrefix("~"), let bar = text.firstIndex(of: "|") {
            qual = String(text[..<bar])
            base = String(text[text.index(after: bar)...])
        }
        let name = SpeechCache.hash(base) + "_" + String(base.utf8.count) + "_" + SpeechCache.hash(String(format: "%.4f", rate) + qual)
        return folder.appendingPathComponent(name + ".pcm")
    }

    func get(_ text: String, _ rate: Double) -> [Float]? {
        guard let data = try? Data(contentsOf: url(text, rate)) else { return nil }
        let n = data.count / 2
        var out = [Float](repeating: 0, count: n)
        data.withUnsafeBytes { raw in
            let p = raw.bindMemory(to: Int16.self)
            for i in 0..<n { out[i] = Float(Int16(littleEndian: p[i])) / 32767 }
        }
        return out
    }

    func set(_ text: String, _ rate: Double, _ audio: [Float]) {
        var data = Data(count: audio.count * 2)
        data.withUnsafeMutableBytes { raw in
            let p = raw.bindMemory(to: Int16.self)
            for (i, v) in audio.enumerated() {
                p[i] = Int16(max(-1, min(1, v)) * 32767).littleEndian
            }
        }
        try? data.write(to: url(text, rate), options: .atomic)
    }

    func forget(_ text: String) {
        let prefix = SpeechCache.hash(text) + "_" + String(text.utf8.count) + "_"
        let fm = FileManager.default
        for f in (try? fm.contentsOfDirectory(atPath: folder.path)) ?? [] where f.hasPrefix(prefix) {
            try? fm.removeItem(at: folder.appendingPathComponent(f))
        }
    }
}

struct DubBuilder {
    let engine: SpeechEngine
    let cache: SpeechCache
    let options: DubOptions
    let rules: TTSRules

    static func lines(from entries: [SubtitleEntry], text: (SubtitleEntry) -> String = { $0.translatedText }) -> [DubLine] {
        entries.compactMap { e in
            guard !e.parseError, let s = e.startSeconds, let end = e.endSeconds else { return nil }
            return DubLine(position: e.position, start: s, end: end, text: text(e))
        }
    }

    /// Nối các dòng bị chẻ giữa câu để đọc liền một hơi (mốc = dòng đầu, hết ở dòng cuối).
    static func joinSentences(_ lines: [DubLine], maxLines: Int = 3, maxGap: Double = 0.3, maxSeconds: Double = 8) -> [DubLine] {
        var out: [DubLine] = []
        var count = 0
        for ln in lines.sorted(by: { ($0.start, $0.position) < ($1.start, $1.position) }) {
            if let last = out.last, count < maxLines,
               !last.text.trimmingCharacters(in: .whitespaces).isEmpty,
               !ln.text.trimmingCharacters(in: .whitespaces).isEmpty,
               !RegexKit.matches("[.!?…][\"'”’)\\]]*\\s*$", last.text),
               ln.start - last.end <= maxGap, ln.end - last.start <= maxSeconds {
                out[out.count - 1] = DubLine(position: last.position, start: last.start, end: max(last.end, ln.end),
                                             text: last.text.trimmingCharacters(in: .whitespaces) + " " + ln.text.trimmingCharacters(in: .whitespaces))
                count += 1
            } else {
                out.append(ln)
                count = 1
            }
        }
        return out
    }

    func speak(_ text: String, rate: Double) async throws -> [Float] {
        if let a = cache.get(text, rate) { return a }
        let a = try await engine.speak(text, rate: rate)
        cache.set(text, rate, a)
        return a
    }

    /// Một câu: trả (âm thanh, hệ số tăng tốc thực tế).
    func synthLine(_ text: String, room: Double) async throws -> ([Float], Double) {
        var audio = try await speak(text, rate: options.speed)
        var dur = AudioTools.seconds(audio)
        guard options.fit != .natural, room > 0, dur > room else { return (audio, 1) }
        let natural = dur
        if options.stretch {
            // Chỉnh tốc độ bằng app: nén câu đã đọc một lần, giữ nguyên cao độ (như bản Windows).
            let tempo = min(options.maxSpeed, dur / room)
            let key = String(format: "~stretch %.4f|", tempo) + text
            if let a = cache.get(key, options.speed) {
                audio = a
            } else {
                audio = try AudioTools.timeStretch(audio, tempo: tempo)
                cache.set(key, options.speed, audio)
            }
            dur = AudioTools.seconds(audio)
            return (audio, dur > 0 ? natural / dur : 1)
        }
        var scale = 1.0
        for _ in 0..<3 {
            scale = min(options.maxSpeed, scale * dur / room)
            audio = try await speak(text, rate: options.speed * ((scale * 100).rounded() / 100))
            dur = AudioTools.seconds(audio)
            if dur <= room || scale >= options.maxSpeed { break }
        }
        return (audio, dur > 0 ? natural / dur : 1)
    }

    func build(_ input: [DubLine], totalSeconds: Double, progress: @escaping (Double, String) -> Void) async throws -> DubTrack {
        let source = options.joinSentences ? Self.joinSentences(input) : input
        let ordered = source.sorted { ($0.start, $0.position) < ($1.start, $1.position) }
        let spokenList = ordered.map { VNText.normalize($0.text, rules) }
        // Đọc trước mọi câu cùng lúc (CapCut gửi nhiều câu một lượt, Google gửi song song).
        var seen = Set<String>()
        let unique = spokenList.filter { !$0.isEmpty && seen.insert($0).inserted }
        let todo = unique.filter { !cache.has($0, options.speed) }
        if !todo.isEmpty {
            let ready = unique.count - todo.count
            progress(0, "Đang đọc \(todo.count) câu" + (ready > 0 ? " (đã có sẵn \(ready) câu)…" : "…"))
            // Đọc theo từng đợt và lưu ngay: bộ nhớ không phình, bị ngắt thì giữ được phần đã đọc.
            let n = todo.count
            let batch = 48
            var finished = 0
            for first in stride(from: 0, to: n, by: batch) {
                try Task.checkCancellation()
                let part = Array(todo[first..<min(n, first + batch)])
                let base = finished
                let got = try await engine.speakMany(part, rate: options.speed) { v in
                    let k = base + Int((v * Double(part.count)).rounded())
                    progress(0.7 * Double(k) / Double(n), "Đang đọc câu \(k)/\(n)…")
                }
                for (t, a) in got { cache.set(t, options.speed, a) }
                finished += part.count
            }
        }
        let sr = AudioTools.sampleRate
        var mix: [Float] = []     // ghép dần từng câu, không giữ âm thanh từng câu trong bộ nhớ
        var results: [LineResult] = []
        var warps: [Warp] = []
        let slowMode = options.fit == .slowVideo
        let maxBorrow = 0.5      // mỗi bên mượn tối đa bấy nhiêu giây để cứu câu còn đè
        var cursor = 0.0         // lúc giọng trước kết thúc (+ khoảng lặng sau câu)
        var pending = 0.0        // giây giọng câu này phải lùi vì câu trước mượn chỗ
        for (i, ln) in ordered.enumerated() {
            try Task.checkCancellation()
            let spoken = spokenList[i]
            if spoken.isEmpty {
                results.append(LineResult(position: ln.position, slotStart: ln.start, slotEnd: ln.end, placedAt: ln.start,
                                          voiceSeconds: 0, speed: 1, delayedBy: 0, overflow: 0, spoken: "", room: 0, skipped: true))
                pending = 0
                continue
            }
            let pushed = pending
            pending = 0
            let next: Double? = i + 1 < ordered.count ? ordered[i + 1].start : nil
            let slotEnd = next.map { max(ln.end, $0 - options.tailSilence) } ?? ln.end
            let start = TimeWarp.time(ln.start, warps)      // mốc trên video xuất (đã cộng các đoạn chậm trước đó)
            var at = slowMode ? start + pushed : max(start, cursor)
            var room = max(0, TimeWarp.time(slotEnd, warps) - at)
            var slow = 1.0
            let segEnd = next ?? ln.end
            if slowMode && segEnd > ln.start {
                let natural = try await AudioTools.seconds(speak(spoken, rate: options.speed))
                if natural > room {
                    let span = segEnd - ln.start
                    // chia đều cho hai phía: giọng nhanh vừa phải, video chậm phần còn lại (có trần)
                    let gentle = room > 0 ? min(options.maxSpeed, (natural / room).squareRoot()) : options.maxSpeed
                    slow = min(options.maxSlow, max(1, 1 + (natural / gentle - room) / span))
                    if slow >= 1.01 {
                        slow = r4(slow)
                        warps.append(Warp(start: ln.start, end: segEnd, factor: slow))
                        room += (slow - 1) * span
                    } else {
                        slow = 1
                    }
                }
            }
            let (audio, factor) = try await synthLine(spoken, room: room)
            let dur = AudioTools.seconds(audio)
            if slowMode && segEnd > ln.start && dur > room + 0.02 {
                // giọng không co đúng như ước tính: giãn thêm video đúng phần còn thiếu
                let span = segEnd - ln.start
                let extended = r4(min(options.maxSlow, slow + (dur - room) / span))
                if extended > slow && extended >= 1.01 {
                    if slow > 1 { warps.removeLast() }
                    warps.append(Warp(start: ln.start, end: segEnd, factor: extended))
                    room += (extended - slow) * span
                    slow = extended
                }
            }
            var lead = 0.0
            var lend = 0.0
            var need = dur - room
            if slowMode && need > 0.02 {
                // vẫn còn đè: mượn khoảng lặng của câu trước (đặt sớm hơn)…
                lead = r3(min(maxBorrow, max(0, at - cursor), need))
                if lead > 0.005 {
                    at -= lead
                    room += lead
                    need -= lead
                } else {
                    lead = 0
                }
                // …rồi mượn chỗ thừa của câu sau (câu sau lùi giọng đúng bấy nhiêu, vẫn nằm trong khung của nó)
                if need > 0.02 && i + 1 < ordered.count && !spokenList[i + 1].isEmpty {
                    let after = ordered[i + 1]
                    let afterNext: Double? = i + 2 < ordered.count ? ordered[i + 2].start : nil
                    let afterEnd = afterNext.map { max(after.end, $0 - options.tailSilence) } ?? after.end
                    let afterVoice = try await AudioTools.seconds(speak(spokenList[i + 1], rate: options.speed))
                    let spare = (afterEnd - after.start) - afterVoice
                    lend = r3(min(maxBorrow, spare, need))
                    if lend > 0.02 {
                        pending = lend
                        room += lend
                    } else {
                        lend = 0
                    }
                }
            }
            let endAt = at + dur
            let off = Int((max(0, at) * sr).rounded())
            if off + audio.count > mix.count {
                mix.append(contentsOf: repeatElement(Float(0), count: off + audio.count - mix.count))
            }
            // chế độ làm chậm video có thể chồng nhau một chút; các chế độ khác nối tiếp
            mix.withUnsafeMutableBufferPointer { m in
                for (k, v) in audio.enumerated() { m[off + k] += v }
            }
            cursor = endAt + options.tailSilence
            let limit = TimeWarp.time(next.map { max(slotEnd, $0) } ?? slotEnd, warps) + lend
            results.append(LineResult(position: ln.position, slotStart: ln.start, slotEnd: ln.end, placedAt: r3(at),
                                      voiceSeconds: r3(dur), speed: r3(factor), delayedBy: r3(at - start - pushed + lead),
                                      overflow: r3(max(0, endAt - limit)), spoken: spoken, room: r3(room), skipped: false,
                                      slow: r3(slow), lead: r3(lead), lend: r3(lend), pushed: r3(pushed)))
            progress(0.7 + 0.25 * Double(i + 1) / Double(max(1, ordered.count)), "Đang ghép câu \(i + 1)/\(ordered.count)…")
        }
        let length = Int((TimeWarp.time(totalSeconds, warps) * sr).rounded())
        if length > mix.count { mix.append(contentsOf: repeatElement(Float(0), count: length - mix.count)) }
        for k in mix.indices {
            if mix[k] > 1 { mix[k] = 1 } else if mix[k] < -1 { mix[k] = -1 }
        }
        progress(1, "Xong")
        return DubTrack(samples: mix, lines: results, warps: warps)
    }

    private func r3(_ x: Double) -> Double { (x * 1000).rounded() / 1000 }
    private func r4(_ x: Double) -> Double { (x * 10000).rounded() / 10000 }
}
