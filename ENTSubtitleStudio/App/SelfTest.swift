// Tự kiểm tra giọng Piper, chỉ có trong bản Debug và chỉ chạy khi mở app với tham số -selftest
// (máy ảo trên GitHub Actions dùng). Bản cài lên iPad (Release) không có phần này.
#if DEBUG
import Foundation

enum SelfTest {
    static func runIfRequested() {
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
            log(samples.count > 10000 && peak > 0.01 ? "DONE ok" : "DONE lỗi: âm thanh rỗng")
        } catch {
            log("DONE lỗi: \(error.localizedDescription)")
        }
    }
}
#endif
