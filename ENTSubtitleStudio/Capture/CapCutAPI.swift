// Phần chung để gọi máy chủ CapCut (nhận dạng giọng nói và đọc chữ), viết lại theo capcut_srt và capcut_tts
// của bản Windows. Đây là cách gọi không chính thức: CapCut có thể đổi bất cứ lúc nào.
import Foundation
import CryptoKit
import Security

enum CapCutError: LocalizedError {
    case message(String)
    case transient(String)
    var errorDescription: String? {
        switch self {
        case .message(let m), .transient(let m): return m
        }
    }
    var isTransient: Bool {
        if case .transient = self { return true }
        return false
    }
}

struct CapCutDevice {
    var values: [String: String]

    static func random() -> CapCutDevice {
        var v: [String: String] = [
            "aid": "359289", "app_name": "CapCut", "appvr": "8.7.0", "version_name": "8.7.0", "version_code": "8.7.0",
            "channel": "capcutpc_google", "device_platform": "mac", "device_type": "MacBookPro17,4",
            "device_brand": "MacBookPro17,4", "os_version": "15.7.4", "pf": "3",
            "region": "VN", "loc": "VN", "lan": "vi-VN",
        ]
        var digits = ""
        for _ in 0..<20 { digits += String(Int.random(in: 0...9)) }
        v["device_id"] = digits
        v["iid"] = digits
        v["tdid"] = digits
        return CapCutDevice(values: v)
    }

    subscript(_ key: String) -> String { values[key] ?? "" }
}

enum CapCut {
    static let baseURL = "https://editor-api-sg.capcutapi.com"
    static let userAgent = "Cronet/TTNetVersion:1d7cc3b1 2025-07-16 QuicVersion:52c2b40d 2025-04-03"
    static let vodRegion = "sdwdmwlll"
    static let vodService = "vod"

    static let succeeded: Set<String> = ["success", "succeed", "succeeded", "completed", "done"]
    static let failed: Set<String> = ["fail", "failed", "failure", "error", "cancelled", "canceled", "rejected", "expired"]

    // MARK: băm và ký

