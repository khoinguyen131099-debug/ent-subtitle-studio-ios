// Mục 7. Video: thư viện video của người dùng (lưu trong máy), kèm phụ đề SRT và chỗ đang xem.
import Foundation
import AVFoundation
import UIKit
import UniformTypeIdentifiers
import CoreTransferable

struct VideoItem: Codable, Identifiable, Hashable {
    var id = UUID()
    var title: String
    /// Tên tệp video trong thư mục Documents/Video.
    var file: String
    /// Các tệp .srt đi kèm (cùng thư mục).
    var subtitles: [String] = []
    /// Phụ đề đang bật lần xem trước (nil = tắt).
    var chosenSubtitle: String? = nil
    /// Phụ đề thứ hai hiện cùng lúc (song ngữ), nhỏ hơn ở phía trên. nil = không dùng.
    var secondSubtitle: String? = nil
    var duration: Double = 0
    var position: Double = 0
    var addedAt = Date()
    var lastWatched: Date? = nil

    var progress: Double { duration > 0 ? min(1, position / duration) : 0 }
    /// Đang xem dở: đã qua 10 giây và chưa tới 95%.
    var inProgress: Bool { position > 10 && progress < 0.95 }
    var remaining: Double { max(0, duration - position) }
}

@MainActor
final class VideoLibrary: ObservableObject {
    static let shared = VideoLibrary()

    @Published private(set) var items: [VideoItem] = []
    @Published var busy: String? = nil

    static let movieTypes: [UTType] = [.movie, .mpeg4Movie, .quickTimeMovie, .video]
    private static let movieExts: Set<String> = ["mp4", "mov", "m4v", "3gp", "avi", "mkv"]

    /// Thư mục Documents/Video: người dùng thấy được trong ứng dụng Tệp, chép video vào đây cũng được.
    nonisolated static var folder: URL {
        let u = AppPaths.documents.appendingPathComponent("Video", isDirectory: true)
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }
    nonisolated static var posterFolder: URL {
        let u = AppPaths.support.appendingPathComponent("Ảnh video", isDirectory: true)
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }
    private static var indexURL: URL { AppPaths.support.appendingPathComponent("thu-vien-video.json") }

    private init() {
        if let d = try? Data(contentsOf: Self.indexURL),
           let list = try? JSONDecoder().decode([VideoItem].self, from: d) {
            items = list
        }
        rescan()
    }

    func url(_ v: VideoItem) -> URL { Self.folder.appendingPathComponent(v.file) }
    func subtitleURL(_ name: String) -> URL { Self.folder.appendingPathComponent(name) }
    nonisolated static func posterURL(_ id: UUID) -> URL { posterFolder.appendingPathComponent(id.uuidString + ".jpg") }

    func item(_ id: UUID) -> VideoItem? { items.first { $0.id == id } }

    // MARK: Sắp xếp cho các hàng kiểu Netflix

    var continueWatching: [VideoItem] {
        items.filter(\.inProgress).sorted { ($0.lastWatched ?? .distantPast) > ($1.lastWatched ?? .distantPast) }
    }
    var recentlyAdded: [VideoItem] { items.sorted { $0.addedAt > $1.addedAt } }
    var withSubtitles: [VideoItem] { recentlyAdded.filter { !$0.subtitles.isEmpty } }
    var alphabetical: [VideoItem] {
        items.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }
    /// Video lớn ở đầu trang: đang xem dở gần nhất, không thì video mới thêm.
    var featured: VideoItem? { continueWatching.first ?? recentlyAdded.first }

    // MARK: Lưu

    private func save() {
        if let d = try? JSONEncoder().encode(items) { try? d.write(to: Self.indexURL, options: .atomic) }
    }

