// Điểm vào của app.
import SwiftUI

/// Chiều màn hình app cho phép. Bình thường theo Info.plist; lúc xem video toàn màn hình
/// trên iPhone thì chỉ cho nằm ngang để iOS chịu xoay.
final class AppDelegate: NSObject, UIApplicationDelegate {
    static var orientationLock: UIInterfaceOrientationMask? = nil

    func application(_ application: UIApplication,
                     supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        if let m = Self.orientationLock { return m }
        return UIDevice.current.userInterfaceIdiom == .pad ? .all : .allButUpsideDown
    }
}

@main
struct ENTSubtitleStudioApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var project = ProjectModel()
    @StateObject private var engine = TranslationEngine()
    @StateObject private var keys = KeyStore.shared
    @StateObject private var media = MediaStore()

    init() {
        GlossaryStore.installBundled()
        ENTSubtitleStudioApp.clearTemporaryFiles()
        #if DEBUG
        PlayerModel.debug("khởi động app")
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

    @StateObject private var look = AppLook.shared
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            MainView()
                .environmentObject(project)
                .environmentObject(engine)
                .environmentObject(keys)
                .environmentObject(media)
                // Giao diện app luôn sáng như cũ; chỉ thanh trạng thái theo AppLook (tối ở mục 7, mục 8).
                .environment(\.colorScheme, .light)
                .preferredColorScheme(look.dark ? .dark : .light)
                .tint(Theme.primary)
        }
        // Đồng bộ tiến độ tiếng Pháp (nếu đã chọn thư mục): lấy bản mới khi mở app, ghi khi rời app.
        .onChange(of: phase) { p in
            if p == .active { Task { await FrenchSync.shared.sync(reason: .open) } }
            if p == .background { Task { await FrenchSync.shared.sync(reason: .leave) } }
        }
    }
}