    static func md5Hex(_ data: Data) -> String {
        Insecure.MD5.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    static func md5Hex(_ text: String) -> String { md5Hex(Data(text.utf8)) }

    static func sha256Hex(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    static func hmac(_ key: Data, _ message: String) -> Data {
        Data(HMAC<SHA256>.authenticationCode(for: Data(message.utf8), using: SymmetricKey(data: key)))
    }

    static func traceID() -> String {
        let seed = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
        return "00-\(seed)-\(String(seed.prefix(16)))-01"
    }

    /// JSON gọn như json.dumps(..., separators=(",", ":"), ensure_ascii=False), giữ thứ tự khóa đã cho.
    static func compactJSON(_ value: Any) -> String {
        if let s = value as? String { return quoted(s) }
        if let b = value as? Bool { return b ? "true" : "false" }
        if let i = value as? Int { return String(i) }
        if let d = value as? Double {
            if d == d.rounded() && abs(d) < 1e15 { return String(format: "%.1f", d) }
            return String(d)
        }
        if let pairs = value as? [(String, Any)] {
            return "{" + pairs.map { quoted($0.0) + ":" + compactJSON($0.1) }.joined(separator: ",") + "}"
        }
        if let dict = value as? [String: Any] {
            return "{" + dict.keys.sorted().map { quoted($0) + ":" + compactJSON(dict[$0]!) }.joined(separator: ",") + "}"
        }
        if let arr = value as? [Any] {
            return "[" + arr.map { compactJSON($0) }.joined(separator: ",") + "]"
        }
        return "null"
    }

    private static func quoted(_ s: String) -> String {
        var out = "\""
        for u in s.unicodeScalars {
            switch u {
            case "\"": out += "\\\""
            case "\\": out += "\\\\"
            case "\n": out += "\\n"
            case "\r": out += "\\r"
            case "\t": out += "\\t"
            default:
                if u.value < 0x20 { out += String(format: "\\u%04x", u.value) } else { out.unicodeScalars.append(u) }
            }
        }
        return out + "\""
    }

    static func query(_ device: CapCutDevice, includeRegion: Bool = true, babi: [(String, Any)]? = nil) -> [URLQueryItem] {
        var items: [URLQueryItem] = []
        for key in ["app_name", "device_type", "os_version", "channel", "version_name", "device_brand", "device_id",
                    "iid", "version_code", "device_platform", "aid"] {
            items.append(URLQueryItem(name: key, value: device[key]))
        }
        if includeRegion { items.append(URLQueryItem(name: "region", value: device["region"])) }
        if let b = babi { items.append(URLQueryItem(name: "babi_param", value: compactJSON(b))) }
        return items
    }

    static func url(_ path: String, _ items: [URLQueryItem]) -> URL {
        var comps = URLComponents(string: baseURL + path)!
        comps.queryItems = items
        // "+" trong giá trị phải được mã hóa (máy chủ đọc "+" là dấu cách).
        comps.percentEncodedQuery = comps.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        return comps.url!
    }

    static func headers(_ device: CapCutDevice, url: URL, body: String, appid: Bool) -> [String: String] {
        let now = String(Int(Date().timeIntervalSince1970))
        let path = url.absoluteString.components(separatedBy: "?")[0]
        let tail = String(path.suffix(7))
        let sign = md5Hex("9e2c|\(tail)|\(device["pf"])|\(device["appvr"])|\(now)|\(device["tdid"])|11ac")
        var h: [String: String] = [
            "content-type": "application/json", "appvr": device["appvr"], "ch": device["channel"], "device-time": now,
            "lan": device["lan"], "loc": device["loc"], "pf": device["pf"], "sign-ver": "1", "tdid": device["tdid"],
            "x-ss-stub": md5Hex(body), "x-ss-dp": device["aid"], "x-khronos": now, "x-tt-trace-id": traceID(),
            "user-agent": userAgent, "sign": sign,
        ]
        if appid {
            h["app-sdk-version"] = device["appvr"]
            h["appid"] = device["aid"]
        }
        return h
    }

    // MARK: gửi yêu cầu

    static let session: URLSession = {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 120
        cfg.timeoutIntervalForResource = 1800
        return URLSession(configuration: cfg)
    }()

    static func send(_ request: URLRequest, stage: String) async throws -> (Data, Int) {
        do {
            let (data, resp) = try await session.data(for: request)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            if [408, 429, 500, 502, 503, 504].contains(code) {
                throw CapCutError.transient("CapCut \(stage): máy chủ bận (HTTP \(code))")
            }
            if code >= 400 { throw CapCutError.message("CapCut \(stage): HTTP \(code)") }
            return (data, code)
        } catch let e as CapCutError {
            throw e
        } catch is CancellationError {
            throw CancellationError()
        } catch let e as URLError where e.code == .cancelled {
            throw CancellationError()
        } catch {
            throw CapCutError.transient("CapCut \(stage): lỗi mạng (\(error.localizedDescription))")
        }
    }

    /// Đọc JSON và kiểm tra "ret" như checked_json của bản Windows.
    static func checked(_ data: Data, stage: String) throws -> [String: Any] {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw CapCutError.message("CapCut \(stage): phản hồi không phải JSON")
        }
        if let ret = obj["ret"] {
            let text = "\(ret)"
            if !(text == "0" || text == "" || text == "0.0" || ret is NSNull) {
                let msg = (obj["errmsg"] as? String) ?? (obj["message"] as? String) ?? ""
                let detail = "CapCut \(stage): ret=\(text) \(msg.prefix(160))"
                if text == "3100" { throw CapCutError.transient(detail) }
                throw CapCutError.message(detail)
            }
        }
        return obj
    }

    static func post(_ device: CapCutDevice, path: String, body: [(String, Any)], includeRegion: Bool = true,
                     babi: [(String, Any)]? = nil, appid: Bool = false, timeout: Double = 60) async throws -> [String: Any] {
        let target = url(path, query(device, includeRegion: includeRegion, babi: babi))
        let text = compactJSON(body)
        var req = URLRequest(url: target, timeoutInterval: timeout)
        req.httpMethod = "POST"
        req.httpBody = Data(text.utf8)
        for (k, v) in headers(device, url: target, body: text, appid: appid) { req.setValue(v, forHTTPHeaderField: k) }
        let (data, _) = try await send(req, stage: path)
        return try checked(data, stage: path)
    }

    static func taskStatus(_ task: [String: Any]) -> String {
        let s = (task["status"] as? String) ?? (task["task_status"] as? String) ?? ""
        return s.trimmingCharacters(in: .whitespaces).lowercased()
    }

    static func matchingTask(_ result: [String: Any], id: String) throws -> [String: Any] {
        let data = result["data"] as? [String: Any] ?? [:]
        let tasks = data["tasks"] as? [[String: Any]] ?? []
        for t in tasks where "\(t["id"] ?? "")" == id { return t }
        if tasks.count == 1, tasks[0]["id"] == nil { return tasks[0] }
        return [:]
    }

    static func payload(_ task: [String: Any], stage: String) throws -> [String: Any] {
        if let s = task["payload"] as? String,
           let obj = try? JSONSerialization.jsonObject(with: Data(s.utf8)) as? [String: Any] {
            return obj
        }
        if let obj = task["payload"] as? [String: Any] { return obj }
        throw CapCutError.message("CapCut \(stage): kết quả không đọc được")
    }

    // MARK: ký kiểu AWS4 cho bước tải tệp lên

    static func amzDates() -> (String, String) {
        let now = Date()
        let f1 = DateFormatter()
        f1.locale = Locale(identifier: "en_US_POSIX")
        f1.timeZone = TimeZone(identifier: "UTC")
        f1.dateFormat = "yyyyMMdd'T'HHmmss'Z'"
        let f2 = DateFormatter()
        f2.locale = Locale(identifier: "en_US_POSIX")
        f2.timeZone = TimeZone(identifier: "UTC")
        f2.dateFormat = "EEE, dd MMM yyyy HH:mm:ss 'GMT'"
        return (f1.string(from: now), f2.string(from: now))
    }

    static func rfc3986(_ s: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-_.~")
        // alphanumerics gồm cả chữ ngoài ASCII; chỉ giữ ASCII.
        var out = ""
        for u in s.unicodeScalars {
            if u.isASCII, allowed.contains(u) { out.unicodeScalars.append(u) } else {
                for b in String(u).utf8 { out += String(format: "%%%02X", b) }
            }
        }
        return out
    }

    static func aws4Authorization(method: String, url: URL, body: Data, accessKey: String, secret: String,
                                  token: String, amzDate: String) -> String {
        let dateStamp = String(amzDate.prefix(8))
        let scope = "\(dateStamp)/\(vodRegion)/\(vodService)/aws4_request"
        let signed = "x-amz-date;x-amz-security-token"
        let canonHeaders = "x-amz-date:\(amzDate)\nx-amz-security-token:\(token)\n"
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        var pairs: [(String, String)] = []
        for item in items { pairs.append((item.name, item.value ?? "")) }
        pairs.sort { (a: (String, String), b: (String, String)) -> Bool in
            if a.0 == b.0 { return a.1 < b.1 }
            return a.0 < b.0
        }
        var parts: [String] = []
        for (name, value) in pairs {
            let encodedName: String = rfc3986(name)
            let encodedValue: String = rfc3986(value)
            parts.append(encodedName + "=" + encodedValue)
        }
        let canonQuery: String = parts.joined(separator: "&")
        let request = [method, url.path, canonQuery, canonHeaders, signed, sha256Hex(body)].joined(separator: "\n")
        let toSign = ["AWS4-HMAC-SHA256", amzDate, scope, sha256Hex(Data(request.utf8))].joined(separator: "\n")
        var key = hmac(Data(("AWS4" + secret).utf8), dateStamp)
        key = hmac(key, vodRegion)
        key = hmac(key, vodService)
        key = hmac(key, "aws4_request")
        let sig = hmac(key, toSign).map { String(format: "%02x", $0) }.joined()
        return "AWS4-HMAC-SHA256 Credential=\(accessKey)/\(scope), SignedHeaders=\(signed), Signature=\(sig)"
    }

    // MARK: CRC32 (tệp tải lên)

    private static let crcTable: [UInt32] = (0..<256).map { i -> UInt32 in
        var c = UInt32(i)
        for _ in 0..<8 { c = (c & 1) != 0 ? 0xEDB88320 ^ (c >> 1) : c >> 1 }
        return c
    }

    static func crc32Hex(_ data: Data) -> String {
        var crc: UInt32 = 0xFFFFFFFF
        data.withUnsafeBytes { raw in
            for b in raw.bindMemory(to: UInt8.self) {
                crc = crcTable[Int((crc ^ UInt32(b)) & 0xFF)] ^ (crc >> 8)
            }
        }
        return String(format: "%08x", crc ^ 0xFFFFFFFF)
    }

    // MARK: mã hóa RSA (ký yêu cầu đọc giọng)

    static let ttsPublicKey = """
    MIIBIjANBgkqhkiG9w0BAQEFAAOCAQ8AMIIBCgKCAQEAmTd34Lw4b7IuldSXh/zY\
    CMla+ITdGG5TeWz6ad+OySd4r+IrY45AoqrYUxhQ2dl+7z+i7r/5vEa8rr39BYfB\
    8AGMQLmZA8HmgpWBsqrn/V6daUALkKnkLb70Fn32CJigIuGXAYqxUdGuI340aC+0\
    v5Es3puJsHyzf01/AelE4Cdc6bZhQrASJLBh8R3BQToYClmDVSDUQk28o8sl/guA\
    Z4n303Vj+6Siv1HayPCdV6kpVVnMBAG4+umUbwGmn132N3fgpzLarFF3XyWmS1zh\
    D/J07iM/rP8GDO9IskHNHd2phrO0G6KzrcFAnTBHjVv+hCBEfzN/no3FNA9AuC36\
    mwIDAQAB
    """

    /// Lấy phần khóa PKCS#1 bên trong khóa công khai dạng SubjectPublicKeyInfo.
    static func pkcs1(fromSPKI der: [UInt8]) -> [UInt8]? {
        func length(_ pos: inout Int) -> Int? {
            guard pos < der.count else { return nil }
            let first = Int(der[pos]); pos += 1
            if first < 0x80 { return first }
            let n = first & 0x7F
            guard pos + n <= der.count else { return nil }
            var v = 0
            for k in 0..<n { v = (v << 8) | Int(der[pos + k]) }
            pos += n
            return v
        }
        var pos = 0
        guard der.first == 0x30 else { return nil }
        pos = 1
        guard length(&pos) != nil else { return nil }
        guard pos < der.count, der[pos] == 0x30 else { return nil }   // AlgorithmIdentifier
        pos += 1
        guard let algLen = length(&pos) else { return nil }
        pos += algLen
        guard pos < der.count, der[pos] == 0x03 else { return nil }   // BIT STRING
        pos += 1
        guard let bitLen = length(&pos), pos + bitLen <= der.count, bitLen > 1 else { return nil }
        return Array(der[(pos + 1)..<(pos + bitLen)])                  // bỏ byte "số bit thừa"
    }

    static func rsaEncryptBase64(_ message: String) throws -> String {
        guard let der = Data(base64Encoded: ttsPublicKey), let inner = pkcs1(fromSPKI: [UInt8](der)) else {
            throw CapCutError.message("Khóa ký của CapCut không hợp lệ")
        }
        let attrs: [String: Any] = [kSecAttrKeyType as String: kSecAttrKeyTypeRSA,
                                    kSecAttrKeyClass as String: kSecAttrKeyClassPublic,
                                    kSecAttrKeySizeInBits as String: 2048]
        var error: Unmanaged<CFError>?
        guard let key = SecKeyCreateWithData(Data(inner) as CFData, attrs as CFDictionary, &error) else {
            throw CapCutError.message("Không nạp được khóa ký của CapCut")
        }
        guard let out = SecKeyCreateEncryptedData(key, .rsaEncryptionPKCS1, Data(message.utf8) as CFData, &error) else {
            throw CapCutError.message("Không ký được yêu cầu đọc giọng CapCut")
        }
        return (out as Data).base64EncodedString()
    }

    static func escapeXML(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&apos;")
    }

    /// Thử lại khi máy chủ bận hoặc mạng chập chờn (chờ 2, 5, 10 giây).
    static func retrying<T>(_ waits: [Double] = [2, 5, 10], log: ((String) -> Void)? = nil,
                            _ body: () async throws -> T) async throws -> T {
        var remaining = waits
        while true {
            try Task.checkCancellation()
            do {
                return try await body()
            } catch let e as CapCutError where e.isTransient && !remaining.isEmpty {
                let pause = remaining.removeFirst()
                log?("\(e.localizedDescription). Chờ \(Int(pause)) giây rồi thử lại.")
                try await Task.sleep(nanoseconds: UInt64(pause * 1_000_000_000))
            }
        }
    }
}
