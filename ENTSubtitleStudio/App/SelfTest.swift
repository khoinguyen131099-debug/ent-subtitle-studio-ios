// Tự kiểm tra giọng Piper, chỉ có trong bản Debug và chỉ chạy khi mở app với tham số -selftest
// (máy ảo trên GitHub Actions dùng). Bản cài lên iPad (Release) không có phần này.
#if DEBUG
import Foundation
import AVFoundation
import UIKit
import Compression

enum SelfTest {
    static func runIfRequested() {
        if ProcessInfo.processInfo.arguments.contains("-rendertest") {
            Task.detached { () -> Void in await renderTest() }
            return
        }
        if ProcessInfo.processInfo.arguments.contains("-booklive") {
            Task.detached { () -> Void in await bookLive() }
            return
        }
        if ProcessInfo.processInfo.arguments.contains("-bookresume") {
            Task.detached { () -> Void in await bookResume() }
            return
        }
        if ProcessInfo.processInfo.arguments.contains("-frenchtest") {
            Task { @MainActor in await frenchTest() }
            return
        }
        guard ProcessInfo.processInfo.arguments.contains("-selftest") else { return }
        Task.detached { () -> Void in
            await run()
        }
    }

    private static func log(_ s: String) {
        let line = "SELFTEST " + s + "\n"
        NSLog("%@", line)
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let url = docs.appendingPathComponent("selftest.log")
        if let h = try? FileHandle(forWritingTo: url) {
            h.seekToEndOfFile()
            h.write(Data(line.utf8))
            try? h.close()
        } else {
            try? Data(line.utf8).write(to: url)
        }
    }

    /// Thử bước 3 (nén giọng bằng app) và bước 4 (cắt, lật, làm mờ, logo, âm lượng 300%, độ nén, bộ nén).
    /// Máy ảo chép sẵn test.mp4 (và rot.mp4 quay dọc nếu có), logo.png vào thư mục Tài liệu.
    private static func renderTest() async {
        let docs = AppPaths.documents
        log("RENDER bắt đầu")
        // 1) nén giọng 1,6 lần giữ cao độ
        let sr = AudioTools.sampleRate
        let tone = (0..<Int(sr * 2)).map { Float(0.3 * sin(2 * Double.pi * 220 * Double($0) / sr)) }
        do {
            let t0 = Date()
            let out = try AudioTools.timeStretch(tone, tempo: 1.6)
            let peak = out.reduce(Float(0)) { max($0, abs($1)) }
            log(String(format: "NEN-GIONG vào %.3f giây → ra %.3f giây (mong %.3f), đỉnh %.2f, mất %.2f giây",
                       AudioTools.seconds(tone), AudioTools.seconds(out), 2 / 1.6, peak, Date().timeIntervalSince(t0)))
        } catch {
            log("NEN-GIONG lỗi: \(error.localizedDescription)")
        }
        let video = docs.appendingPathComponent("test.mp4")
        let cues = [Cue(start: 0.5, end: 3.5, text: "Phụ đề thử nghiệm trên hình"), Cue(start: 4, end: 7.5, text: "Câu thứ hai")]
        func run(_ name: String, _ src: URL, _ o: RenderOptions, warps: [Warp] = []) async -> URL? {
            let out = docs.appendingPathComponent(name)
            let t0 = Date()
            do {
                try await VideoRenderer.render(RenderInput(video: src, voice: nil, voiceSpans: [], cues: cues, warps: warps),
                                               options: o, to: out) { _ in }
                let asset = AVURLAsset(url: out)
                let d = try await asset.load(.duration).seconds
                let vt = try await asset.loadTracks(withMediaType: .video).first
                let size = try await vt?.load(.naturalSize) ?? .zero
                let bytes = (try? FileManager.default.attributesOfItem(atPath: out.path)[.size] as? Int) ?? 0
                let rms = await audioRMS(out)
                log(String(format: "%@ ok: %.2f giây, %dx%d, %d KB, âm lượng RMS %.4f, mất %.1f giây", name, d,
                           Int(size.width), Int(size.height), bytes / 1024, rms, Date().timeIntervalSince(t0)))
                return out
            } catch {
                log("\(name) LỖI: \(error.localizedDescription)")
                return nil
            }
        }
        var base = RenderOptions()
        base.origVolume = 1
        base.exportSRT = false
        _ = await run("r1-goc.mp4", video, base)
        var loud = base
        loud.origVolume = 3
        _ = await run("r2-to300.mp4", video, loud)
        var fx = base
        fx.crop = PixelRect(x: 160, y: 60, w: 960, h: 600)
        fx.hflip = true
        fx.blurBoxes = [PixelRect(x: 40, y: 40, w: 300, h: 200)]
        fx.logo = LogoOptions(url: docs.appendingPathComponent("logo.png"), x: 600, y: 20, width: 240, opacity: 0.6)
        fx.crf = 28
        fx.quality = .p720
        fx.codec = .hevc
        if let out = await run("r3-hieu-ung.mp4", video, fx, warps: [Warp(start: 2, end: 4, factor: 1.5)]) {
            await saveFrame(out, at: 1.5, name: "khung-r3.jpg")
        }
        var hq = base
        hq.crf = 18
        _ = await run("r4-crf18.mp4", video, hq)
        var lq = base
        lq.crf = 35
        _ = await run("r5-crf35.mp4", video, lq)
        let rot = docs.appendingPathComponent("rot.mp4")
        if FileManager.default.fileExists(atPath: rot.path) {
            var r = base
            r.blurBoxes = [PixelRect(x: 0, y: 0, w: 200, h: 200)]
            if let out = await run("r6-quay-doc.mp4", rot, r) { await saveFrame(out, at: 1.5, name: "khung-r6.jpg") }
        }
        log("DONE")
    }

