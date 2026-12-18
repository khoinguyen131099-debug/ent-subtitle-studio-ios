// Xuất video (viết lại theo media/render.py, dùng AVFoundation thay ffmpeg):
// video gốc + âm gốc (vặn nhỏ, có thể giảm thêm khi có giọng) + giọng đọc + nhạc nền, in phụ đề lên hình,
// cắt khung, lật hình, làm mờ vùng, chèn logo, chọn bộ nén và độ nén như bản Windows.
import Foundation
import AVFoundation
import CoreImage
import UIKit
import Photos

enum SubPosition: String, CaseIterable, Identifiable {
    case bottom, middle, top
    var id: String { rawValue }
    var title: String {
        switch self {
        case .bottom: return "Dưới"
        case .middle: return "Giữa"
        case .top: return "Trên"
        }
    }
}

enum RenderQuality: String, CaseIterable, Identifiable {
    case original, p1080, p720
    var id: String { rawValue }
    var title: String {
        switch self {
        case .original: return "Giữ cỡ gốc"
        case .p1080: return "1080p"
        case .p720: return "720p"
        }
    }

    /// Cỡ khung xuất: như bản Windows, cạnh ngắn đưa về 720 hoặc 1080 (giữ tỉ lệ), số chẵn.
    func outputSize(for size: CGSize) -> CGSize {
        func even(_ x: CGFloat) -> CGFloat { max(2, (x / 2).rounded(.down) * 2) }
        let short: CGFloat
        switch self {
        case .original: return CGSize(width: even(size.width), height: even(size.height))
        case .p1080: short = 1080
        case .p720: short = 720
        }
        let scale = short / max(1, min(size.width, size.height))
        return CGSize(width: even(size.width * scale), height: even(size.height * scale))
    }
}

/// Bộ nén video. H.264 mở được ở mọi nơi; HEVC (H.265) cho tệp nhỏ hơn cùng độ nét.
enum VideoCodec: String, CaseIterable, Identifiable {
    case h264, hevc
    var id: String { rawValue }
    var title: String {
        switch self {
        case .h264: return "H.264 (mở được ở mọi nơi)"
        case .hevc: return "HEVC (tệp nhỏ hơn)"
        }
    }
}

/// Vùng hình chữ nhật tính bằng điểm ảnh, gốc ở góc trên trái của video (như bản Windows).
struct PixelRect: Hashable {
    var x: Int
    var y: Int
    var w: Int
    var h: Int

    /// Đọc "x,y,rộng,cao; x,y,rộng,cao" như ô nhập của bản Windows. Trả nil kèm lời báo nếu sai.
    static func parseList(_ text: String) -> Result<[PixelRect], AudioError> {
        var out: [PixelRect] = []
        for part in text.split(separator: ";") {
            let trimmed = part.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty { continue }
            let nums = trimmed.split(separator: ",").map { Int($0.trimmingCharacters(in: .whitespaces)) }
            guard nums.count == 4, nums.allSatisfy({ $0 != nil }) else {
                return .failure(.message("Vùng \"\(trimmed)\" phải có dạng x,y,rộng,cao (số nguyên)."))
            }
            let v = nums.map { $0! }
            guard v.allSatisfy({ $0 >= 0 }), v[2] > 0, v[3] > 0 else {
                return .failure(.message("Vùng \"\(trimmed)\": không được số âm, rộng và cao phải lớn hơn 0."))
            }
            out.append(PixelRect(x: v[0], y: v[1], w: v[2], h: v[3]))
        }
        return .success(out)
    }

    /// Đổi sang tọa độ CoreImage (gốc ở góc dưới trái) trong khung cao `height`.
    func ciRect(height: CGFloat) -> CGRect {
        CGRect(x: CGFloat(x), y: height - CGFloat(y) - CGFloat(h), width: CGFloat(w), height: CGFloat(h))
    }
}

