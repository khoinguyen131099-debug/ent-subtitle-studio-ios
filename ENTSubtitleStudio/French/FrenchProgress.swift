// Toàn bộ tiến độ học của mục 8 gom vào một tệp JSON, để chép sang máy khác (iPhone ↔ iPad).
// Gồm: mọi khóa UserDefaults bắt đầu bằng "french." (thẻ ôn, chuỗi ngày, nhắc học, điểm tự luyện,
// bài đang học, giao diện sáng/tối) và localStorage "french-a1*" của trang học (bước đã xong, sổ lỗi, từ của tôi).
import Foundation

@MainActor
enum FrenchProgress {
    static let version = 1
    /// Khóa chỉ dùng cho máy này, không chép sang máy khác.
    private static let localOnly: Set<String> = ["french.bannerLater"]

    /// Tiến độ hiện tại dạng JSON.
    static func exportData() async -> Data? {
        var prefs: [String: Any] = [:]
        for (k, v) in UserDefaults.standard.dictionaryRepresentation() where k.hasPrefix("french.") && !localOnly.contains(k) {
            if let d = v as? Data { prefs[k] = ["__data": d.base64EncodedString()] } else if JSONSerialization.isValidJSONObject([v]) { prefs[k] = v }
        }
        var web: [String: String] = [:]
        let js = "(function(){var o={};for(var i=0;i<localStorage.length;i++){var k=localStorage.key(i);if(k.indexOf('french-a1')===0)o[k]=localStorage.getItem(k);}return JSON.stringify(o);})()"
        if let s = await FrenchWeb.shared.evaluate(js) as? String,
           let o = try? JSONSerialization.jsonObject(with: Data(s.utf8)) as? [String: String] { web = o }
        let all: [String: Any] = ["version": version, "saved": Date().timeIntervalSince1970, "prefs": prefs, "web": web]
        return try? JSONSerialization.data(withJSONObject: all, options: [.sortedKeys])
    }

    /// Nạp tiến độ từ tệp (ghi đè tiến độ trên máy này).
    static func importData(_ data: Data) async -> Bool {
        guard let all = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return false }
        for (k, v) in (all["prefs"] as? [String: Any]) ?? [:] where k.hasPrefix("french.") && !localOnly.contains(k) {
            if let d = v as? [String: Any], let b = d["__data"] as? String, let raw = Data(base64Encoded: b) {
                UserDefaults.standard.set(raw, forKey: k)
            } else {
                UserDefaults.standard.set(v, forKey: k)
            }
        }
        if let web = all["web"] as? [String: String], !web.isEmpty,
           let j = try? JSONSerialization.data(withJSONObject: web), let s = String(data: j, encoding: .utf8) {
            _ = await FrenchWeb.shared.evaluate("(function(o){for(var k in o){if(k.indexOf('french-a1')===0)localStorage.setItem(k,o[k]);}return 1;})(\(s))")
        }
        FrenchCards.shared.reload()
        FrenchStudy.shared.reload()
        FrenchStudy.shared.reschedule()
        FrenchNav.shared.refresh()
        return true
    }
}