    private static func audioRMS(_ url: URL) async -> Double {
        let asset = AVURLAsset(url: url)
        guard let track = try? await asset.loadTracks(withMediaType: .audio).first,
              let reader = try? AVAssetReader(asset: asset) else { return -1 }
        let out = AVAssetReaderTrackOutput(track: track, outputSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM, AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true,
            AVLinearPCMIsNonInterleaved: false, AVLinearPCMIsBigEndianKey: false])
        reader.add(out)
        reader.startReading()
        var sum = 0.0, n = 0
        while let sb = out.copyNextSampleBuffer(), let block = CMSampleBufferGetDataBuffer(sb) {
            let len = CMBlockBufferGetDataLength(block)
            var data = [Float](repeating: 0, count: len / 4)
            _ = data.withUnsafeMutableBytes { CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: len, destination: $0.baseAddress!) }
            for v in data { sum += Double(v * v) }
            n += data.count
        }
        return n > 0 ? (sum / Double(n)).squareRoot() : 0
    }

    private static func saveFrame(_ url: URL, at seconds: Double, name: String) async {
        let gen = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        gen.appliesPreferredTrackTransform = true
        gen.requestedTimeToleranceBefore = .zero
        gen.requestedTimeToleranceAfter = .zero
        if let cg = try? gen.copyCGImage(at: CMTime(seconds: seconds, preferredTimescale: 600), actualTime: nil),
           let data = UIImage(cgImage: cg).jpegData(compressionQuality: 0.7) {
            try? data.write(to: AppPaths.documents.appendingPathComponent(name))
        }
    }

    /// Bước 3: SRT đã là tiếng Việt thì đọc thẳng; Nghe thử một câu; Đọc thử 20 câu từ dòng 2.
    @MainActor private static func stepThreeTest(voice: String) async {
        var srt = ""
        for i in 1...25 {
            srt += "\(i)\n00:00:\(String(format: "%02d", i * 2)),000 --> 00:00:\(String(format: "%02d", i * 2 + 1)),800\nCâu tiếng Việt số \(i) về viêm tai giữa.\n\n"
        }
        let project = ProjectModel()
        do { try project.openSRT(data: Data(srt.utf8), name: "thu-tieng-viet.srt") } catch {
            log("BUOC3 lỗi mở SRT: \(error.localizedDescription)"); return
        }
        let asSource = project.sourceIsVietnamese
        let lines = DubBuilder.lines(from: project.doc.entries, text: { ProjectModel.spoken($0, asSource: asSource) })
        log("BUOC3 tự bật tiếng Việt=\(asSource), câu có chữ đọc=\(lines.filter { !$0.text.isEmpty }.count)/\(lines.count)")
        let settings = VoiceSettings.shared
        settings.kind = .piper
        settings.piperVoice = voice
        let engine = DubEngine()
        engine.preview(text: "Xin chào, đây là giọng đọc thử của Piper.", position: 0, settings: settings)
        for _ in 0..<120 where engine.previewing != nil { try? await Task.sleep(nanoseconds: 250_000_000) }
        engine.sample(lines: lines, from: 2, settings: settings)
        for _ in 0..<480 where engine.sampling { try? await Task.sleep(nanoseconds: 250_000_000) }
        engine.stopPlaying()
        var made: URL? = nil
        engine.start(lines: lines, total: 52, settings: settings, outputName: "thu-ca-ranh") { url, _, _ in made = url }
        try? await Task.sleep(nanoseconds: 300_000_000)
        for _ in 0..<480 where engine.running { try? await Task.sleep(nanoseconds: 250_000_000) }
        log("BUOC3 tạo cả rãnh: " + (made.map { $0.lastPathComponent } ?? "không có tệp"))
        for l in engine.log { log("BUOC3 nhật ký: " + l.text) }
    }

    /// So tốc độ đọc 30 câu: một bản mô hình 4 luồng (cũ) và nhiều bản đọc song song (mới).
    private static func speedTest(_ voice: PiperVoice) async {
        let texts = (1...30).map { "Câu thứ \($0): bệnh nhân viêm tai giữa ứ dịch được đặt ống thông khí, theo dõi sau mổ ba tháng." }
        let info = ProcessInfo.processInfo
        log(String(format: "TOC-DO máy ảo %d nhân, %.1f GB, tự chọn %d bản", info.activeProcessorCount,
                   Double(info.physicalMemory) / 1_073_741_824, PiperSpeech.autoWorkers()))
        for w in [1, 3, 4, 5] {
            PiperSpeech.unloadAll()
            let e = PiperSpeech(voice: voice, speaker: 0, expressive: false, workers: w)
            do {
                _ = try await e.speakMany((1...8).map { "Khởi động \($0)." }, rate: 1) { _ in }   // nạp mô hình, không tính giờ
                log(String(format: "TOC-DO %d bản đã nạp, bộ nhớ app %.0f MB", w, residentMB()))
                let t0 = Date()
                let got = try await e.speakMany(texts.map { $0 + " (\(w))" }, rate: 1) { _ in }
                let secs = got.values.reduce(0.0) { $0 + AudioTools.seconds($1) }
                log(String(format: "TOC-DO %d bản: 30 câu mất %.1f giây (giọng dài %.0f giây)", w, Date().timeIntervalSince(t0), secs))
            } catch { log("TOC-DO \(w) bản lỗi: \(error.localizedDescription)") }
        }
        PiperSpeech.unloadAll()
    }

    /// Rãnh 300 câu như phụ đề thật: tự chọn số bản, đo thời gian, bộ nhớ; chạy lần hai phải dùng lại câu đã lưu.
    private static func longTrackTest(_ voice: PiperVoice) async {
        PiperSpeech.unloadAll()
        let phrases = ["Âm thanh của thầy vẫn tốt", "chúng ta đang được ghi hình lại rồi ạ", "Vì vậy, mời thầy bắt đầu",
                       "lớp chuyên đề về chóng mặt", "Trước hết,", "xin kính chào bác sĩ và các đồng nghiệp",
                       "chúng tôi xin cảm ơn thầy đã nhận lời", "bệnh nhân bị viêm tai giữa ứ dịch kéo dài"]
        var lines: [DubLine] = []
        for i in 0..<300 {
            let start: Double = Double(i) * 2.2
            let text: String = phrases[i % phrases.count] + " số " + String(i + 1)
            lines.append(DubLine(position: i + 1, start: start, end: start + 2.0, text: text))
        }
        let dir = SpeechCache.root.appendingPathComponent(SpeechCache.hash("selftest-long"))
        try? FileManager.default.removeItem(at: dir)
        let cache = SpeechCache(engineKey: "selftest-long")
        var o = DubOptions()
        o.fit = .speedUp
        for round in 1...2 {
            let b = DubBuilder(engine: PiperSpeech(voice: voice, speaker: 0, expressive: false), cache: cache, options: o, rules: TTSRules())
            let t0 = Date()
            var first = ""
            do {
                let track = try await b.build(lines, totalSeconds: 300 * 2.2) { _, text in if first.isEmpty { first = text } }
                log(String(format: "RANH-DAI lần %d: 300 câu mất %.1f giây, rãnh %.0f giây, bộ nhớ app %.0f MB, %@", round,
                           Date().timeIntervalSince(t0), track.duration, residentMB(), first))
            } catch { log("RANH-DAI lần \(round) lỗi: \(error.localizedDescription)") }
        }
    }

    // MARK: - Tab Sách

    /// Tệp ZIP nhỏ (mục đầu lưu thẳng, các mục sau nén deflate) để thử đọc EPUB.
    private static func makeZip(_ files: [(String, String)]) -> Data {
        var out = Data(), central = Data()
        func le16(_ v: Int) -> [UInt8] { [UInt8(v & 0xFF), UInt8((v >> 8) & 0xFF)] }
        func le32(_ v: Int) -> [UInt8] { le16(v & 0xFFFF) + le16((v >> 16) & 0xFFFF) }
        for (k, (name, text)) in files.enumerated() {
            let raw = [UInt8](text.utf8)
            var data = raw
            var method = 0
            if k > 0 {
                let cap = raw.count + 1024
                var dst = [UInt8](repeating: 0, count: cap)
                let n = compression_encode_buffer(&dst, cap, raw, raw.count, nil, COMPRESSION_ZLIB)
                if n > 0 { data = Array(dst.prefix(n)); method = 8 }
            }
            let nameB = [UInt8](name.utf8)
            let offset = out.count
            out.append(contentsOf: le32(0x04034b50) + le16(20) + le16(0) + le16(method) + le16(0) + le16(0) + le32(0)
                       + le32(data.count) + le32(raw.count) + le16(nameB.count) + le16(0))
            out.append(contentsOf: nameB); out.append(contentsOf: data)
            central.append(contentsOf: le32(0x02014b50) + le16(20) + le16(20) + le16(0) + le16(method) + le16(0) + le16(0)
                           + le32(0) + le32(data.count) + le32(raw.count) + le16(nameB.count) + le16(0) + le16(0)
                           + le16(0) + le16(0) + le32(0) + le32(offset))
            central.append(contentsOf: nameB)
        }
        let cdStart = out.count
        out.append(central)
        out.append(contentsOf: le32(0x06054b50) + le16(0) + le16(0) + le16(files.count) + le16(files.count)
                   + le32(central.count) + le32(cdStart) + le16(0))
        return out
    }

    private static func bookTest(voiceName: String) async {
        // 1) chia câu, chia chương từ tệp chữ
        let built = BookText.build([BookPart(title: nil, text: BookLibrary.demoText)])
        log("SACH-TXT \(built.sentences.count) câu, \(built.chapters.count) chương: \(built.chapters.map(\.title).joined(separator: " | "))")
        let long = String(repeating: "Đây là một vế câu khá dài, ", count: 20) + "hết."
        let parts = BookText.splitSentences(long)
        log("SACH-CAU-DAI \(parts.count) đoạn, dài nhất \(parts.map { $0.text.count }.max() ?? 0) ký tự")
        // 2) EPUB
        let chapter1 = "<html><head><title>x</title></head><body><h1>Chương một: Đi học</h1><p>Sáng nay em đi học. Trời rất đẹp!</p><p>Mẹ dặn em đi cẩn thận &amp; về sớm.</p></body></html>"
        let chapter2 = "<html><body><h2>Chương hai</h2><p>Buổi chiều em về nhà&#8230; Em làm bài tập.</p></body></html>"
        let zip = makeZip([
            ("mimetype", "application/epub+zip"),
            ("META-INF/container.xml", "<container><rootfiles><rootfile full-path=\"OEBPS/content.opf\" media-type=\"application/oebps-package+xml\"/></rootfiles></container>"),
            ("OEBPS/content.opf", "<package><metadata><dc:title>Sách thử EPUB</dc:title></metadata><manifest><item id=\"c1\" href=\"Text/c1.xhtml\" media-type=\"application/xhtml+xml\"/><item href=\"Text/c%202.xhtml\" id=\"c2\"/></manifest><spine><itemref idref=\"c1\"/><itemref idref=\"c2\"/></spine></package>"),
            ("OEBPS/Text/c1.xhtml", chapter1),
            ("OEBPS/Text/c 2.xhtml", chapter2),
        ])
        let url = AppPaths.documents.appendingPathComponent("thu.epub")
        do {
            try zip.write(to: url)
            let r = try BookText.read(url)
            let b = BookText.build(r.parts)
            log("SACH-EPUB '\(r.title)' \(b.chapters.count) chương [\(b.chapters.map(\.title).joined(separator: " | "))], \(b.sentences.count) câu: \(b.sentences.map(\.text).joined(separator: " / "))")
        } catch { log("SACH-EPUB lỗi: \(error.localizedDescription)") }
        // 3) cp1258
        let cp = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.windowsVietnamese.rawValue)))
        if let d = "Người em hiền lành".data(using: cp) {
            log("SACH-1258 đọc lại: \(BookText.decodeText(d))")
        }
        // 4) từ lạ
        let words = BookPlayer.unknownWords(["Bệnh nhân chụp MRI và CT, dùng Amoxicillin; người già khỏe."], rules: TTSRules())
        log("SACH-TU-LA \(words.map { "\($0.word)×\($0.count)" }.joined(separator: ", "))")
        // 5) đọc thật: thêm sách mẫu, mở, bấm đọc, chờ sang câu sau
        let ok: Bool = await MainActor.run { () -> Bool in
            BookSettings.shared.voice = voiceName
            do {
                let m = try BookLibrary.shared.add(title: "Sách thử", built: built)
                Task { @MainActor in
                    await BookPlayer.shared.open(m)
                    BookPlayer.shared.play()
                }
                return true
            } catch { return false }
        }
        guard ok else { log("SACH-DOC lỗi: không thêm được sách"); return }
        let t0 = Date()
        var firstAudio = -1.0
        for _ in 0..<120 {
            try? await Task.sleep(nanoseconds: 500_000_000)
            let st: (Int, Bool, Double, String?) = await MainActor.run {
                let p = BookPlayer.shared
                return (p.current, p.playing, p.bufferedSeconds, p.errorText)
            }
            if let e = st.3 { log("SACH-DOC lỗi: \(e)"); break }
            if firstAudio < 0 && st.2 > 0 { firstAudio = Date().timeIntervalSince(t0) }
            if st.0 >= 2 {
                log(String(format: "SACH-DOC ok: câu đầu sẵn sau %.1f giây, đã sang câu %d sau %.1f giây, đọc trước %.0f giây, bộ nhớ %.0f MB",
                           firstAudio, st.0 + 1, Date().timeIntervalSince(t0), st.2, residentMB()))
                break
            }
        }
        // 6) tua lùi, tua tới 5 giây
        func where_() async -> String {
            await MainActor.run { String(format: "câu %d +%.1fs", BookPlayer.shared.current + 1, BookPlayer.shared.positionInSentence()) }
        }
        try? await Task.sleep(nanoseconds: 1_500_000_000)
        let before = await where_()
        await MainActor.run { BookPlayer.shared.skip(seconds: -5) }
        try? await Task.sleep(nanoseconds: 400_000_000)
        let back = await where_()
        await MainActor.run { BookPlayer.shared.skip(seconds: 5) }
        try? await Task.sleep(nanoseconds: 400_000_000)
        let fwd = await where_()
        let still: Bool = await MainActor.run { BookPlayer.shared.playing }
        log("SACH-TUA trước: \(before) → lùi 5 giây: \(back) → tới 5 giây: \(fwd), vẫn đang đọc: \(still)")
        let fin: (Int, Int) = await MainActor.run {
            let p = BookPlayer.shared
            p.pause()
            let pos = BookLibrary.shared.books.first?.position ?? -1
            p.close()
            p.releaseVoice()
            return (p.errors, pos)
        }
        log("SACH-DOC kết thúc: lỗi đọc \(fin.0) câu, vị trí đã lưu \(fin.1)")
    }

    // MARK: - Tắt hẳn app rồi mở lại: mỗi cuốn sách giữ chỗ đang nghe

    private static func bookState(_ title: String) async -> String {
        await MainActor.run {
            let p = BookPlayer.shared
            let live = String(format: "đang nghe câu %d +%.1fs", p.current + 1, p.positionInSentence())
            guard let m = BookLibrary.shared.books.first(where: { $0.title == title }) else { return "\(title): không thấy" }
            return String(format: "%@: %@, đã lưu xuống máy câu %d +%.1fs", title, live, m.position + 1, m.offset ?? 0)
        }
    }

    private static func listen(_ m: BookMeta, until sentence: Int) async -> Bool {
        await MainActor.run {
            Task { @MainActor in
                await BookPlayer.shared.open(m)
                BookPlayer.shared.play()
            }
        }
        for _ in 0..<160 {
            try? await Task.sleep(nanoseconds: 500_000_000)
            let st: (Int, String?) = await MainActor.run { (BookPlayer.shared.current, BookPlayer.shared.errorText) }
            if let e = st.1 { log("SACH-LUU lỗi: \(e)"); return false }
            if st.0 >= sentence { break }
        }
        try? await Task.sleep(nanoseconds: 2_600_000_000)
        return true
    }

    /// Lần chạy 1: nghe sách A tới câu 4, chuyển sang sách B nghe tới câu 2, rồi cứ để đọc cho tới khi bị tắt hẳn.
    private static func bookLive() async {
        log("SACH-LUU-1 bắt đầu")
        let built = BookText.build([BookPart(title: nil, text: BookLibrary.demoText)])
        let books: (BookMeta, BookMeta)? = await MainActor.run {
            guard let a = try? BookLibrary.shared.add(title: "Sách A", built: built),
                  let b = try? BookLibrary.shared.add(title: "Sách B", built: built) else { return nil }
            return (a, b)
        }
        guard let pair = books else { log("SACH-LUU-1 lỗi: không thêm được sách"); return }
        let (a, b) = pair
        guard await listen(a, until: 3) else { return }
        log("SACH-LUU-1 " + (await bookState("Sách A")))
        guard await listen(b, until: 1) else { return }
        log("SACH-LUU-1 " + (await bookState("Sách B")))
        let a2 = await bookState("Sách A")
        log("SACH-LUU-1 sau khi chuyển sách, " + a2)
        log("SACH-LUU-1 xong, vẫn đang đọc sách B, chờ tắt hẳn app")
    }

    /// Lần chạy 2 (mở lại sau khi bị tắt hẳn): app phải tự mở lại sách B đúng chỗ, sách A giữ chỗ riêng.
    private static func bookResume() async {
        log("SACH-LUU-2 bắt đầu")
        var opened = ""
        for _ in 0..<30 {
            try? await Task.sleep(nanoseconds: 500_000_000)
            opened = await MainActor.run { BookPlayer.shared.book?.title ?? "" }
            if !opened.isEmpty { break }
        }
        let saved: String = await MainActor.run {
            BookLibrary.shared.books.filter { $0.title == "Sách A" || $0.title == "Sách B" }
                .map { String(format: "%@ câu %d +%.1fs", $0.title, $0.position + 1, $0.offset ?? 0) }
                .joined(separator: "; ")
        }
        log("SACH-LUU-2 đọc lại từ máy: \(saved)")
        let cur: Int = await MainActor.run { BookPlayer.shared.current }
        log("SACH-LUU-2 app tự mở lại sách: \(opened.isEmpty ? "không" : opened), ở câu \(cur + 1), chưa tự đọc")
        await MainActor.run { BookPlayer.shared.play() }
        var started = false
        for _ in 0..<80 {
            try? await Task.sleep(nanoseconds: 250_000_000)
            started = await MainActor.run { BookPlayer.shared.playing && BookPlayer.shared.bufferedSeconds > 0 }
            if started { break }
        }
        try? await Task.sleep(nanoseconds: 300_000_000)
        let pos: String = await MainActor.run {
            String(format: "câu %d +%.1fs", BookPlayer.shared.current + 1, BookPlayer.shared.positionInSentence())
        }
        log("SACH-LUU-2 bấm đọc: bắt đầu ở \(pos) (\(started ? "có tiếng" : "chưa có tiếng"))")
        await MainActor.run { BookPlayer.shared.pause() }
        log("SACH-LUU-2 xong")
    }

    private static func residentMB() -> Double {
        var info = mach_task_basic_info()
        var count = mach_msg_type_number_t(MemoryLayout<mach_task_basic_info>.size / MemoryLayout<natural_t>.size)
        let kr = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(MACH_TASK_BASIC_INFO), $0, &count) }
        }
        return kr == KERN_SUCCESS ? Double(info.resident_size) / 1_048_576 : -1
    }

    /// Mục 8. Tiếng Pháp: trang học chạy trong app, nội dung, lưu tiến độ, bản thu, giọng Piper tiếng Pháp.
    @MainActor private static func frenchTest() async {
        log("PHAP bắt đầu")
        let web = FrenchWeb.shared
        for _ in 0..<60 where !web.loaded { try? await Task.sleep(nanoseconds: 500_000_000) }
        log("PHAP trang đã mở: \(web.loaded)")
        try? await Task.sleep(nanoseconds: 4_000_000_000)
        let js = """
        (async () => {
          const out = [];
          for (const f of ['vocab','verbs','grammar','exercises','lessons']) {
            try { const r = await fetch('content/a1/' + f + '.json'); const j = await r.json();
              const n = Array.isArray(j) ? j.length : (j.items || j.lessons || j.topics || Object.keys(j)).length;
              out.push(f + '=' + n); } catch (e) { out.push(f + '=LỖI ' + e.message); }
          }
          try { const db = await new Promise((ok, no) => { const q = indexedDB.open('french-a1-user'); q.onsuccess = () => ok(q.result); q.onerror = () => no(q.error); });
            out.push('db=' + Array.from(db.objectStoreNames).join(',')); db.close(); } catch (e) { out.push('db=LỖI ' + e.message); }
          try { const r = await fetch('audio/' + (await (await fetch('content/a1/lessons.json')).text()).match(/a1\\/[\\w\\/-]+\\.mp3/)[0], { headers: { Range: 'bytes=0-99' } });
            out.push('audio=' + r.status + ' ' + (r.headers.get('Content-Range') || '')); } catch (e) { out.push('audio=LỖI ' + e.message); }
          out.push('voices=' + speechSynthesis.getVoices().filter(v => /^fr/i.test(v.lang)).map(v => v.name).join('|'));
          out.push('view=' + (document.getElementById('view')?.innerText || '').slice(0, 80).replace(/\\s+/g, ' '));
          return out.join('; ');
        })()
        """
        // evaluateJavaScript không chờ Promise: gắn kết quả vào window rồi đọc lại.
        _ = await web.evaluate("window.__frTest = 'đang chạy'; (\(js)).then(r => window.__frTest = r, e => window.__frTest = 'LỖI ' + e); 0")
        var result = ""
        for _ in 0..<40 {
            try? await Task.sleep(nanoseconds: 500_000_000)
            result = (await web.evaluate("window.__frTest") as? String) ?? ""
            if result != "đang chạy" { break }
        }
        log("PHAP trang: " + result)
        let speech = FrenchSpeech.shared
        log("PHAP Piper hỗ trợ: \(speech.supported), đã có giọng: \(speech.installed)")
        if speech.supported && !speech.installed {
            speech.download()
            for _ in 0..<600 where speech.downloading { try? await Task.sleep(nanoseconds: 500_000_000) }
            log("PHAP tải giọng: \(speech.installed ? "ok" : "lỗi " + (speech.errorText ?? ""))")
        }
        if speech.installed {
            try? await Task.sleep(nanoseconds: 6_000_000_000)
            let v = (await web.evaluate("speechSynthesis.getVoices().map(v => v.name).join('|')") as? String) ?? ""
            log("PHAP giọng trong trang: " + v)
            _ = await web.evaluate("(() => { const u = new SpeechSynthesisUtterance('Je m\\'appelle Nguyên. J\\'habite à Hanoï.'); u.lang = 'fr-FR'; u.voice = speechSynthesis.getVoices().find(v => v.name.startsWith('Piper')); speechSynthesis.speak(u); return 1 })()")
            try? await Task.sleep(nanoseconds: 8_000_000_000)
            log("PHAP đã đọc thử: \(speech.lastSpokenSamples) mẫu")
        }
        // Bài tự luyện từng Leçon: nội dung, cách chấm, nút trong trang tổng quan Leçon.
        let tl = TuLuyen.items
        let missing = FrenchCatalog.lessons.filter { tl[$0.id] == nil }.map(\.id)
        log("PHAP tu-luyen: \(tl.count) Leçon, \(TuLuyen.total) câu, thiếu: \(missing.isEmpty ? "không" : missing.joined(separator: ","))")
        let cases: [(String, [String], String)] = [
            ("je m’appelle nguyên.", ["Je m'appelle Nguyên"], "1"),
            ("Je m'appelle Nguyen", ["Je m'appelle Nguyên"], "0.5"),
            ("allemande", ["allemande"], "1"),
            ("ecrivons", ["écrivons"], "0.5"),
            ("Qui est ce ? C'est Pierre il est professeur", ["Qui est-ce ? C'est Pierre, il est professeur"], "0.5"),
            ("soixante dix", ["soixante-dix"], "0.5"),
            ("Il faut des oeufs et du lait", ["Il faut des œufs et du lait"], "1"),
            ("prenent", ["prennent"], "0"),
        ]
        var bad = 0
        for (input, ans, want) in cases {
            let got: String
            switch TuLuyen.grade(input, ans) { case .right: got = "1"; case .nearly: got = "0.5"; case .wrong: got = "0" }
            if got != want { bad += 1; log("PHAP chấm SAI: '\(input)' được \(got), mong \(want)") }
        }
        log("PHAP chấm thử: \(cases.count - bad)/\(cases.count) đúng")
        web.go("#/lessons/a1.lesson.1")
        try? await Task.sleep(nanoseconds: 3_000_000_000)
        let btn = (await web.evaluate("(document.getElementById('ent-tl')||{}).innerText||'không có'") as? String) ?? "?"
        log("PHAP nút tự luyện trong Leçon 1: " + btn.replacingOccurrences(of: "\n", with: " | "))
        // Taxi 2!: gói a2 riêng (thư mục Taxi2), danh sách Leçon chia hai quyển, trang Leçon, audio sách.
        let js2 = """
        (async () => {
          const out = [];
          try { const m = await (await fetch('content/manifest.json')).json(); out.push('manifest=' + m.contentVersion + ' ' + m.packs.length + ' gói'); } catch (e) { out.push('manifest=LỖI ' + e.message); }
          for (const f of ['vocab','verbs','grammar','exercises','lessons']) {
            try { const j = await (await fetch('content/a2/' + f + '.json')).json();
              out.push('a2.' + f + '=' + (Array.isArray(j) ? j.length : (j.items || j.lessons || []).length)); } catch (e) { out.push('a2.' + f + '=LỖI ' + e.message); }
          }
          try { const t = await (await fetch('content/a2/lessons.json')).text(); const a = t.match(/a2\\/[\\w\\/-]+\\.mp3/g) || [];
            const r = await fetch('audio/' + a[0], { headers: { Range: 'bytes=0-99' } });
            out.push('a2.audio=' + a.length + ' tệp, thử ' + a[0] + ' ' + r.status); } catch (e) { out.push('a2.audio=LỖI ' + e.message); }
          return out.join('; ');
        })()
        """
        _ = await web.evaluate("window.__frTest = 'đang chạy'; (\(js2)).then(r => window.__frTest = r, e => window.__frTest = 'LỖI ' + e); 0")
        for _ in 0..<40 {
            try? await Task.sleep(nanoseconds: 500_000_000)
            result = (await web.evaluate("window.__frTest") as? String) ?? ""
            if result != "đang chạy" { break }
        }
        log("PHAP taxi2: " + result)
        web.go("#/lessons")
        try? await Task.sleep(nanoseconds: 4_000_000_000)
        let books = (await web.evaluate("Array.from(document.querySelectorAll('.ent-book')).map(b => b.innerText.replace(/\\s+/g, ' ')).join(' / ') || 'không có'") as? String) ?? "?"
        log("PHAP danh sách Leçon: " + books)
        web.go("#/lessons/a2.lesson.1")
        try? await Task.sleep(nanoseconds: 4_000_000_000)
        let a2 = (await web.evaluate("(document.getElementById('view')?.innerText || '').slice(0, 160).replace(/\\s+/g, ' ')") as? String) ?? "?"
        log("PHAP trang a2.lesson.1: " + a2)
        let shelf = FrenchCatalog.lessons.reduce(into: [Int: Int]()) { $0[$1.book, default: 0] += 1 }
        log("PHAP trang đầu: Taxi 1! \(shelf[1] ?? 0) Leçon, Taxi 2! \(shelf[2] ?? 0) Leçon; tự luyện Taxi 2!: \(FrenchCatalog.lessons.filter { $0.book == 2 && tl[$0.id] != nil }.count)")
        for line in FrenchExtras.selfTest() { log(line) }
        log("PHAP DONE")
    }

    private static func run() async {
        log("bắt đầu; PiperSupport.available=\(PiperSupport.available)")
        guard let v = PiperCatalog.voices.first else { log("DONE lỗi: không có giọng"); return }
        do {
            let t0 = Date()
            let names = try await PiperCatalog.download(v)
            log("tải và nhập xong \(names) sau \(Int(Date().timeIntervalSince(t0))) giây")
            guard let voice = PiperVoiceStore.list().first(where: { $0.name == v.id }) else {
                log("DONE lỗi: không thấy giọng sau khi nhập"); return
            }
            let engine = PiperSpeech(voice: voice, speaker: 0, expressive: false)
            let t1 = Date()
            let samples = try await engine.speak("Xin chào, đây là giọng Ban Mai đọc thử trên iPad.", rate: 1.0)
            let peak = samples.reduce(Float(0)) { (m: Float, x: Float) -> Float in max(m, abs(x)) }
            log("đọc xong \(samples.count) mẫu, đỉnh \(peak), mất \(String(format: "%.1f", Date().timeIntervalSince(t1))) giây")
            log(samples.count > 10000 && peak > 0.01 ? "GIONG ok" : "GIONG lỗi: âm thanh rỗng")
            log("NHAN-DANG " + LocalASR.languages.map { "\($0.0)=\(LocalASR.exists($0.0) ? "có" : "không")" }.joined(separator: " "))
            await bookTest(voiceName: voice.name)
            await speedTest(voice)
            await stepThreeTest(voice: v.id)
            await longTrackTest(voice)
            let docs = AppPaths.documents
            for (name, rate) in [("aac-96k", 96000), ("aac-64k", 64000)] {
                let url = docs.appendingPathComponent(name + ".m4a")
                do {
                    try AudioTools.write(samples, to: url, settings: [AVFormatIDKey: kAudioFormatMPEG4AAC,
                        AVSampleRateKey: AudioTools.sampleRate, AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: rate])
                    log("GHI \(name) ok")
                } catch { log("GHI \(name) lỗi: \(error.localizedDescription)") }
            }
            do {
                let url = docs.appendingPathComponent("rank.m4a")
                try AudioTools.write(samples, to: url)
                let back = try AudioTools.decodeFile(url)
                log(String(format: "GHI m4a ok, đọc lại %.2f giây (gốc %.2f)", AudioTools.seconds(back), AudioTools.seconds(samples)))
            } catch { log("GHI m4a lỗi: \(error.localizedDescription)") }
            log(samples.count > 10000 && peak > 0.01 ? "DONE ok" : "DONE lỗi: âm thanh rỗng")
        } catch {
            log("DONE lỗi: \(error.localizedDescription)")
        }
    }
}
#endif