/// Logo chèn lên hình (như Logo trong render.py): vị trí tính từ góc trên trái, rộng 0 = giữ cỡ ảnh.
struct LogoOptions {
    var url: URL
    var x: Double = 20
    var y: Double = 20
    var width: Double = 0
    var opacity: Double = 1
}

/// Kiểu chữ phụ đề; số đo theo khung 288 điểm chiều cao như ASS của bản Windows.
struct SubStyle {
    var size: Double = 22
    var color: UIColor = .white
    var outlineColor: UIColor = .black
    var outline: Double = 2
    var box = false
    var boxColor: UIColor = .black
    var marginV: Double = 30
    var position: SubPosition = .bottom
}

struct RenderOptions {
    var origVolume: Double = 0.15     // 0…4 (400%) như bản Windows
    var voiceVolume: Double = 1
    var ducking = false
    var duckingLevel: Double = 0.5
    var music: URL? = nil
    var musicVolume: Double = 1
    var burnSubs = true
    var style = SubStyle()
    var exportSRT = true
    var quality: RenderQuality = .original
    var codec: VideoCodec = .h264
    var crf: Int = 23                 // độ nén 0–51 như bản Windows: nhỏ = nét hơn, tệp to hơn
    var logo: LogoOptions? = nil
    var blurBoxes: [PixelRect] = []
    var crop: PixelRect? = nil
    var hflip = false
}

struct RenderInput {
    let video: URL
    let voice: URL?
    let voiceSpans: [(Double, Double)]
    let cues: [Cue]
    /// Đoạn video cần làm chậm (giây trên video gốc), từ bước 3 chế độ làm chậm video.
    var warps: [Warp] = []
}

enum VideoRenderer {
    static func t(_ s: Double) -> CMTime { CMTime(seconds: max(0, s), preferredTimescale: 600) }
    /// Mốc chính xác hơn cho các đoạn làm chậm (nhiều đoạn cộng dồn không bị lệch).
    static func fine(_ s: Double) -> CMTime { CMTime(seconds: max(0, s), preferredTimescale: 48000) }

    /// Tốc độ bit ước theo độ nén (CRF) của bản Windows: mỗi 6 nấc CRF là gấp đôi hoặc giảm nửa.
    static func bitrate(width: CGFloat, height: CGFloat, fps: Double, crf: Int, codec: VideoCodec) -> Int {
        let bpp = 0.1 * pow(2, Double(23 - min(51, max(0, crf))) / 6)
        var rate = Double(width * height) * max(10, min(120, fps)) * bpp
        if codec == .hevc { rate *= 0.6 }
        return Int(min(100_000_000, max(300_000, rate)))
    }

    /// Dựng và xuất. `progress` nhận 0…1 theo phần video đã ghi.
    static func render(_ input: RenderInput, options: RenderOptions, to output: URL,
                       progress: @escaping (Double) -> Void) async throws {
        let asset = AVURLAsset(url: input.video)
        let duration = try await asset.load(.duration)
        guard duration.seconds.isFinite, duration.seconds > 0.1 else {
            throw AudioError.message("Không đọc được thời lượng video.")
        }
        guard let srcVideo = try await asset.loadTracks(withMediaType: .video).first else {
            throw AudioError.message("Tệp này không có hình. Bước 4 cần một tệp video.")
        }
        let whole = CMTimeRange(start: .zero, duration: duration)
        let comp = AVMutableComposition()
        guard let videoTrack = comp.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) else {
            throw AudioError.message("Không tạo được rãnh hình.")
        }
        try videoTrack.insertTimeRange(whole, of: srcVideo, at: .zero)
        let transform = try await srcVideo.load(.preferredTransform)
        videoTrack.preferredTransform = transform
        let natural = try await srcVideo.load(.naturalSize)
        let fps = Double(try await srcVideo.load(.nominalFrameRate))
        let shown = natural.applying(transform)
        let frame = CGSize(width: abs(shown.width).rounded(), height: abs(shown.height).rounded())