    private func update(_ id: UUID, _ change: (inout VideoItem) -> Void) {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }
        change(&items[i])
        save()
    }

    func savePosition(_ id: UUID, _ t: Double, duration: Double) {
        update(id) {
            $0.position = t
            if duration > 0 { $0.duration = duration }
            $0.lastWatched = Date()
        }
    }

    func setChosenSubtitle(_ id: UUID, _ name: String?) { update(id) { $0.chosenSubtitle = name } }
    func setSecondSubtitle(_ id: UUID, _ name: String?) { update(id) { $0.secondSubtitle = name } }

    func rename(_ id: UUID, _ title: String) {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        update(id) { $0.title = t }
    }

    func markUnwatched(_ id: UUID) { update(id) { $0.position = 0; $0.lastWatched = nil } }

    /// Xóa video khỏi máy cùng phụ đề đi kèm và ảnh bìa.
    func remove(_ id: UUID) {
        guard let v = item(id) else { return }
        let fm = FileManager.default
        try? fm.removeItem(at: url(v))
        for s in v.subtitles where !items.contains(where: { $0.id != id && $0.subtitles.contains(s) }) {
            try? fm.removeItem(at: subtitleURL(s))
        }
        try? fm.removeItem(at: Self.posterURL(id))
        items.removeAll { $0.id == id }
        save()
    }

    func removeSubtitle(_ id: UUID, _ name: String) {
        update(id) {
            $0.subtitles.removeAll { $0 == name }
            if $0.chosenSubtitle == name { $0.chosenSubtitle = nil }
        }
        if !items.contains(where: { $0.subtitles.contains(name) }) {
            try? FileManager.default.removeItem(at: subtitleURL(name))
        }
    }

    // MARK: Quét thư mục (tệp người dùng chép vào bằng ứng dụng Tệp)

    func rescan() {
        let fm = FileManager.default
        let files = (try? fm.contentsOfDirectory(atPath: Self.folder.path)) ?? []
        let present = Set(files)
        var changed = false
        // Bỏ video đã bị xóa ngoài app.
        let before = items.count
        items.removeAll { !present.contains($0.file) }
        if items.count != before { changed = true }
        // Bỏ phụ đề không còn tệp.
        for i in items.indices {
            let kept = items[i].subtitles.filter { present.contains($0) }
            if kept != items[i].subtitles { items[i].subtitles = kept; changed = true }
            if let c = items[i].chosenSubtitle, !kept.contains(c) { items[i].chosenSubtitle = nil; changed = true }
        }
        // Video mới chép vào thư mục.
        let known = Set(items.map(\.file))
        for f in files.sorted() where Self.movieExts.contains((f as NSString).pathExtension.lowercased()) && !known.contains(f) {
            items.append(VideoItem(title: Self.niceTitle(f), file: f))
            changed = true
        }
        // Gắn phụ đề cùng tên (phim.srt, phim.vi.srt, phim (tiếng Việt).srt…).
        let srts = files.filter { ($0 as NSString).pathExtension.lowercased() == "srt" }
        for i in items.indices {
            let base = ((items[i].file as NSString).deletingPathExtension).lowercased()
            for s in srts where s.lowercased().hasPrefix(base) && !items[i].subtitles.contains(s) {
                // Phụ đề đầu tiên tìm được thì bật sẵn, như Netflix.
                if items[i].subtitles.isEmpty && items[i].chosenSubtitle == nil { items[i].chosenSubtitle = s }
                items[i].subtitles.append(s)
                changed = true
            }
        }
        if changed { save() }
        Task { await fillMissingInfo() }
    }

    nonisolated static func niceTitle(_ file: String) -> String {
        var t = (file as NSString).deletingPathExtension
        t = t.replacingOccurrences(of: "_", with: " ")
        return t.trimmingCharacters(in: .whitespaces).isEmpty ? file : t
    }

    /// Thời lượng và ảnh bìa cho video chưa có.
    private func fillMissingInfo() async {
        for v in items {
            let needPoster = !FileManager.default.fileExists(atPath: Self.posterURL(v.id).path)
            guard v.duration <= 0 || needPoster else { continue }
            let u = url(v), id = v.id
            let info = await Task.detached(priority: .utility) { () -> Double in
                let asset = AVURLAsset(url: u)
                let d = (try? await asset.load(.duration)).map(CMTimeGetSeconds) ?? 0
                if needPoster {
                    let gen = AVAssetImageGenerator(asset: asset)
                    gen.appliesPreferredTrackTransform = true
                    gen.maximumSize = CGSize(width: 720, height: 720)
                    let at = d.isFinite && d > 0 ? min(max(d * 0.1, 1), 60) : 1
                    gen.requestedTimeToleranceBefore = CMTime(seconds: 2, preferredTimescale: 600)
                    gen.requestedTimeToleranceAfter = CMTime(seconds: 2, preferredTimescale: 600)
                    if let r = try? await gen.image(at: CMTime(seconds: at, preferredTimescale: 600)) {
                        try? UIImage(cgImage: r.image).jpegData(compressionQuality: 0.8)?.write(to: VideoLibrary.posterURL(id))
                    }
                }
                return d.isFinite ? d : 0
            }.value
            update(id) { if info > 0 { $0.duration = info } }
            objectWillChange.send()
        }
    }

    // MARK: Thêm video và phụ đề

    /// Chép các tệp chọn từ ứng dụng Tệp (video và .srt) vào thư viện.
    /// Phụ đề gắn vào video cùng tên; nếu chỉ có một video thì gắn hết vào video đó.
    func importFiles(_ urls: [URL], attachTo target: UUID? = nil) async -> [String] {
        var errors: [String] = []
        var newVideos: [UUID] = []
        var srtNames: [String] = []
        busy = "Đang chép video…"
        defer { busy = nil }
        for u in urls {
            let isSRT = u.pathExtension.lowercased() == "srt"
            busy = "Đang chép \(u.lastPathComponent)…"
            let dst = Self.uniqueURL(for: u.lastPathComponent)
            let r: Error? = await Task.detached(priority: .userInitiated) { () -> Error? in
                let scoped = u.startAccessingSecurityScopedResource()
                defer { if scoped { u.stopAccessingSecurityScopedResource() } }
                do { try FileManager.default.copyItem(at: u, to: dst); return nil } catch { return error }
            }.value
            if let r { errors.append("\(u.lastPathComponent): \(r.localizedDescription)"); continue }
            if isSRT {
                srtNames.append(dst.lastPathComponent)
            } else {
                let v = VideoItem(title: Self.niceTitle(u.lastPathComponent), file: dst.lastPathComponent)
                items.append(v)
                newVideos.append(v.id)
            }
        }
        attach(srtNames, target: target, newVideos: newVideos, original: urls)
        save()
        Task { await fillMissingInfo() }
        return errors
    }

    /// Video chọn từ ứng dụng Ảnh (đã được chép ra thư mục tạm).
    func importMovie(at temp: URL, name: String) async -> String? {
        busy = "Đang thêm video…"
        defer { busy = nil }
        let dst = Self.uniqueURL(for: name)
        let err: Error? = await Task.detached(priority: .userInitiated) { () -> Error? in
            do { try FileManager.default.moveItem(at: temp, to: dst); return nil } catch { return error }
        }.value
        if let err { return err.localizedDescription }
        items.append(VideoItem(title: Self.niceTitle(name), file: dst.lastPathComponent))
        save()
        Task { await fillMissingInfo() }
        return nil
    }

    /// Lưu phụ đề đang mở ở bước 2 thành tệp .srt gắn vào video.
    func attachCues(_ cues: [Cue], name: String, to id: UUID) {
        guard !cues.isEmpty else { return }
        var base = (name as NSString).deletingPathExtension
        if base.isEmpty { base = "phu-de" }
        let dst = Self.uniqueURL(for: base + ".srt")
        try? Data(Self.srtText(cues).utf8).write(to: dst, options: .atomic)
        update(id) {
            $0.subtitles.append(dst.lastPathComponent)
            $0.chosenSubtitle = dst.lastPathComponent
        }
    }

    private func attach(_ srts: [String], target: UUID?, newVideos: [UUID], original: [URL]) {
        guard !srts.isEmpty else { return }
        for s in srts {
            var to: UUID? = target
            if to == nil {
                let sb = (s as NSString).deletingPathExtension.lowercased()
                // Video cùng tên (mới thêm hoặc đã có), không thì video duy nhất vừa thêm.
                to = items.first { v in
                    let vb = (v.file as NSString).deletingPathExtension.lowercased()
                    let tb = v.title.lowercased()
                    return sb.hasPrefix(vb) || sb.hasPrefix(tb)
                }?.id ?? (newVideos.count == 1 ? newVideos[0] : nil)
            }
            if let to {
                update(to) {
                    if !$0.subtitles.contains(s) { $0.subtitles.append(s) }
                    if $0.chosenSubtitle == nil { $0.chosenSubtitle = s }
                }
            } else {
                unmatchedSubtitles.append(s)
            }
        }
    }

    /// Phụ đề chưa biết gắn vào video nào (người dùng gắn sau trong mục thông tin video).
    @Published var unmatchedSubtitles: [String] = []

    func attachExisting(_ name: String, to id: UUID) {
        update(id) {
            if !$0.subtitles.contains(name) { $0.subtitles.append(name) }
            $0.chosenSubtitle = name
        }
        unmatchedSubtitles.removeAll { $0 == name }
    }

    nonisolated static func uniqueURL(for name: String) -> URL {
        let fm = FileManager.default
        var u = folder.appendingPathComponent(name)
        let base = (name as NSString).deletingPathExtension, ext = (name as NSString).pathExtension
        var n = 2
        while fm.fileExists(atPath: u.path) {
            u = folder.appendingPathComponent("\(base) (\(n))" + (ext.isEmpty ? "" : ".\(ext)"))
            n += 1
        }
        return u
    }

    // MARK: Phụ đề

    nonisolated static func loadCues(_ url: URL) -> [Cue] {
        guard let data = try? Data(contentsOf: url),
              let doc = try? SRTParser.parse(bytes: [UInt8](data), sourceName: url.lastPathComponent) else { return [] }
        return doc.entries.compactMap { e in
            guard !e.parseError, let s = e.startSeconds, let end = e.endSeconds else { return nil }
            let t = (e.hasTranslation ? e.translatedText : e.originalText).trimmingCharacters(in: .whitespacesAndNewlines)
            return t.isEmpty ? nil : Cue(start: s, end: end, text: t)
        }.sorted { $0.start < $1.start }
    }

    nonisolated static func srtText(_ cues: [Cue]) -> String {
        func ts(_ s: Double) -> String {
            let ms = Int((max(0, s) * 1000).rounded())
            return String(format: "%02d:%02d:%02d,%03d", ms / 3_600_000, ms / 60_000 % 60, ms / 1000 % 60, ms % 1000)
        }
        return cues.enumerated().map { i, c in "\(i + 1)\n\(ts(c.start)) --> \(ts(c.end))\n\(c.text)\n" }
            .joined(separator: "\n")
    }

    nonisolated static func timeText(_ s: Double) -> String {
        guard s.isFinite, s >= 0 else { return "0:00" }
        let t = Int(s)
        return t >= 3600 ? String(format: "%d:%02d:%02d", t / 3600, t / 60 % 60, t % 60)
                         : String(format: "%d:%02d", t / 60, t % 60)
    }

    nonisolated static func lengthText(_ s: Double) -> String {
        guard s > 0 else { return "" }
        let m = Int((s / 60).rounded())
        if m < 1 { return "\(Int(s)) giây" }
        return m >= 60 ? "\(m / 60) giờ \(m % 60) phút" : "\(m) phút"
    }
}

/// Video chọn từ ứng dụng Ảnh: hệ thống chép ra tệp tạm, mình chuyển vào thư viện.
struct PickedMovie: Transferable {
    let url: URL
    let name: String
    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(contentType: .movie) { m in
            SentTransferredFile(m.url)
        } importing: { r in
            let name = r.file.lastPathComponent
            let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let dst = dir.appendingPathComponent(name)
            try FileManager.default.copyItem(at: r.file, to: dst)
            return PickedMovie(url: dst, name: name)
        }
    }
}
