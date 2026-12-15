// Làm chậm video chọn lọc (viết lại theo media/timewarp.py của bản Windows).
// Mỗi đoạn (đầu, cuối, hệ số) tính theo giây của video GỐC; hệ số 1.2 = đoạn đó dài ra 1,2 lần (phát ở 0,83×).
// Các đoạn không chồng nhau và xếp theo thời gian.
import Foundation

struct Warp: Hashable {
    let start: Double
    let end: Double
    let factor: Double
}

enum TimeWarp {
    /// Giây trên video gốc → giây trên video đã làm chậm.
    static func time(_ t: Double, _ warps: [Warp]) -> Double {
        var out = t
        for w in warps {
            out += (w.factor - 1) * min(max(t - w.start, 0), w.end - w.start)
        }
        return out
    }

    /// Đổi mốc phụ đề theo video đã làm chậm; chữ giữ nguyên.
    static func cues(_ cues: [Cue], _ warps: [Warp]) -> [Cue] {
        guard !warps.isEmpty else { return cues }
        return cues.map { c in
            var n = c
            n.start = time(c.start, warps)
            n.end = time(c.end, warps)
            return n
        }
    }

    /// Tệp ghi nhịp đi kèm tệp giọng (cùng định dạng với bản Windows: "<tệp giọng>.timing.json").
    static func sidecar(_ voice: URL) -> URL {
        voice.deletingLastPathComponent().appendingPathComponent(voice.lastPathComponent + ".timing.json")
    }

    /// Ghi cạnh tệp giọng để bước 4 làm chậm đúng chỗ; không có đoạn chậm thì xóa tệp cũ.
    static func save(_ warps: [Warp], for voice: URL) {
        let url = sidecar(voice)
        if warps.isEmpty {
            try? FileManager.default.removeItem(at: url)
            return
        }
        let obj: [String: Any] = ["warps": warps.map { [$0.start, $0.end, $0.factor] }]
        if let data = try? JSONSerialization.data(withJSONObject: obj) {
            try? data.write(to: url, options: .atomic)
        }
    }

    /// Đọc tệp nhịp đi kèm (nếu có). Tệp hỏng hoặc không hợp lệ thì ném lỗi tiếng Việt.
    static func load(for voice: URL) throws -> [Warp] {
        let url = sidecar(voice)
        guard FileManager.default.fileExists(atPath: url.path) else { return [] }
        let data = try Data(contentsOf: url)
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let list = obj["warps"] as? [[Any]] else {
            throw AudioError.message("Tệp nhịp video bị hỏng: \(url.lastPathComponent)")
        }
        var out: [Warp] = []
        var last = 0.0
        for item in list {
            guard item.count == 3,
                  let a = (item[0] as? NSNumber)?.doubleValue,
                  let b = (item[1] as? NSNumber)?.doubleValue,
                  let f = (item[2] as? NSNumber)?.doubleValue,
                  last <= a, a < b, f >= 1, f <= 2 else {
                throw AudioError.message("Tệp nhịp video không hợp lệ: \(url.lastPathComponent)")
            }
            out.append(Warp(start: a, end: b, factor: f))
            last = b
        }
        return out
    }
}