        // Âm lượng trên 100%: hạ cả ba nguồn theo cùng tỉ lệ để trộn, rồi khuếch đại lại sau khi trộn.
        let gain = max(1, options.origVolume, options.voiceVolume, options.music != nil ? options.musicVolume : 0)
        var params: [AVMutableAudioMixInputParameters] = []

        // Âm gốc (chưa gắn âm lượng: làm chậm video trước đã).
        var origTrack: AVMutableCompositionTrack? = nil
        if let srcAudio = try await asset.loadTracks(withMediaType: .audio).first,
           let track = comp.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) {
            try track.insertTimeRange(whole, of: srcAudio, at: .zero)
            origTrack = track
        }

        // Làm chậm các đoạn video cho câu dài (cả hình và âm gốc; âm gốc giữ nguyên cao độ khi xuất).
        // Làm từ đoạn cuối về đầu để mốc các đoạn phía trước không bị dời.
        let srcSeconds = duration.seconds
        for w in input.warps.sorted(by: { $0.start > $1.start }) {
            let a = min(max(0, w.start), srcSeconds), b = min(w.end, srcSeconds)
            guard b - a > 0.02, w.factor > 1.001 else { continue }
            let range = CMTimeRange(start: fine(a), end: fine(b))
            let target = fine((b - a) * w.factor)
            videoTrack.scaleTimeRange(range, toDuration: target)
            origTrack?.scaleTimeRange(range, toDuration: target)
        }
        let total = input.warps.isEmpty ? duration : videoTrack.timeRange.duration

        if let track = origTrack {
            let p = AVMutableAudioMixInputParameters(track: track)
            let base = Float(options.origVolume / gain)
            p.setVolume(base, at: .zero)
            if options.ducking, input.voice != nil {
                applyDucking(p, spans: input.voiceSpans, base: base, low: base * Float(options.duckingLevel),
                             end: total.seconds)
            }
            params.append(p)
        }

        // Giọng đọc.
        if let voiceURL = input.voice {
            let voiceAsset = AVURLAsset(url: voiceURL)
            if let src = try await voiceAsset.loadTracks(withMediaType: .audio).first,
               let track = comp.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) {
                let vd = try await voiceAsset.load(.duration)
                let length = CMTimeMinimum(vd, total)
                try track.insertTimeRange(CMTimeRange(start: .zero, duration: length), of: src, at: .zero)
                let p = AVMutableAudioMixInputParameters(track: track)
                p.setVolume(Float(options.voiceVolume / gain), at: .zero)
                params.append(p)
            }
        }

        // Nhạc nền: lặp lại cho đủ dài, cắt ở cuối video.
        if let musicURL = options.music {
            let musicAsset = AVURLAsset(url: musicURL)
            if let src = try await musicAsset.loadTracks(withMediaType: .audio).first,
               let track = comp.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) {
                let md = try await musicAsset.load(.duration)
                if md.seconds > 0.5 {
                    var at = CMTime.zero
                    while at < total {
                        let left = total - at
                        let piece = CMTimeMinimum(md, left)
                        try track.insertTimeRange(CMTimeRange(start: .zero, duration: piece), of: src, at: at)
                        at = at + piece
                    }
                    let p = AVMutableAudioMixInputParameters(track: track)
                    p.setVolume(Float(options.musicVolume / gain), at: .zero)
                    params.append(p)
                }
            }
        }

        // ---- Hình: theo đúng thứ tự của bản Windows: cắt khung → lật → làm mờ → phụ đề → logo → đổi cỡ.
        let cropRect: CGRect?
        if let c = options.crop {
            let r = c.ciRect(height: frame.height).intersection(CGRect(origin: .zero, size: frame)).integral
            guard r.width >= 16 && r.height >= 16 else {
                throw AudioError.message("Vùng cắt khung nằm ngoài video (video cỡ \(Int(frame.width))×\(Int(frame.height))).")
            }
            cropRect = r
        } else {
            cropRect = nil
        }
        let work = cropRect?.size ?? frame                      // khung sau khi cắt
        let outSize = options.quality.outputSize(for: work)
        let blurRects: [(CGRect, Double)] = options.blurBoxes.compactMap { b in
            let r = b.ciRect(height: work.height).intersection(CGRect(origin: .zero, size: work))
            guard r.width >= 2, r.height >= 2 else { return nil }
            let radius = min(20, Double(min(b.w, b.h)) / 2 - 1)
            return (r, max(3, radius))
        }
        let logoImage = try options.logo.map { try logoOverlay($0, frameHeight: work.height) }
        // Video quay dọc: nếu khung nguồn chưa được xoay theo hướng quay thì tự xoay.
        let rotate = abs(transform.b) > 0.5 && abs(natural.width - natural.height) > 1
        let flipY = CGAffineTransform(scaleX: 1, y: -1)
        let ciTransform = flipY.concatenating(transform).concatenating(flipY)   // hướng quay đổi sang trục CoreImage
        let painter = options.burnSubs && !input.cues.isEmpty
            ? SubtitlePainter(cues: TimeWarp.cues(input.cues, input.warps), style: options.style) : nil
        let hflip = options.hflip
        let scaleX = outSize.width / work.width, scaleY = outSize.height / work.height
        let outRect = CGRect(origin: .zero, size: outSize)
        let context = CIContext(options: [.cacheIntermediates: false])
        let videoComposition = AVMutableVideoComposition(asset: comp) { request in
            var img = request.sourceImage
            if rotate && abs(img.extent.width - natural.width) < 1 && abs(img.extent.height - natural.height) < 1 {
                img = img.transformed(by: ciTransform)
            }
            img = img.transformed(by: CGAffineTransform(translationX: -img.extent.minX, y: -img.extent.minY))
            if let r = cropRect {
                img = img.cropped(to: r).transformed(by: CGAffineTransform(translationX: -r.minX, y: -r.minY))
            }
            if hflip {
                img = img.transformed(by: CGAffineTransform(a: -1, b: 0, c: 0, d: 1, tx: work.width, ty: 0))
            }
            for (r, sigma) in blurRects {
                let blurred = img.clampedToExtent().applyingGaussianBlur(sigma: sigma).cropped(to: r)
                img = blurred.composited(over: img)
            }
            if let painter, let overlay = painter.image(at: request.compositionTime.seconds, frame: work) {
                img = overlay.composited(over: img)
            }
            if let logoImage { img = logoImage.composited(over: img) }
            if abs(scaleX - 1) > 0.0001 || abs(scaleY - 1) > 0.0001 {
                img = img.transformed(by: CGAffineTransform(scaleX: scaleX, y: scaleY))
            }
            img = img.cropped(to: outRect)
            request.finish(with: img, context: context)
        }
        videoComposition.renderSize = outSize

        try Task.checkCancellation()
        try? FileManager.default.removeItem(at: output)
        let reader = try AVAssetReader(asset: comp)
        let videoOut = AVAssetReaderVideoCompositionOutput(
            videoTracks: comp.tracks(withMediaType: .video),
            videoSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA])
        videoOut.videoComposition = videoComposition
        videoOut.alwaysCopiesSampleData = false
        guard reader.canAdd(videoOut) else { throw AudioError.message("Không đọc được hình của video này.") }
        reader.add(videoOut)
        var audioOut: AVAssetReaderAudioMixOutput? = nil
        let audioTracks = comp.tracks(withMediaType: .audio)
        if !audioTracks.isEmpty {
            let o = AVAssetReaderAudioMixOutput(audioTracks: audioTracks, audioSettings: [
                AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 48000, AVNumberOfChannelsKey: 2,
                AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true,
                AVLinearPCMIsNonInterleaved: false, AVLinearPCMIsBigEndianKey: false])
            if !params.isEmpty {
                let mix = AVMutableAudioMix()
                mix.inputParameters = params
                o.audioMix = mix
            }
            o.audioTimePitchAlgorithm = .spectral   // đoạn âm gốc bị làm chậm không bị trầm giọng
            o.alwaysCopiesSampleData = true
            if reader.canAdd(o) { reader.add(o); audioOut = o }
        }

        let writer = try AVAssetWriter(outputURL: output, fileType: .mp4)
        writer.shouldOptimizeForNetworkUse = true
        var compression: [String: Any] = [
            AVVideoAverageBitRateKey: bitrate(width: outSize.width, height: outSize.height,
                                              fps: fps > 0 ? fps : 30, crf: options.crf, codec: options.codec),
            AVVideoMaxKeyFrameIntervalDurationKey: 2,
            AVVideoExpectedSourceFrameRateKey: fps > 0 ? Int(fps.rounded()) : 30,
        ]
        if options.codec == .h264 { compression[AVVideoProfileLevelKey] = AVVideoProfileLevelH264HighAutoLevel }
        let videoIn = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: options.codec == .hevc ? AVVideoCodecType.hevc : AVVideoCodecType.h264,
            AVVideoWidthKey: Int(outSize.width), AVVideoHeightKey: Int(outSize.height),
            AVVideoCompressionPropertiesKey: compression])
        videoIn.expectsMediaDataInRealTime = false
        guard writer.canAdd(videoIn) else {
            throw AudioError.message("iPad không ghi được video cỡ \(Int(outSize.width))×\(Int(outSize.height)) với bộ nén này. Thử chọn H.264 hoặc 1080p.")
        }
        writer.add(videoIn)
        var audioIn: AVAssetWriterInput? = nil
        if audioOut != nil {
            let a = AVAssetWriterInput(mediaType: .audio, outputSettings: [
                AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 48000, AVNumberOfChannelsKey: 2,
                AVEncoderBitRateKey: 192_000])
            a.expectsMediaDataInRealTime = false
            if writer.canAdd(a) { writer.add(a); audioIn = a }
        }

        guard reader.startReading() else {
            throw AudioError.message("Không đọc được video: \(reader.error?.localizedDescription ?? "lỗi không rõ").")
        }
        guard writer.startWriting() else {
            reader.cancelReading()
            throw AudioError.message("Không ghi được tệp video: \(writer.error?.localizedDescription ?? "lỗi không rõ").")
        }
        writer.startSession(atSourceTime: .zero)
        let totalSeconds = max(0.1, total.seconds)
        let amplify = Float(gain)
        let job = ExportJob(reader: reader, writer: writer)
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
                let group = DispatchGroup()
                group.enter()
                var reported = -1.0
                job.pump(videoIn, from: videoOut, queue: DispatchQueue(label: "xuat-hinh"), transform: { sb in
                    let pts = CMSampleBufferGetPresentationTimeStamp(sb).seconds
                    if pts.isFinite {
                        let p = min(1, max(0, pts / totalSeconds))
                        if p - reported >= 0.005 { reported = p; progress(p) }
                    }
                    return sb
                }, done: { group.leave() })
                if let audioIn, let audioOut {
                    group.enter()
                    job.pump(audioIn, from: audioOut, queue: DispatchQueue(label: "xuat-tieng"), transform: { sb in
                        amplify > 1.0001 ? (VideoRenderer.amplified(sb, by: amplify) ?? sb) : sb
                    }, done: { group.leave() })
                }
                group.notify(queue: .global()) {
                    if job.cancelled {
                        writer.cancelWriting()
                        cont.resume(throwing: CancellationError())
                    } else if reader.status == .failed {
                        writer.cancelWriting()
                        cont.resume(throwing: AudioError.message("Lỗi khi đọc video: \(reader.error?.localizedDescription ?? "lỗi không rõ")."))
                    } else if writer.status == .failed {
                        reader.cancelReading()
                        cont.resume(throwing: AudioError.message("Lỗi khi ghi video: \(writer.error?.localizedDescription ?? "lỗi không rõ")."))
                    } else {
                        writer.finishWriting {
                            if writer.status == .completed {
                                cont.resume()
                            } else {
                                cont.resume(throwing: AudioError.message("Lỗi khi ghi video: \(writer.error?.localizedDescription ?? "lỗi không rõ")."))
                            }
                        }
                    }
                }
            }
        } onCancel: {
            job.cancel()
        }
        progress(1)
    }

    /// Ảnh logo đã đổi cỡ, độ mờ và đặt đúng chỗ (x, y tính từ góc trên trái như bản Windows).
    private static func logoOverlay(_ logo: LogoOptions, frameHeight: CGFloat) throws -> CIImage {
        guard var img = CIImage(contentsOf: logo.url, options: [.applyOrientationProperty: true]) else {
            throw AudioError.message("Không đọc được ảnh logo. Hãy chọn tệp PNG hoặc JPG khác.")
        }
        img = img.transformed(by: CGAffineTransform(translationX: -img.extent.minX, y: -img.extent.minY))
        if logo.width > 0, img.extent.width > 0 {
            let s = CGFloat(logo.width) / img.extent.width
            img = img.transformed(by: CGAffineTransform(scaleX: s, y: s))
        }
        if logo.opacity < 0.999 {
            img = img.applyingFilter("CIColorMatrix", parameters: [
                "inputAVector": CIVector(x: 0, y: 0, z: 0, w: CGFloat(max(0, logo.opacity)))])
        }
        let y = frameHeight - CGFloat(logo.y) - img.extent.height
        return img.transformed(by: CGAffineTransform(translationX: CGFloat(logo.x), y: y))
    }

    /// Nhân âm thanh đã trộn lên `gain` lần (cho mức trên 100%), chặn ở mức tối đa để không méo vỡ tiếng.
    fileprivate static func amplified(_ sb: CMSampleBuffer, by gain: Float) -> CMSampleBuffer? {
        var blockOut: CMBlockBuffer? = nil
        var sizeNeeded = 0
        CMSampleBufferGetAudioBufferListWithRetainedBlockBuffer(
            sb, bufferListSizeNeededOut: &sizeNeeded, bufferListOut: nil, bufferListSize: 0,
            blockBufferAllocator: nil, blockBufferMemoryAllocator: nil, flags: 0, blockBufferOut: nil)
        guard sizeNeeded > 0 else { return nil }
        let raw = UnsafeMutableRawPointer.allocate(byteCount: sizeNeeded, alignment: MemoryLayout<AudioBufferList>.alignment)
        defer { raw.deallocate() }
        let abl = raw.bindMemory(to: AudioBufferList.self, capacity: 1)
        let status = CMSampleBufferGetAudioBufferListWithRetainedBlockBuffer(
            sb, bufferListSizeNeededOut: nil, bufferListOut: abl, bufferListSize: sizeNeeded,
            blockBufferAllocator: nil, blockBufferMemoryAllocator: nil,
            flags: 0, blockBufferOut: &blockOut)
        guard status == noErr, let block = blockOut else { return nil }
        for buffer in UnsafeMutableAudioBufferListPointer(abl) {
            guard let data = buffer.mData else { continue }
            let count = Int(buffer.mDataByteSize) / MemoryLayout<Float>.size
            let p = data.bindMemory(to: Float.self, capacity: count)
            for i in 0..<count {
                let v = p[i] * gain
                p[i] = v > 1 ? 1 : (v < -1 ? -1 : v)
            }
        }
        guard let fmt = CMSampleBufferGetFormatDescription(sb) else { return nil }
        var out: CMSampleBuffer? = nil
        let made = CMAudioSampleBufferCreateReadyWithPacketDescriptions(
            allocator: kCFAllocatorDefault, dataBuffer: block, formatDescription: fmt,
            sampleCount: CMSampleBufferGetNumSamples(sb),
            presentationTimeStamp: CMSampleBufferGetPresentationTimeStamp(sb),
            packetDescriptions: nil, sampleBufferOut: &out)
        return made == noErr ? out : nil
    }

    /// Giảm âm gốc trong lúc có giọng: hạ dần 0,15 giây trước câu, nâng dần 0,3 giây sau câu.
    static func applyDucking(_ p: AVMutableAudioMixInputParameters, spans: [(Double, Double)],
                             base: Float, low: Float, end: Double) {
        let fadeIn = 0.15, fadeOut = 0.3
        var merged: [(Double, Double)] = []
        for span in spans.sorted(by: { $0.0 < $1.0 }) {
            let s = span.0, e = span.1
            if e <= s { continue }
            if let last = merged.last, s - fadeIn <= last.1 + fadeOut + 0.05 {
                merged[merged.count - 1] = (last.0, max(last.1, e))
            } else {
                merged.append((s, e))
            }
        }
        for span in merged {
            let s = min(span.0, end), e = min(span.1, end)
            let a = max(0, s - fadeIn)
            if s > a {
                p.setVolumeRamp(fromStartVolume: base, toEndVolume: low, timeRange: CMTimeRange(start: t(a), end: t(s)))
            } else {
                p.setVolume(low, at: t(s))
            }
            let b = min(end, e + fadeOut)
            if b > e {
                p.setVolumeRamp(fromStartVolume: low, toEndVolume: base, timeRange: CMTimeRange(start: t(e), end: t(b)))
            } else {
                p.setVolume(base, at: t(e))
            }
        }
    }

    /// Lưu vào ứng dụng Ảnh (chỉ xin quyền thêm ảnh, không đọc thư viện).
    static func saveToPhotos(_ url: URL) async throws {
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else {
            throw AudioError.message("Chưa được phép lưu vào Ảnh. Bật trong Cài đặt > ENT Subtitle Studio > Ảnh.")
        }
        try await PHPhotoLibrary.shared().performChanges {
            _ = PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: url)
        }
    }
}

