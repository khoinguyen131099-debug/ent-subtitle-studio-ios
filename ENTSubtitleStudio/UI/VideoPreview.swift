// Xem video kèm phụ đề đang dịch (như preview.py): chạm một dòng để nhảy tới đoạn đó.
import SwiftUI
import AVKit

@MainActor
final class PlayerModel: ObservableObject {
    @Published private(set) var url: URL? = nil
    @Published var time: Double = 0
    let player = AVPlayer()
    private var observer: Any?
    private var scopedURL: URL?

    func open(_ url: URL) {
        close()
        if url.startAccessingSecurityScopedResource() { scopedURL = url }
        player.replaceCurrentItem(with: AVPlayerItem(url: url))
        self.url = url
        observer = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.2, preferredTimescale: 600), queue: .main) { [weak self] t in
            Task { @MainActor in self?.time = t.seconds }
        }
    }

    func seek(_ seconds: Double) {
        player.seek(to: CMTime(seconds: seconds, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
    }

    func close() {
        player.pause()
        if let o = observer { player.removeTimeObserver(o) }
        observer = nil
        player.replaceCurrentItem(with: nil)
        scopedURL?.stopAccessingSecurityScopedResource()
        scopedURL = nil
        url = nil
        time = 0
    }
}

struct VideoPreview: View {
    @EnvironmentObject var project: ProjectModel
    @ObservedObject var player: PlayerModel
    @State private var showTranslation = true

    private var currentText: String {
        let t = player.time
        guard let e = project.doc.entries.first(where: { e in
            guard let s = e.startSeconds, let end = e.endSeconds else { return false }
            return s <= t && t <= end
        }) else { return "" }
        return showTranslation && e.hasTranslation ? e.translatedText : e.originalText
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            VideoPlayer(player: player.player)
            if !currentText.isEmpty {
                Text(currentText)
                    .font(.system(size: 17, weight: .semibold))
                    .multilineTextAlignment(.center)
                    .foregroundColor(.white)
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .background(RoundedRectangle(cornerRadius: 6).fill(Color.black.opacity(0.6)))
                    .padding(.bottom, 48)
                    .allowsHitTesting(false)
            }
        }
        .overlay(alignment: .topTrailing) {
            Picker("", selection: $showTranslation) {
                Text("Tiếng Việt").tag(true)
                Text("Tiếng Anh").tag(false)
            }
            .pickerStyle(.segmented).frame(width: 190).padding(8)
        }
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }
}
