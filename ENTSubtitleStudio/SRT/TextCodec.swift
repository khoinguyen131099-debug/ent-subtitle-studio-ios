// Giải mã/mã hóa văn bản KHÔNG chuẩn hóa gì, để xuất lại đúng từng byte như bản Windows.
// Tự viết bằng bộ giải mã của thư viện chuẩn Swift (nghiêm ngặt: byte sai -> nil).
import Foundation

enum TextCodec: String, Codable, CaseIterable {
    case utf8 = "utf-8"
    case utf16le = "utf-16-le"
    case utf16be = "utf-16-be"
    case utf32le = "utf-32-le"
    case utf32be = "utf-32-be"
    case cp1258
    case cp1252
    case latin1 = "latin-1"

    // MARK: giải mã

    func decode(_ bytes: [UInt8]) -> String? {
        switch self {
        case .utf8:
            return TextCodec.decodeUTF8(bytes)
        case .utf16le, .utf16be:
            guard bytes.count % 2 == 0 else { return nil }
            var units: [UInt16] = []
            units.reserveCapacity(bytes.count / 2)
            var i = 0
            while i < bytes.count {
                let a = UInt16(bytes[i]), b = UInt16(bytes[i + 1])
                units.append(self == .utf16le ? (a | (b << 8)) : ((a << 8) | b))
                i += 2
            }
            var out = String.UnicodeScalarView()
            var it = units.makeIterator()
            var decoder = UTF16()
            while true {
                switch decoder.decode(&it) {
                case .scalarValue(let s): out.append(s)
                case .emptyInput: return String(out)
                case .error: return nil
                }
            }
        case .utf32le, .utf32be:
            guard bytes.count % 4 == 0 else { return nil }
            var out = String.UnicodeScalarView()
            var i = 0
            while i < bytes.count {
                let b0 = UInt32(bytes[i]), b1 = UInt32(bytes[i + 1]), b2 = UInt32(bytes[i + 2]), b3 = UInt32(bytes[i + 3])
                let v = self == .utf32le ? (b0 | b1 << 8 | b2 << 16 | b3 << 24) : (b0 << 24 | b1 << 16 | b2 << 8 | b3)
                guard let s = Unicode.Scalar(v) else { return nil }
                out.append(s)
                i += 4
            }
            return String(out)
        case .cp1258, .cp1252:
            let table = self == .cp1258 ? CodePages.cp1258 : CodePages.cp1252
            var out = String.UnicodeScalarView()
            for b in bytes {
                if b < 0x80 {
                    out.append(Unicode.Scalar(b))
                } else {
                    let v = table[Int(b) - 0x80]
                    guard v != 0, let s = Unicode.Scalar(v) else { return nil }
                    out.append(s)
                }
            }
            return String(out)
        case .latin1:
            var out = String.UnicodeScalarView()
            for b in bytes { out.append(Unicode.Scalar(b)) }
            return String(out)
        }
    }

    static func decodeUTF8(_ bytes: [UInt8]) -> String? {
        var out = String.UnicodeScalarView()
        var it = bytes.makeIterator()
        var decoder = UTF8()
        while true {
            switch decoder.decode(&it) {
            case .scalarValue(let s): out.append(s)
            case .emptyInput: return String(out)
            case .error: return nil
            }
        }
    }

    // MARK: mã hóa

    /// Mã hóa một ký tự; nil nếu bảng mã không biểu diễn được.
    func encodeScalar(_ s: Unicode.Scalar) -> [UInt8]? {
        switch self {
        case .utf8:
            return Array(String(s).utf8)
        case .utf16le, .utf16be:
            var out: [UInt8] = []
            for u in String(s).utf16 {
                if self == .utf16le { out += [UInt8(u & 0xff), UInt8(u >> 8)] } else { out += [UInt8(u >> 8), UInt8(u & 0xff)] }
            }
            return out
        case .utf32le:
            let v = s.value
            return [UInt8(v & 0xff), UInt8((v >> 8) & 0xff), UInt8((v >> 16) & 0xff), UInt8(v >> 24)]
        case .utf32be:
            let v = s.value
            return [UInt8(v >> 24), UInt8((v >> 16) & 0xff), UInt8((v >> 8) & 0xff), UInt8(v & 0xff)]
        case .latin1:
            return s.value < 0x100 ? [UInt8(s.value)] : nil
        case .cp1258, .cp1252:
            if s.value < 0x80 { return [UInt8(s.value)] }
            let table = self == .cp1258 ? CodePages.cp1258 : CodePages.cp1252
            if let i = table.firstIndex(of: s.value), s.value != 0 { return [UInt8(i + 0x80)] }
            return nil
        }
    }

    /// Ký tự không có sẵn: tách dấu rồi ghép lại tối đa theo bảng mã (ví dụ cp1258: 'ệ' -> 'ê' + dấu nặng tổ hợp).
    private func encodeFallback(_ s: Unicode.Scalar) -> [UInt8]? {
        let parts = Array(String(s).decomposedStringWithCanonicalMapping.unicodeScalars)
        guard var base = parts.first else { return nil }
        var marks = Array(parts.dropFirst())
        var merged = true
        while merged && !marks.isEmpty {
            merged = false
            for (i, m) in marks.enumerated() {
                var view = String.UnicodeScalarView()
                view.append(base)
                view.append(m)
                let cand = Array(String(view).precomposedStringWithCanonicalMapping.unicodeScalars)
                if cand.count == 1, encodeScalar(cand[0]) != nil {
                    base = cand[0]
                    marks.remove(at: i)
                    merged = true
                    break
                }
            }
        }
        var out: [UInt8] = []
        for piece in [base] + marks {
            guard let b = encodeScalar(piece) else { return nil }
            out += b
        }
        return out
    }

    /// Mã hóa cả văn bản. Lỗi: trả về ký tự không biểu diễn được.
    func encode(_ text: String) -> Result<[UInt8], UnencodableError> {
        var out: [UInt8] = []
        out.reserveCapacity(text.unicodeScalars.count)
        for s in text.unicodeScalars {
            if let b = encodeScalar(s) {
                out += b
            } else if let b = encodeFallback(s) {
                out += b
            } else {
                return .failure(UnencodableError(character: String(s), encoding: rawValue))
            }
        }
        return .success(out)
    }
}

struct UnencodableError: Error {
    let character: String
    let encoding: String
}