/// Một lượt xuất: bơm mẫu từ bộ đọc sang bộ ghi trên hai hàng đợi (hình và tiếng), dừng được giữa chừng.
private final class ExportJob: @unchecked Sendable {
    let reader: AVAssetReader
    let writer: AVAssetWriter
    private let lock = NSLock()
    private var stopped = false

    init(reader: AVAssetReader, writer: AVAssetWriter) {
        self.reader = reader
        self.writer = writer
    }

    var cancelled: Bool {
        lock.lock(); defer { lock.unlock() }
        return stopped
    }

    func cancel() {
        lock.lock(); stopped = true; lock.unlock()
        reader.cancelReading()
    }

    func pump(_ input: AVAssetWriterInput, from output: AVAssetReaderOutput, queue: DispatchQueue,
              transform: @escaping (CMSampleBuffer) -> CMSampleBuffer, done: @escaping () -> Void) {
        var finished = false
        input.requestMediaDataWhenReady(on: queue) { [self] in
            guard !finished else { return }
            while input.isReadyForMoreMediaData {
                if cancelled || writer.status != .writing {
                    finished = true
                    input.markAsFinished()
                    done()
                    return
                }
                guard let sb = output.copyNextSampleBuffer() else {
                    finished = true
                    input.markAsFinished()
                    done()
                    return
                }
                if !input.append(transform(sb)) {
                    finished = true
                    input.markAsFinished()
                    done()
                    return
                }
            }
        }
    }
}

