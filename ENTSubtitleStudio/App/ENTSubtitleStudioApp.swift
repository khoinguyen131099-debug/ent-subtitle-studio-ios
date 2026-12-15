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
        #if DEBUG
        SelfTest.runIfRequested()
        #endif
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
