// Đồng bộ tiến độ tiếng Pháp (mục 8) giữa iPhone và iPad qua một thư mục iCloud Drive bạn chọn.
// Chỉ chép tệp TiengPhap-tien-do.json (vài chục KB); không đồng bộ gì khác của app.
// Mở app: lấy bản mới hơn từ thư mục. Rời app: ghi tiến độ nếu có thay đổi. Hai máy cùng đổi: bản mới hơn thắng.
import SwiftUI
import CryptoKit
import UniformTypeIdentifiers

@MainActor
final class FrenchSync: ObservableObject {
    static let shared = FrenchSync()
    static let fileName = "TiengPhap-tien-do.json"

    @Published private(set) var folderName: String?
    @Published private(set) var status: String = ""
    @Published private(set) var busy = false

    private let d = UserDefaults.standard
    private enum K {
        static let bookmark = "sync.french.bookmark"
        static let lastHash = "sync.french.lastHash"     // tiến độ (bỏ giờ lưu) lúc đồng bộ lần trước
        static let lastSaved = "sync.french.lastSaved"   // giờ lưu của tệp lúc đồng bộ lần trước
        static let dirtySince = "sync.french.dirtySince" // lúc thấy máy này có thay đổi chưa ghi
        static let lastTime = "sync.french.lastTime"
    }

    private init() {
        folderName = (try? resolveFolder())?.lastPathComponent
        if let t = d.object(forKey: K.lastTime) as? Double {
            status = "Lần đồng bộ trước: " + Self.timeText(t)
        }
    }

    var enabled: Bool { d.data(forKey: K.bookmark) != nil }

    // MARK: Chọn thư mục

    func setFolder(_ url: URL) {
        let ok = url.startAccessingSecurityScopedResource()
        defer { if ok { url.stopAccessingSecurityScopedResource() } }
        do {
            let b = try url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
            d.set(b, forKey: K.bookmark)
            // Thư mục mới: coi như chưa từng đồng bộ, để lấy bản trong thư mục nếu có.
            d.removeObject(forKey: K.lastHash)
            d.removeObject(forKey: K.lastSaved)
            d.removeObject(forKey: K.dirtySince)
            folderName = url.lastPathComponent
            status = "Đã chọn thư mục."
            Task { await sync(reason: .manual) }
        } catch {
            status = "Không giữ được quyền vào thư mục: \(error.localizedDescription)"
        }
    }

    func stop() {
        for k in [K.bookmark, K.lastHash, K.lastSaved, K.dirtySince, K.lastTime] { d.removeObject(forKey: k) }
        folderName = nil
        status = "Đã ngừng đồng bộ. Tiến độ trên máy này giữ nguyên."
    }