/// Vẽ chữ phụ đề thành ảnh trong suốt cho từng khung hình (giữ sẵn ảnh của câu đang hiện).
final class SubtitlePainter {
    private let cues: [Cue]
    private let style: SubStyle
    private let lock = NSLock()
    private var cache: [Int: CIImage] = [:]
    private var cacheSize = CGSize.zero

    init(cues: [Cue], style: SubStyle) {
        self.cues = cues.sorted { $0.start < $1.start }
        self.style = style
    }

    private func index(at time: Double) -> Int? {
        var lo = 0, hi = cues.count - 1, found = -1
        while lo <= hi {
            let mid = (lo + hi) / 2
            if cues[mid].start <= time { found = mid; lo = mid + 1 } else { hi = mid - 1 }
        }
        var i = found
        while i >= 0 && i > found - 3 {
            if cues[i].start <= time && time < cues[i].end { return i }
            i -= 1
        }
        return nil
    }

    func image(at time: Double, frame: CGSize) -> CIImage? {
        guard let i = index(at: time) else { return nil }
        lock.lock()
        if cacheSize != frame { cache.removeAll(); cacheSize = frame }
        if let img = cache[i] { lock.unlock(); return img }
        lock.unlock()
        guard let img = draw(cues[i].text, second: cues[i].second, frame: frame) else { return nil }
        lock.lock()
        if cache.count > 6 { cache.removeAll() }
        cache[i] = img
        lock.unlock()
        return img
    }

