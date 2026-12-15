// Xuất video (viết lại theo media/render.py, dùng AVFoundation thay ffmpeg):
// video gốc + âm gốc (vặn nhỏ, có thể giảm thêm khi có giọng) + giọng đọc + nhạc nền, in phụ đề lên hình.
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
    var preset: String {
        switch self {
        case .original: return AVAssetExportPresetHighestQuality
        case .p1080: return AVAssetExportPreset1920x1080
        case .p720: return AVAssetExportPreset1280x720
        }
    }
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
    var origVolume: Double = 0.15
    var voiceVolume: Double = 1
    var ducking = false
    var duckingLevel: Double = 0.5
    var music: URL? = nil
    var musicVolume: Double = 1
    var burnSubs = true
    var style = SubStyle()
    var exportSRT = true
    var quality: RenderQuality = .original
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

    /// Dựng và xuất. Gọi `onSession` để bên ngoài theo dõi tiến độ hoặc hủy.
    static func render(_ input: RenderInput, options: RenderOptions, to output: URL,
                       onSession: @escaping (AVAssetExportSession) -> Void) async throws {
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
        videoTrack.preferredTransform = try await srcVideo.load(.preferredTransform)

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
            let base = Float(options.origVolume)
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
                p.setVolume(Float(options.voiceVolume), at: .zero)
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
                    p.setVolume(Float(options.musicVolume), at: .zero)
                    params.append(p)
                }
            }
        }

        guard let session = AVAssetExportSession(asset: comp, presetName: options.quality.preset) else {
            throw AudioError.message("iPad không hỗ trợ chất lượng xuất này cho video này. Thử chọn \"Giữ cỡ gốc\".")
        }
        if !params.isEmpty {
            let mix = AVMutableAudioMix()
            mix.inputParameters = params
            session.audioMix = mix
        }
        if options.burnSubs, !input.cues.isEmpty {
            // phụ đề vẽ trên dòng thời gian mới (đã đổi mốc theo các đoạn chậm)
            let painter = SubtitlePainter(cues: TimeWarp.cues(input.cues, input.warps), style: options.style)
            session.videoComposition = AVMutableVideoComposition(asset: comp) { request in
                let source = request.sourceImage.clampedToExtent()
                let extent = request.sourceImage.extent
                if let overlay = painter.image(at: request.compositionTime.seconds, frame: extent.size) {
                    request.finish(with: overlay.composited(over: source).cropped(to: extent), context: nil)
                } else {
                    request.finish(with: request.sourceImage, context: nil)
                }
            }
        }
        try? FileManager.default.removeItem(at: output)
        session.outputURL = output
        session.outputFileType = .mp4
        session.shouldOptimizeForNetworkUse = true
        session.audioTimePitchAlgorithm = .spectral   // đoạn âm gốc bị làm chậm không bị trầm giọng
        onSession(session)
        try await AudioTools.run(session)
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
        guard let img = draw(cues[i].text, frame: frame) else { return nil }
        lock.lock()
        if cache.count > 6 { cache.removeAll() }
        cache[i] = img
        lock.unlock()
        return img
    }

    private func draw(_ text: String, frame: CGSize) -> CIImage? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, frame.width > 10, frame.height > 10 else { return nil }
        let unit = frame.height / 288
        let fontSize = max(8, CGFloat(style.size) * unit)
        let font = UIFont(name: "ArialMT", size: fontSize) ?? UIFont.systemFont(ofSize: fontSize, weight: .medium)
        let outline = CGFloat(style.outline) * unit
        let para = NSMutableParagraphStyle()
        para.alignment = .center
        para.lineBreakMode = .byWordWrapping
        let maxWidth = frame.width * 0.9
        let fill: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: style.color, .paragraphStyle: para]
        let bounds = (trimmed as NSString).boundingRect(with: CGSize(width: maxWidth, height: .greatestFiniteMagnitude),
                                                         options: [.usesLineFragmentOrigin, .usesFontLeading],
                                                         attributes: fill, context: nil)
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
                var stroke = fill
                stroke[.strokeColor] = style.outlineColor
                stroke[.strokeWidth] = outline * 2 / fontSize * 100
                (trimmed as NSString).draw(with: textRect, options: [.usesLineFragmentOrigin, .usesFontLeading],
                                           attributes: stroke, context: nil)
            }
            (trimmed as NSString).draw(with: textRect, options: [.usesLineFragmentOrigin, .usesFontLeading],
                                       attributes: fill, context: nil)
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