    private func resolveFolder() throws -> URL? {
        guard let b = d.data(forKey: K.bookmark) else { return nil }
        var stale = false
        let url = try URL(resolvingBookmarkData: b, options: [], relativeTo: nil, bookmarkDataIsStale: &stale)
        if stale, url.startAccessingSecurityScopedResource() {
            if let nb = try? url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil) {
                d.set(nb, forKey: K.bookmark)
            }
            url.stopAccessingSecurityScopedResource()
        }
        return url
    }

    // MARK: Đồng bộ

    enum Reason { case open, leave, manual }

    /// Đồng bộ khi mở app, khi rời app và khi bấm "Đồng bộ ngay".
    func sync(reason: Reason) async {
        guard enabled, !busy else { return }
        busy = true
        defer { busy = false }
        var bg = UIBackgroundTaskIdentifier.invalid
        if reason == .leave { bg = UIApplication.shared.beginBackgroundTask(withName: "dong-bo-tieng-phap") }
        defer { if bg != .invalid { UIApplication.shared.endBackgroundTask(bg) } }

        guard let folder = try? resolveFolder() else { status = "Không mở được thư mục đã chọn. Hãy chọn lại."; return }
        let file = folder.appendingPathComponent(Self.fileName)

        // Tiến độ trên máy này.
        guard let localData = await FrenchProgress.exportData(),
              var local = try? JSONSerialization.jsonObject(with: localData) as? [String: Any] else {
            status = "Chưa đọc được tiến độ trên máy này."; return
        }
        // Bản trong thư mục.
        let remoteData = await Task.detached { Self.read(file, folder: folder) }.value
        let remote = remoteData.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }

        // Trang học chưa mở thì chưa đọc được phần tiến độ của trang: giữ phần của bản trong thư mục.
        if ((local["web"] as? [String: String]) ?? [:]).isEmpty, let rw = remote?["web"] as? [String: String], !rw.isEmpty {
            local["web"] = rw
        }

        let localHash = Self.hash(local)
        let lastHash = d.string(forKey: K.lastHash)
        let lastSaved = d.double(forKey: K.lastSaved)
        let changedHere = localHash != lastHash
        if changedHere, d.object(forKey: K.dirtySince) == nil { d.set(Date().timeIntervalSince1970, forKey: K.dirtySince) }

        let remoteSaved = remote?["saved"] as? Double ?? 0
        let remoteNewer = remote != nil && remoteSaved > lastSaved + 0.5 && Self.hash(remote!) != localHash
        let dirtySince = d.double(forKey: K.dirtySince)

        if remoteNewer, !changedHere || remoteSaved > dirtySince, let remoteData {
            // Lấy bản trong thư mục về.
            if await FrenchProgress.importData(remoteData) {
                let after = (await FrenchProgress.exportData()).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
                var merged = after ?? remote!
                if ((merged["web"] as? [String: String]) ?? [:]).isEmpty { merged["web"] = remote!["web"] }
                done(hash: Self.hash(merged), saved: remoteSaved)
                status = "Đã lấy tiến độ từ máy khác (" + Self.timeText(remoteSaved) + ")."
            } else {
                status = "Tệp tiến độ trong thư mục bị hỏng, chưa lấy được."
            }
            return
        }

        if changedHere || remote == nil {
            // Ghi tiến độ của máy này vào thư mục.
            let now = Date().timeIntervalSince1970
            local["saved"] = now
            guard let out = try? JSONSerialization.data(withJSONObject: local, options: [.sortedKeys]) else { return }
            let err = await Task.detached { Self.write(out, to: file, folder: folder) }.value
            if let err { status = "Chưa ghi được vào thư mục: \(err)"; return }
            done(hash: localHash, saved: now)
            status = "Đã ghi tiến độ lúc " + Self.timeText(now) + "."
        } else if reason == .manual {
            done(hash: localHash, saved: max(lastSaved, remoteSaved))
            status = "Tiến độ hai bên đã giống nhau (" + Self.timeText(Date().timeIntervalSince1970) + ")."
        }
    }

    private func done(hash: String, saved: Double) {
        d.set(hash, forKey: K.lastHash)
        d.set(saved, forKey: K.lastSaved)
        d.removeObject(forKey: K.dirtySince)
        d.set(Date().timeIntervalSince1970, forKey: K.lastTime)
    }

    // MARK: Tệp

    nonisolated private static func read(_ file: URL, folder: URL) -> Data? {
        let ok = folder.startAccessingSecurityScopedResource()
        defer { if ok { folder.stopAccessingSecurityScopedResource() } }
        try? FileManager.default.startDownloadingUbiquitousItem(at: file)
        var data: Data?
        var err: NSError?
        NSFileCoordinator(filePresenter: nil).coordinate(readingItemAt: file, options: [], error: &err) { u in
            data = try? Data(contentsOf: u)
        }
        return data
    }

    nonisolated private static func write(_ data: Data, to file: URL, folder: URL) -> String? {
        let ok = folder.startAccessingSecurityScopedResource()
        defer { if ok { folder.stopAccessingSecurityScopedResource() } }
        var err: NSError?
        var writeErr: Error?
        NSFileCoordinator(filePresenter: nil).coordinate(writingItemAt: file, options: .forReplacing, error: &err) { u in
            do { try data.write(to: u, options: .atomic) } catch { writeErr = error }
        }
        return (err ?? writeErr).map { $0.localizedDescription }
    }

    nonisolated static func hash(_ obj: [String: Any]) -> String {
        var o = obj
        o["saved"] = nil
        let data = (try? JSONSerialization.data(withJSONObject: o, options: [.sortedKeys])) ?? Data()
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    nonisolated static func timeText(_ t: Double) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "vi_VN")
        f.dateFormat = "HH:mm dd/MM"
        return f.string(from: Date(timeIntervalSince1970: t))
    }
}

/// Trang chọn thư mục đồng bộ (menu ☰ → Đồng bộ tiếng Pháp).
struct FrenchSyncSheet: View {
    @ObservedObject private var sync = FrenchSync.shared
    @Environment(\.dismiss) private var dismiss
    @State private var picking = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text("Chỉ đồng bộ tiến độ học tiếng Pháp (mục 8): thẻ ôn, chuỗi ngày, điểm tự luyện, bài đang học. Phụ đề, giọng đọc, sách và video không đồng bộ.")
                        .font(.system(size: 14))
                    Text("Trên iPhone và iPad, hãy chọn cùng một thư mục trong iCloud Drive. App tự lấy bản mới khi mở và tự ghi khi bạn rời app.")
                        .font(.system(size: 14)).foregroundColor(.secondary)
                }
                Section("Thư mục") {
                    if let n = sync.folderName {
                        Label(n, systemImage: "folder.fill")
                        Button("Đồng bộ ngay") { Task { await sync.sync(reason: .manual) } }
                            .disabled(sync.busy)
                        Button("Chọn thư mục khác") { picking = true }
                        Button("Ngừng đồng bộ", role: .destructive) { sync.stop() }
                    } else {
                        Button("Chọn thư mục iCloud Drive…") { picking = true }
                    }
                }
                if !sync.status.isEmpty || sync.busy {
                    Section {
                        HStack {
                            if sync.busy { ProgressView() }
                            Text(sync.busy ? "Đang đồng bộ…" : sync.status).font(.system(size: 14))
                        }
                    }
                }
            }
            .navigationTitle("Đồng bộ tiếng Pháp")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Xong") { dismiss() } } }
            .fileImporter(isPresented: $picking, allowedContentTypes: [.folder]) { r in
                if case .success(let url) = r { sync.setFolder(url) }
            }
        }
    }
}
