// Điểm vào của app.
import SwiftUI

@main
struct ENTSubtitleStudioApp: App {
    @StateObject private var project = ProjectModel()
    @StateObject private var engine = TranslationEngine()
    @StateObject private var keys = KeyStore.shared
    @StateObject private var media = MediaStore()

    init() {
        GlossaryStore.installBundled()
        ENTSubtitleStudioApp.clearTemporaryFiles()
        #if DEBUG
        SelfTest.runIfRequested()
        #endif
    }

    /// Mỗi lần mở app: xóa tệp tạm của lần chạy trước (tệp nghe thử, âm thanh tách tạm…).
    /// Không đụng tới Tệp > ENT Subtitle Studio (giọng đọc, video xuất, giọng Piper) và dự án.
    static func clearTemporaryFiles() {
        let fm = FileManager.default
        let tmp = fm.temporaryDirectory
        guard let items = try? fm.contentsOfDirectory(at: tmp, includingPropertiesForKeys: nil) else { return }
        for url in items { try? fm.removeItem(at: url) }
    }

    var body: some Scene {
        WindowGroup {
            MainView()
                .environmentObject(project)
                .environmentObject(engine)
                .environmentObject(keys)
                .environmentObject(media)
                .preferredColorScheme(.light)
                .tint(Theme.primary)
        }
    }
}
