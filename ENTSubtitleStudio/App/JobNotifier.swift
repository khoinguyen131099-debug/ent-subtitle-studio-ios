// Báo khi việc dài (tạo giọng, xuất video, dịch, làm nhiều video) xong, và giữ app chạy khi tắt màn hình.
// iOS chỉ cho app thường chạy nền khoảng 30 giây. App đã khai báo chế độ âm thanh nền, nên khi bật
// "Chạy tiếp khi tắt màn hình" app phát một luồng âm thanh im lặng để iOS không tạm dừng app.
// Cách này tốn pin hơn, và iOS vẫn có thể dừng app nếu máy nóng hoặc thiếu bộ nhớ.
import Foundation
import UIKit
import AVFoundation
import UserNotifications

@MainActor
final class JobNotifier: ObservableObject {
    static let shared = JobNotifier()
    private let d = UserDefaults.standard

    @Published var notify: Bool { didSet { d.set(notify, forKey: "job.notify") } }
    @Published var keepAlive: Bool { didSet { d.set(keepAlive, forKey: "job.keepAlive"); refreshKeepAlive() } }
    /// Đang chạy làm nhiều video: các bước con không báo riêng, chỉ báo khi xong cả lượt.
    var quiet = false

    private var active: [String: Int] = [:]
    private var engine: AVAudioEngine? = nil
    private var player: AVAudioPlayerNode? = nil
    private var observers: [NSObjectProtocol] = []

    private init() {
        notify = d.object(forKey: "job.notify") as? Bool ?? true
        keepAlive = d.object(forKey: "job.keepAlive") as? Bool ?? true
        let nc = NotificationCenter.default
        observers.append(nc.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { _ in
            Task { @MainActor in JobNotifier.shared.enteredBackground() }
        })
        observers.append(nc.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { n in
            let ended = (n.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt) == AVAudioSession.InterruptionType.ended.rawValue
            Task { @MainActor in if ended { JobNotifier.shared.restartSilence() } }
        })
    }

    var running: Bool { active.values.contains { $0 > 0 } }

    /// Gọi khi bắt đầu một việc dài. kind dùng để ghép cặp với finish.
    func begin(_ kind: String) {
        active[kind, default: 0] += 1
        if notify { requestPermission() }
        refreshKeepAlive()
    }

    /// Gọi khi việc kết thúc. title nil = không báo (bị dừng theo yêu cầu).
    func finish(_ kind: String, title: String?, body: String = "", force: Bool = false) {
        active[kind] = max(0, (active[kind] ?? 0) - 1)
        refreshKeepAlive()
        guard let title, notify, force || !quiet else { return }
        post(title: title, body: body)
    }

    func post(title: String, body: String) {
        // Đang mở app thì đã thấy trên màn hình; chỉ báo khi app ở nền hoặc màn hình tắt.
        guard UIApplication.shared.applicationState != .active else { return }
        let c = UNMutableNotificationContent()
        c.title = title
        c.body = body
        c.sound = .default
        let r = UNNotificationRequest(identifier: UUID().uuidString, content: c, trigger: nil)
        UNUserNotificationCenter.current().add(r)
    }

    private var asked = false
    private func requestPermission() {
        guard !asked else { return }
        asked = true
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    private func enteredBackground() {
        guard running, !keepAlive, notify else { return }
        post(title: "Việc đang chạy sẽ tạm dừng",
             body: "iOS chỉ cho app chạy nền khoảng 30 giây. Mở lại ENT Subtitle Studio để làm tiếp, hoặc bật \"Chạy tiếp khi tắt màn hình\".")
    }

    // MARK: âm thanh im lặng giữ app chạy nền

    private func refreshKeepAlive() {
        if running && keepAlive { startSilence() } else { stopSilence() }
    }

    private func restartSilence() {
        guard engine != nil else { return }
        stopSilence()
        refreshKeepAlive()
    }

    private func startSilence() {
        guard engine == nil else { return }
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
            try session.setActive(true)
        } catch { return }
        let e = AVAudioEngine()
        let p = AVAudioPlayerNode()
        guard let format = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 1),
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 44100) else { return }
        buffer.frameLength = 44100   // một giây im lặng (bộ đệm mới đã toàn số 0), phát lặp
        e.attach(p)
        e.connect(p, to: e.mainMixerNode, format: format)
        e.mainMixerNode.outputVolume = 0
        do { try e.start() } catch { return }
        p.scheduleBuffer(buffer, at: nil, options: .loops)
        p.play()
        engine = e
        player = p
    }

    private func stopSilence() {
        guard let e = engine else { return }
        player?.stop()
        e.stop()
        engine = nil
        player = nil
    }
}