    private func draw(_ text: String, second: String = "", frame: CGSize) -> CIImage? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let top = second.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty || !top.isEmpty, frame.width > 10, frame.height > 10 else { return nil }
        let unit = frame.height / 288
        let fontSize = max(8, CGFloat(style.size) * unit)
        let font = UIFont(name: "ArialMT", size: fontSize) ?? UIFont.systemFont(ofSize: fontSize, weight: .medium)
        let smallSize = max(7, fontSize * 0.78)
        let small = UIFont(name: "ArialMT", size: smallSize) ?? UIFont.systemFont(ofSize: smallSize, weight: .medium)
        let outline = CGFloat(style.outline) * unit
        let para = NSMutableParagraphStyle()
        para.alignment = .center
        para.lineBreakMode = .byWordWrapping
        let maxWidth = frame.width * 0.9
        // Hai thứ tiếng: câu gốc nhỏ hơn, màu vàng nhạt ở trên; bản dịch cỡ thường ở dưới.
        let full = NSMutableAttributedString()
        if !top.isEmpty {
            full.append(NSAttributedString(string: top, attributes: [
                .font: small, .foregroundColor: UIColor(red: 1, green: 0.9, blue: 0.55, alpha: 1), .paragraphStyle: para]))
            if !trimmed.isEmpty { full.append(NSAttributedString(string: "\n", attributes: [.font: small, .paragraphStyle: para])) }
        }
        if !trimmed.isEmpty {
            full.append(NSAttributedString(string: trimmed, attributes: [.font: font, .foregroundColor: style.color, .paragraphStyle: para]))
        }
        let bounds = full.boundingRect(with: CGSize(width: maxWidth, height: .greatestFiniteMagnitude),
                                       options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil)
        let pad = style.box ? fontSize * 0.3 : outline + 2
        let size = CGSize(width: ceil(bounds.width + pad * 2), height: ceil(bounds.height + pad * 2))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = false
        let rendered = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            let textRect = CGRect(x: pad, y: pad, width: ceil(bounds.width), height: ceil(bounds.height))
            if style.box {
                style.boxColor.withAlphaComponent(0.65).setFill()
                UIBezierPath(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: fontSize * 0.2).fill()
            }
            if outline > 0 && !style.box {
                // Viền: vẽ nét trước, chữ đè lên sau. strokeWidth tính theo % cỡ chữ, nét nằm giữa nên nhân đôi.
                let stroke = NSMutableAttributedString(attributedString: full)
                stroke.addAttributes([.strokeColor: style.outlineColor,
                                      .strokeWidth: outline * 2 / fontSize * 100],
                                     range: NSRange(location: 0, length: stroke.length))
                stroke.draw(with: textRect, options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil)
            }
            full.draw(with: textRect, options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil)
        }
        guard let cg = rendered.cgImage else { return nil }
        let margin = CGFloat(style.marginV) * unit
        let x = (frame.width - size.width) / 2
        let y: CGFloat   // tính từ đáy khung (gốc tọa độ CoreImage ở góc dưới)
        switch style.position {
        case .bottom: y = margin
        case .top: y = frame.height - margin - size.height
        case .middle: y = (frame.height - size.height) / 2
        }
        return CIImage(cgImage: cg).transformed(by: CGAffineTransform(translationX: x, y: max(0, y)))
    }
}
