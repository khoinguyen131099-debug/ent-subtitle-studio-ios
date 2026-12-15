// Công cụ âm thanh dùng chung: tách tiếng từ video, đọc/ghi tệp, đổi tần số mẫu.
// Bên trong app, âm thanh là mảng Float đơn kênh 24 kHz (như bản Windows dùng int16 24 kHz).
import Foundation
import AVFoundation

enum AudioError: LocalizedError {
    case message(String)
    var errorDescription: String? {
        switch self {
        case .message(let m): return m
        }
    }
}

enum AudioTools {
    static let sampleRate: Double = 24000

    static var monoFormat: AVAudioFormat {
        AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: sampleRate, channels: 1, interleaved: false)!
    }

    /// Thư mục tạm riêng của app (xóa được bất cứ lúc nào).
    static func tempURL(_ ext: String) -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathExtension(ext)
    }

    /// Thư mục trong "Tệp > Trên iPad > ENT Subtitle Studio".
    static func documentsFolder(_ name: String) -> URL {
        let base = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let url = base.appendingPathComponent(name, isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    static func duration(of url: URL) async throws -> Double {
        let asset = AVURLAsset(url: url)
        let d = try await asset.load(.duration)
        return d.seconds.isFinite ? d.seconds : 0
    }

    static func hasAudio(_ url: URL) async -> Bool {
        let asset = AVURLAsset(url: url)
        let tracks = (try? await asset.loadTracks(withMediaType: .audio)) ?? []
        return !tracks.isEmpty
    }

    /// Tách tiếng (một đoạn hoặc cả tệp) thành .m4a.
    static func exportM4A(from url: URL, start: Double? = nil, length: Double? = nil) async throws -> URL {
        let asset = AVURLAsset(url: url)
        guard let session = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetAppleM4A) else {
            throw AudioError.message("Không tách được tiếng từ tệp này.")
        }
        let out = tempURL("m4a")
        session.outputURL = out
        session.outputFileType = .m4a
        if let s = start, let l = length {
            session.timeRange = CMTimeRange(start: CMTime(seconds: s, preferredTimescale: 600),
                                            duration: CMTime(seconds: l, preferredTimescale: 600))
        }
        try await run(session)
        return out
    }

    /// Chạy một phiên xuất và đợi xong.
    static func run(_ session: AVAssetExportSession) async throws {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            session.exportAsynchronously {
                switch session.status {
                case .completed:
                    cont.resume()
                case .cancelled:
                    cont.resume(throwing: CancellationError())
                default:
                    let reason = session.error?.localizedDescription ?? "không rõ lý do"
                    cont.resume(throwing: AudioError.message("Xuất không thành công: \(reason)"))
                }
            }
        }
    }

    /// Đổi một bộ đệm bất kỳ sang Float đơn kênh 24 kHz.
    static func convert(_ buffer: AVAudioPCMBuffer) -> [Float] {
        if buffer.frameLength == 0 { return [] }
        let target = monoFormat
        guard let converter = AVAudioConverter(from: buffer.format, to: target) else { return [] }
        let ratio = target.sampleRate / buffer.format.sampleRate
        let capacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio + 1024)
        guard let out = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: capacity) else { return [] }
        var fed = false
        var error: NSError?
        _ = converter.convert(to: out, error: &error) { _, status in
            if fed {
                status.pointee = .endOfStream
                return nil
            }
            fed = true
            status.pointee = .haveData
            return buffer
        }
        guard error == nil, let ch = out.floatChannelData else { return [] }
        return Array(UnsafeBufferPointer(start: ch[0], count: Int(out.frameLength)))
    }

    /// Đọc cả tệp âm thanh (mp3, m4a, wav…) thành Float đơn kênh 24 kHz.
    static func decodeFile(_ url: URL) throws -> [Float] {
        let file = try AVAudioFile(forReading: url)
        let format = file.processingFormat
        var samples: [Float] = []
        let chunk: AVAudioFrameCount = 65536
        while file.framePosition < file.length {
            guard let buf = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: chunk) else { break }
            try file.read(into: buf, frameCount: chunk)
            if buf.frameLength == 0 { break }
            samples.append(contentsOf: convert(buf))
        }
        return samples
    }

    /// Đọc dữ liệu âm thanh trong bộ nhớ (ví dụ MP3 tải về) bằng cách ghi ra tệp tạm.
    static func decodeData(_ data: Data, ext: String) throws -> [Float] {
        let url = tempURL(ext)
        try data.write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        return try decodeFile(url)
    }

    /// Tệp WAV PCM 16-bit (Google TTS trả về) -> Float đơn kênh 24 kHz.
    static func decodeWAV(_ data: Data) throws -> [Float] {
        let bytes = [UInt8](data)
        guard bytes.count > 44, String(bytes: bytes[0..<4], encoding: .ascii) == "RIFF" else {
            return try decodeData(data, ext: "wav")
        }
        var pos = 12
        var channels = 1
        var rate = 24000
        var bits = 16
        while pos + 8 <= bytes.count {
            let id = String(bytes: bytes[pos..<pos + 4], encoding: .ascii) ?? ""
            let size = Int(bytes[pos + 4]) | Int(bytes[pos + 5]) << 8 | Int(bytes[pos + 6]) << 16 | Int(bytes[pos + 7]) << 24
            let body = pos + 8
            if id == "fmt " && body + 16 <= bytes.count {
                channels = Int(bytes[body + 2]) | Int(bytes[body + 3]) << 8
                rate = Int(bytes[body + 4]) | Int(bytes[body + 5]) << 8 | Int(bytes[body + 6]) << 16 | Int(bytes[body + 7]) << 24
                bits = Int(bytes[body + 14]) | Int(bytes[body + 15]) << 8
            } else if id == "data" {
                guard bits == 16, channels >= 1 else { return try decodeData(data, ext: "wav") }
                let end = min(bytes.count, body + size)
                var mono: [Float] = []
                mono.reserveCapacity((end - body) / (2 * channels))
                var i = body
                while i + 2 * channels <= end {
                    let v = Int16(bitPattern: UInt16(bytes[i]) | UInt16(bytes[i + 1]) << 8)
                    mono.append(Float(v) / 32768)
                    i += 2 * channels
                }
                if rate == Int(sampleRate) { return mono }
                return resample(mono, from: Double(rate))
            }
            pos = body + size + (size % 2)
        }
        throw AudioError.message("Tệp âm thanh không đọc được.")
    }

    static func resample(_ samples: [Float], from rate: Double) -> [Float] {
        guard let fmt = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: rate, channels: 1, interleaved: false),
              let buf = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: AVAudioFrameCount(max(1, samples.count))),
              let ch = buf.floatChannelData else { return samples }
        samples.withUnsafeBufferPointer { src in
            if let base = src.baseAddress { ch[0].update(from: base, count: samples.count) }
        }
        buf.frameLength = AVAudioFrameCount(samples.count)
        return convert(buf)
    }

    /// Ghi Float đơn kênh 24 kHz thành .m4a (AAC) hoặc .wav theo đuôi tệp.
    static func write(_ samples: [Float], to url: URL) throws {
        try? FileManager.default.removeItem(at: url)
        let settings: [String: Any]
        if url.pathExtension.lowercased() == "wav" {
            settings = [AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: sampleRate, AVNumberOfChannelsKey: 1,
                        AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false]
        } else {
            settings = [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: sampleRate, AVNumberOfChannelsKey: 1,
                        AVEncoderBitRateKey: 96000]
        }
        let file = try AVAudioFile(forWriting: url, settings: settings, commonFormat: .pcmFormatFloat32, interleaved: false)
        let chunk = 65536
        var start = 0
        while start < samples.count {
            let n = min(chunk, samples.count - start)
            guard let buf = AVAudioPCMBuffer(pcmFormat: monoFormat, frameCapacity: AVAudioFrameCount(n)),
                  let ch = buf.floatChannelData else { break }
            samples.withUnsafeBufferPointer { src in
                if let base = src.baseAddress { ch[0].update(from: base + start, count: n) }
            }
            buf.frameLength = AVAudioFrameCount(n)
            try file.write(from: buf)
            start += n
        }
    }

    static func seconds(_ samples: [Float]) -> Double { Double(samples.count) / sampleRate }
}

/// Giữ quyền đọc một tệp người dùng chọn từ ứng dụng Tệp cho tới khi chọn tệp khác.
final class ScopedFile {
    private(set) var url: URL?
    private var scoped = false

    func set(_ new: URL?) {
        if scoped, let old = url { old.stopAccessingSecurityScopedResource() }
        url = new
        scoped = new?.startAccessingSecurityScopedResource() ?? false
    }

    deinit {
        if scoped, let u = url { u.stopAccessingSecurityScopedResource() }
    }
}
