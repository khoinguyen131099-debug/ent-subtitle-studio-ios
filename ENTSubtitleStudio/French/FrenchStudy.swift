// Chuỗi ngày học và nhắc học của mục 8.
// Mỗi lần học (ôn thẻ, nghe chép, luyện nói, chia động từ, tự luyện, mở bài) ghi một ngày học.
// Nhắc học hằng ngày chỉ gửi vào ngày chưa học; nhắc ôn trước buổi học trên lớp (mặc định thứ Năm 14:30).
import Foundation
import SwiftUI
import UserNotifications

@MainActor
final class FrenchStudy: ObservableObject {
    static let shared = FrenchStudy()

    @Published private(set) var days: Set<String> = []
    @Published private(set) var todayCount = 0

    @Published var dailyOn: Bool { didSet { save("french.remind.daily", dailyOn) } }
    @Published var dailyMinute: Int { didSet { save("french.remind.dailyMin", dailyMinute) } }
    @Published var classOn: Bool { didSet { save("french.remind.class", classOn) } }
    /// 1 = Chủ nhật … 5 = thứ Năm … 7 = thứ Bảy (như Calendar của Apple)
    @Published var classWeekday: Int { didSet { save("french.class.weekday", classWeekday) } }
    @Published var classMinute: Int { didSet { save("french.class.min", classMinute) } }
    @Published var denied = false

    private let daysKey = "french.study.days"
    private let countKey = "french.study.count"

    private init() {
        dailyOn = false; dailyMinute = 20 * 60; classOn = false; classWeekday = 5; classMinute = 14 * 60 + 30
        reload()
    }

    /// Đọc lại từ UserDefaults (sau khi nạp tiến độ từ máy khác).
    func reload() {
        let d = UserDefaults.standard
        quiet = true
        dailyOn = d.bool(forKey: "french.remind.daily")
        dailyMinute = d.object(forKey: "french.remind.dailyMin") as? Int ?? 20 * 60
        classOn = d.bool(forKey: "french.remind.class")
        classWeekday = d.object(forKey: "french.class.weekday") as? Int ?? 5
        classMinute = d.object(forKey: "french.class.min") as? Int ?? 14 * 60 + 30
        quiet = false
        days = Set(UserDefaults.standard.stringArray(forKey: daysKey) ?? [])
        let c = UserDefaults.standard.dictionary(forKey: countKey) as? [String: Int] ?? [:]
        todayCount = c[Self.key(Date())] ?? 0
    }

    private var quiet = false
    private func save(_ k: String, _ v: Any) {
        if quiet { return }
        UserDefaults.standard.set(v, forKey: k)
        reschedule()
    }

