// Tự kiểm tra giọng Piper, chỉ có trong bản Debug và chỉ chạy khi mở app với tham số -selftest
// (máy ảo trên GitHub Actions dùng). Bản cài lên iPad (Release) không có phần này.
#if DEBUG
import Foundation
import AVFoundation
import UIKit

enum SelfTest {
    static func runIfRequested() {
        if ProcessInfo.processInfo.arguments.contains("-rendertest") {
            Task.detached { () -> Void in await renderTest() }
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
        let lines = (0..<300).map { i in
            DubLine(position: i + 1, start: Double(i) * 2.2, end: Double(i) * 2.2 + 2.0, text: phrases[i % phrases.count] + " số \(i + 1)")
        }
        let cache = SpeechCache(engineKey: "selftest-long")
        for f in (try? FileManager.default.contentsOfDirectory(atPath: SpeechCache.root.appendingPathComponent(SpeechCache.hash("selftest-long")).path)) ?? [] {
            try? FileManager.default.removeItem(at: SpeechCache.root.appendingPathComponent(SpeechCache.hash("selftest-long")).appendingPathComponent(f))
        }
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

    private static func residentMB() -> Double {
        var info = mach_task_basic_info()
        var count = mach_msg_type_number_t(MemoryLayout<mach_task_basic_info>.size / MemoryLayout<natural_t>.size)
        let kr = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(MACH_TASK_BASIC_INFO), $0, &count) }
        }
        return kr == KERN_SUCCESS ? Double(info.resident_size) / 1_048_576 : -1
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
