// Xem video kèm phụ đề đang dịch (như preview.py): chạm một dòng để nhảy tới đoạn đó.
import SwiftUI
import AVKit

@MainActor
final class PlayerModel: ObservableObject {
    @Published private(set) var url: URL? = nil
    @Published var time: Double = 0
    /// Giây đang chờ nhảy tới (bản ghép chưa sẵn sàng); khi còn chờ thì đồng hồ không bị kéo về 0.
    private(set) var targetTime: Double? = nil
    let player = AVPlayer()
    private var observer: Any?
    private var scopedURL: URL?

    func open(_ url: URL) {
        close()
        if url.startAccessingSecurityScopedResource() { scopedURL = url }
        attach(AVPlayerItem(url: url), url: url)
    }

    /// Phát một bản ghép sẵn (video + giọng đọc) thay cho tệp video; url chỉ để biết đang mở video nào.
    func open(item: AVPlayerItem, url: URL, at seconds: Double = 0) {
        close()
        let target = CMTime(seconds: max(0, seconds), preferredTimescale: 600)
        if seconds > 0 {
            // Đặt chỗ bắt đầu ngay trên bản ghép (được nhận cả khi chưa sẵn sàng phát).
            item.seek(to: target, toleranceBefore: .zero, toleranceAfter: .zero) { done in
                PlayerModel.debug("seek sớm xong=\(done)")
            }
        }
        attach(item, url: url)
        guard seconds > 0 else { return }
        targetTime = seconds
        time = seconds
        // Dự phòng: khi bản ghép sẵn sàng mà vẫn đứng ở đầu thì nhảy lại.
        readyObserver = item.observe(\.status, options: [.new]) { [weak self] it, _ in
            PlayerModel.debug("trạng thái=\(it.status.rawValue)")
            guard it.status == .readyToPlay else { return }
            Task { @MainActor in
                guard let self, self.player.currentItem === it, self.readyObserver != nil else { return }
                self.readyObserver = nil
                let now = it.currentTime().seconds
                PlayerModel.debug("sẵn sàng, đang ở \(now)")
                if abs(now - seconds) > 0.3 {
                    self.player.seek(to: target, toleranceBefore: .zero, toleranceAfter: .zero) { _ in
                        Task { @MainActor in if self.player.currentItem === it { self.targetTime = nil } }
                    }
                } else {
                    self.targetTime = nil
                }
                self.time = seconds
            }
        }
    }

    nonisolated static func debug(_ line: String) {
        #if DEBUG
        let url = AppPaths.documents.appendingPathComponent("xem-thu.log")
        let data = Data((line + "\n").utf8)
        if let h = try? FileHandle(forWritingTo: url) { h.seekToEndOfFile(); h.write(data); try? h.close() }
        else { try? data.write(to: url) }
        #endif
    }
    private var readyObserver: NSKeyValueObservation?

    private func attach(_ item: AVPlayerItem, url: URL) {
        player.replaceCurrentItem(with: item)
        self.url = url
        observer = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.2, preferredTimescale: 600), queue: .main) { [weak self] t in
            Task { @MainActor in
                guard let self else { return }
                if let g = self.targetTime {
                    // Còn chờ nhảy tới giây đã chọn: chỉ nhận khi đã tới gần đó.
                    guard abs(t.seconds - g) < 0.5 else { return }
                    self.targetTime = nil
                }
                self.time = t.seconds
            }
        }
    }

    func seek(_ seconds: Double) {
        targetTime = nil
        player.seek(to: CMTime(seconds: seconds, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
    }

    /// Tua lùi (âm) hoặc tua tới (dương) vài giây.
    func skip(by d: Double) {
        guard let item = player.currentItem else { return }
        var t = player.currentTime().seconds
        if !t.isFinite { t = time }
        var target = max(0, t + d)
        let dur = item.duration.seconds
        if dur.isFinite && dur > 0 { target = min(target, max(0, dur - 0.05)) }
        time = target
        seek(target)
    }

    func close() {
        readyObserver = nil
        targetTime = nil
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

    private var currentText: String { text(at: player.time) }

    private func text(at t: Double) -> String {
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
        .overlay(alignment: .topLeading) { SkipButtons(player: player, fullScreenText: { t in text(at: t) }) }
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }
}

/// Hai nút tua lùi, tua tới 5 giây đặt trên góc video.
struct SkipButtons: View {
    @ObservedObject var player: PlayerModel
    /// Chữ phụ đề ở giây t khi xem toàn màn hình (nil thì không có nút toàn màn hình).
    var fullScreenText: ((Double) -> String)? = nil
    var body: some View {
        HStack(spacing: 8) {
            button("gobackward.5", "Tua lùi 5 giây", -5)
            button("goforward.5", "Tua tới 5 giây", 5)
            if let fullScreenText {
                Button { PlayerFullScreen.present(player, cueText: fullScreenText) } label: {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundColor(.white)
                        .frame(width: 40, height: 40)
                        .background(Circle().fill(Color.black.opacity(0.45)))
                        .overlay(Circle().strokeBorder(Color.white.opacity(0.35), lineWidth: 0.8))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Xem toàn màn hình")
            }
        }
        .padding(8)
        .opacity(player.url == nil ? 0 : 1)
    }

    private func button(_ icon: String, _ label: String, _ d: Double) -> some View {
        Button { player.skip(by: d) } label: {
            Image(systemName: icon)
                .font(.system(size: 18, weight: .semibold))
                .foregroundColor(.white)
                .frame(width: 40, height: 40)
                .background(Circle().fill(Color.black.opacity(0.45)))
                .overlay(Circle().strokeBorder(Color.white.opacity(0.35), lineWidth: 0.8))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}