    nonisolated static func key(_ d: Date) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: d)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    var studiedToday: Bool { days.contains(Self.key(Date())) }

    /// Số ngày học liền nhau tính tới hôm nay (hoặc tới hôm qua nếu hôm nay chưa học).
    var streak: Int {
        var d = Date()
        if !days.contains(Self.key(d)) { d = Calendar.current.date(byAdding: .day, value: -1, to: d) ?? d }
        var n = 0
        while days.contains(Self.key(d)) {
            n += 1
            d = Calendar.current.date(byAdding: .day, value: -1, to: d) ?? d
        }
        return n
    }

    var best: Int {
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; f.calendar = Calendar(identifier: .gregorian)
        let sorted = days.compactMap { f.date(from: $0) }.sorted()
        var best = 0, run = 0
        var prev: Date?
        for d in sorted {
            if let p = prev, Calendar.current.dateComponents([.day], from: p, to: d).day == 1 { run += 1 } else { run = 1 }
            best = max(best, run)
            prev = d
        }
        return best
    }

    /// 7 ngày gần nhất, cũ trước: (nhãn thứ, đã học)
    var week: [(String, Bool)] {
        let names = ["CN", "T2", "T3", "T4", "T5", "T6", "T7"]
        return (0..<7).reversed().map { back in
            let d = Calendar.current.date(byAdding: .day, value: -back, to: Date()) ?? Date()
            let wd = Calendar.current.component(.weekday, from: d)
            return (names[wd - 1], days.contains(Self.key(d)))
        }
    }

    /// Ghi nhận một lần học hôm nay.
    func mark(_ n: Int = 1) {
        let k = Self.key(Date())
        let wasToday = days.contains(k)
        days.insert(k)
        UserDefaults.standard.set(Array(days), forKey: daysKey)
        var c = UserDefaults.standard.dictionary(forKey: countKey) as? [String: Int] ?? [:]
        c[k] = (c[k] ?? 0) + n
        // Chỉ giữ 60 ngày gần nhất cho gọn.
        if c.count > 60 { for old in c.keys.sorted().dropLast(60) { c.removeValue(forKey: old) } }
        UserDefaults.standard.set(c, forKey: countKey)
        todayCount = c[k] ?? 0
        if !wasToday { reschedule() }
    }

    // MARK: Nhắc

    enum Kind { case daily, klass }

    /// Bật nhắc: xin quyền gửi thông báo lần đầu.
    func enable(_ which: Kind) {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { ok, _ in
            Task { @MainActor in
                let s = FrenchStudy.shared
                s.denied = !ok
                guard ok else { return }
                switch which {
                case .daily: s.dailyOn = true
                case .klass: s.classOn = true
                }
            }
        }
    }

    nonisolated static func timeText(_ minutes: Int) -> String {
        String(format: "%02d:%02d", minutes / 60, minutes % 60)
    }

    nonisolated static let weekdayNames = ["Chủ nhật", "thứ Hai", "thứ Ba", "thứ Tư", "thứ Năm", "thứ Sáu", "thứ Bảy"]

    /// Đặt lại toàn bộ lời nhắc cho 14 ngày tới.
    func reschedule() {
        let center = UNUserNotificationCenter.current()
        let dailyOn = self.dailyOn, dailyMinute = self.dailyMinute
        let classOn = self.classOn, classWeekday = self.classWeekday, classMinute = self.classMinute
        let studiedToday = self.studiedToday
        let streak = self.streak
        let due = FrenchCards.shared.dueCount
        center.getPendingNotificationRequests { reqs in
            let old = reqs.map(\.identifier).filter { $0.hasPrefix("french.") }
            center.removePendingNotificationRequests(withIdentifiers: old)
            let cal = Calendar.current
            let now = Date()
            if dailyOn {
                for back in 0..<14 {
                    guard let day = cal.date(byAdding: .day, value: back, to: now) else { continue }
                    if back == 0 && studiedToday { continue }
                    var c = cal.dateComponents([.year, .month, .day], from: day)
                    c.hour = dailyMinute / 60; c.minute = dailyMinute % 60
                    guard let when = cal.date(from: c), when > now else { continue }
                    let body: String
                    if back == 0 && streak > 0 {
                        body = "Bạn đang có chuỗi \(streak) ngày học. Ôn 5 phút để giữ chuỗi nhé."
                    } else if back == 0 && due > 0 {
                        body = "Có \(due) thẻ từ vựng đến hạn ôn hôm nay."
                    } else {
                        body = "Dành 5 phút ôn từ vựng và nghe lại một đoạn thoại nhé."
                    }
                    Self.add(center, id: "french.daily.\(back)", title: "Học tiếng Pháp hôm nay", body: body, at: c)
                }
            }
            if classOn {
                // Tối hôm trước buổi học lúc 20:00 và 2 tiếng trước giờ học.
                for back in 0..<14 {
                    guard let day = cal.date(byAdding: .day, value: back, to: now),
                          cal.component(.weekday, from: day) == classWeekday else { continue }
                    var c = cal.dateComponents([.year, .month, .day], from: day)
                    let before = max(0, classMinute - 120)
                    c.hour = before / 60; c.minute = before % 60
                    if let w = cal.date(from: c), w > now {
                        Self.add(center, id: "french.class.\(back).a", title: "Hôm nay có lớp tiếng Pháp lúc \(Self.timeText(classMinute))",
                                 body: "Ôn nhanh thẻ từ và chia động từ 10 phút trước khi lên lớp nhé.", at: c)
                    }
                    if let eve = cal.date(byAdding: .day, value: -1, to: day) {
                        var e = cal.dateComponents([.year, .month, .day], from: eve)
                        e.hour = 20; e.minute = 0
                        if let w = cal.date(from: e), w > now {
                            Self.add(center, id: "french.class.\(back).b", title: "Mai có lớp tiếng Pháp",
                                     body: "Tối nay ôn lại từ vựng và nghe lại bài gần nhất để mai theo lớp dễ hơn.", at: e)
                        }
                    }
                }
            }
        }
    }

    nonisolated private static func add(_ center: UNUserNotificationCenter, id: String, title: String, body: String, at c: DateComponents) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        content.userInfo = ["frenchTool": "cards"]
        let trig = UNCalendarNotificationTrigger(dateMatching: c, repeats: false)
        center.add(UNNotificationRequest(identifier: id, content: content, trigger: trig))
    }
}
