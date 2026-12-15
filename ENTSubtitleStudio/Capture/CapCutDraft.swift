// Lấy phụ đề từ project CapCut/Jianying (viết lại theo media/capcut_import.py). Chỉ ĐỌC draft_content.json.
// Trên iPad: chép tệp draft_content.json (hoặc draft_info.json) từ máy tính vào app Tệp rồi mở ở bước 1.
import Foundation

enum CapCutDraft {
    static let maxBytes = 100 * 1024 * 1024

    private static func text(of material: [String: Any]) -> String {
        guard let raw = material["content"] as? String else { return "" }
        if let data = raw.data(using: .utf8),
           let obj = try? JSONSerialization.jsonObject(with: data) {
            if let dict = obj as? [String: Any] {
                if let t = dict["text"] as? String { return t }
                return ""
            }
        }
        return raw
    }

    private static func number(_ v: Any?) -> Double? {
        if let n = v as? NSNumber { return n.doubleValue }
        if let s = v as? String { return Double(s) }
        return nil
    }

    static func cues(from data: Data) throws -> [Cue] {
        if data.count > maxBytes { throw AudioError.message("Tệp project quá lớn.") }
        var bytes = data
        if bytes.starts(with: [0xEF, 0xBB, 0xBF]) { bytes = bytes.dropFirst(3) }
        let bad = AudioError.message("Không đọc được project (tệp bị mã hóa hoặc định dạng khác). Hãy chọn tệp draft_content.json.")
        guard let doc = (try? JSONSerialization.jsonObject(with: Data(bytes))) as? [String: Any],
              let materials = doc["materials"] as? [String: Any],
              let textList = materials["texts"] as? [[String: Any]],
              let tracks = doc["tracks"] as? [[String: Any]] else { throw bad }
        var texts: [String: String] = [:]
        for m in textList {
            if let id = m["id"] as? String { texts[id] = text(of: m) }
        }
        var out: [Cue] = []
        for track in tracks where (track["type"] as? String) == "text" {
            for seg in track["segments"] as? [[String: Any]] ?? [] {
                guard let range = seg["target_timerange"] as? [String: Any],
                      let start = number(range["start"]), let dur = number(range["duration"]) else { continue }
                let id = seg["material_id"] as? String ?? ""
                let lines = (texts[id] ?? "").components(separatedBy: .newlines)
                    .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
                if !lines.isEmpty {
                    out.append(Cue(start: start / 1e6, end: (start + dur) / 1e6, text: lines.joined(separator: "\n")))
                }
            }
        }
        if out.isEmpty { throw AudioError.message("Project không có phụ đề.") }
        return out.sorted { ($0.start, $0.end) < ($1.start, $1.end) }
    }
}
