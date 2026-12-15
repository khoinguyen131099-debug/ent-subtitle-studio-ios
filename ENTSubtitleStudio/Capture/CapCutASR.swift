// Lấy phụ đề bằng máy chủ nhận dạng giọng nói của CapCut (viết lại theo capcut_srt/engines/capcut.py).
// Âm thanh được gửi lên máy chủ của CapCut, nên app luôn hỏi trước khi gửi.
import Foundation

struct CapCutASR {
    var language = "auto"          // auto, vi-VN, en-US…
    var log: (String) -> Void = { _ in }

    static let languages: [(String, String)] = [
        ("auto", "Tự nhận"), ("en-US", "Tiếng Anh"), ("vi-VN", "Tiếng Việt"), ("zh-CN", "Tiếng Trung"),
        ("ja-JP", "Tiếng Nhật"), ("ko-KR", "Tiếng Hàn"), ("th-TH", "Tiếng Thái"), ("fr-FR", "Tiếng Pháp"),
        ("de-DE", "Tiếng Đức"), ("ru-RU", "Tiếng Nga"),
    ]

    struct Upload {
        let vid: String
        let md5: String
        let durationMs: Int
    }

    /// Nhận dạng một tệp âm thanh ngắn (một đoạn ~10 phút); trả các từ có thời gian (giây, tính từ đầu đoạn).
    func transcribe(audio: URL, durationSeconds: Double) async throws -> [TimedWord] {
        let device = CapCutDevice.random()
        let data = try Data(contentsOf: audio)
        let creds = try await CapCut.retrying(log: log) { try await uploadCredentials(device) }
        let up = try await CapCut.retrying(log: log) { try await upload(data, creds: creds, localDuration: durationSeconds) }
        log("Đã gửi âm thanh lên CapCut, đang chờ nhận dạng…")
        return try await recognize(device, up)
    }

    private func uploadCredentials(_ device: CapCutDevice) async throws -> [String: String] {
        let res = try await CapCut.post(device, path: "/lv/v1/upload_sign",
                                        body: [("biz", "cc_pc_text_recognize"), ("key_version", "v5")],
                                        includeRegion: false, appid: true)
        let data = res["data"] as? [String: Any] ?? [:]
        var out: [String: String] = [:]
        for key in ["domain", "access_key_id", "secret_access_key", "session_token", "space_name"] {
            guard let v = data[key] as? String, !v.isEmpty else {
                throw CapCutError.message("CapCut không cấp quyền tải tệp lên (thiếu \(key))")
            }
            out[key] = v
        }
        return out
    }

    private func vodHeaders(method: String, url: URL, body: Data, creds: [String: String]) -> [String: String] {
        let (amz, http) = CapCut.amzDates()
        let auth = CapCut.aws4Authorization(method: method, url: url, body: body, accessKey: creds["access_key_id"]!,
                                            secret: creds["secret_access_key"]!, token: creds["session_token"]!, amzDate: amz)
        return ["Authorization": auth, "Date": http, "User-Agent": "BDFileUpload(\(Int(Date().timeIntervalSince1970 * 1000)))",
                "X-Amz-Date": amz, "X-Amz-Expires": "31536000", "X-Amz-Security-Token": creds["session_token"]!,
                "accept-encoding": "identity"]
    }

    private func vodURL(_ domain: String, _ items: [(String, String)]) -> URL {
        var comps = URLComponents()
        comps.scheme = "https"
        comps.host = domain
        comps.path = "/top/v1"
        comps.queryItems = items.map { URLQueryItem(name: $0.0, value: $0.1) }
        return comps.url!
    }

    private func upload(_ data: Data, creds: [String: String], localDuration: Double) async throws -> Upload {
        let crc = CapCut.crc32Hex(data)
        let domain = creds["domain"]!, space = creds["space_name"]!
        let applyURL = vodURL(domain, [("Action", "ApplyUploadInner"), ("SpaceName", space), ("UseQuic", "false"),
                                       ("Version", "2020-11-19"), ("device_platform", "win")])
        var apply = URLRequest(url: applyURL, timeoutInterval: 60)
        apply.httpMethod = "GET"
        for (k, v) in vodHeaders(method: "GET", url: applyURL, body: Data(), creds: creds) { apply.setValue(v, forHTTPHeaderField: k) }
        let (applyData, _) = try await CapCut.send(apply, stage: "ApplyUploadInner")
        let applyJSON = try CapCut.checked(applyData, stage: "ApplyUploadInner")
        guard let result = applyJSON["Result"] as? [String: Any],
              let inner = result["InnerUploadAddress"] as? [String: Any],
              let nodes = inner["UploadNodes"] as? [[String: Any]], let node = nodes.first,
              let stores = node["StoreInfos"] as? [[String: Any]], let store = stores.first,
              let hostRaw = node["UploadHost"] as? String,
              let storeURI = store["StoreUri"] as? String, let uploadID = store["UploadID"] as? String,
              let auth = store["Auth"] as? String, let sessionKey = node["SessionKey"] as? String else {
            throw CapCutError.message("CapCut trả địa chỉ tải lên không đọc được")
        }
        var host = hostRaw
        if host.hasPrefix("https://") { host = String(host.dropFirst(8)) }
        while host.hasSuffix("/") { host = String(host.dropLast()) }
        let ua = "BDFileUpload(\(Int(Date().timeIntervalSince1970 * 1000)))"

        var transfer = URLComponents()
        transfer.scheme = "https"
        transfer.host = host
        transfer.percentEncodedPath = "/upload/v1/" + storeURI
        transfer.queryItems = [URLQueryItem(name: "uploadid", value: uploadID), URLQueryItem(name: "part_number", value: "0"),
                               URLQueryItem(name: "phase", value: "transfer")]
        guard let transferURL = transfer.url else { throw CapCutError.message("CapCut trả địa chỉ tải lên sai") }
        var put = URLRequest(url: transferURL, timeoutInterval: 600)
        put.httpMethod = "POST"
        put.httpBody = data
        put.setValue(auth, forHTTPHeaderField: "Authorization")
        put.setValue(ua, forHTTPHeaderField: "User-Agent")
        put.setValue("identity", forHTTPHeaderField: "accept-encoding")
        put.setValue(crc, forHTTPHeaderField: "X-Upload-Content-CRC32")
        _ = try await CapCut.send(put, stage: "tải âm thanh lên")

        var finish = transfer
        finish.queryItems = [URLQueryItem(name: "uploadmode", value: "part"), URLQueryItem(name: "phase", value: "finish"),
                             URLQueryItem(name: "uploadid", value: uploadID)]
        guard let finishURL = finish.url else { throw CapCutError.message("CapCut trả địa chỉ tải lên sai") }
        var fin = URLRequest(url: finishURL, timeoutInterval: 60)
        fin.httpMethod = "POST"
        fin.httpBody = Data("0:\(crc)".utf8)
        fin.setValue(auth, forHTTPHeaderField: "Authorization")
        fin.setValue(ua, forHTTPHeaderField: "User-Agent")
        fin.setValue("identity", forHTTPHeaderField: "accept-encoding")
        _ = try await CapCut.send(fin, stage: "hoàn tất tải lên")

        let commitURL = vodURL(domain, [("Action", "CommitUploadInner"), ("SpaceName", space),
                                        ("Version", "2020-11-19"), ("device_platform", "win")])
        let commitBody = Data(CapCut.compactJSON([
            ("Functions", [[("Input", [("SnapshotTime", 0.0)] as [(String, Any)]), ("Name", "Snapshot")] as [(String, Any)]] as [Any]),
            ("SessionKey", sessionKey),
        ] as [(String, Any)]).utf8)
        var commit = URLRequest(url: commitURL, timeoutInterval: 60)
        commit.httpMethod = "POST"
        commit.httpBody = commitBody
        for (k, v) in vodHeaders(method: "POST", url: commitURL, body: commitBody, creds: creds) { commit.setValue(v, forHTTPHeaderField: k) }
        let (commitData, _) = try await CapCut.send(commit, stage: "CommitUploadInner")
        let commitJSON = try CapCut.checked(commitData, stage: "CommitUploadInner")
        guard let cres = commitJSON["Result"] as? [String: Any], let rows = cres["Results"] as? [[String: Any]],
              let row = rows.first, let vid = row["Vid"] as? String, !vid.isEmpty else {
            throw CapCutError.message("CapCut không xác nhận tệp đã tải lên")
        }
        let meta = row["VideoMeta"] as? [String: Any] ?? [:]
        var durMs = Int(localDuration * 1000)
        if let d = meta["Duration"] as? Double { durMs = Int(d * 1000) }
        else if let s = meta["Duration"] as? String, let d = Double(s) { durMs = Int(d * 1000) }
        let md5 = (meta["Md5"] as? String) ?? CapCut.md5Hex(data)
        return Upload(vid: vid, md5: md5, durationMs: durMs)
    }

    private func recognize(_ device: CapCutDevice, _ up: Upload) async throws -> [TimedWord] {
        let babi: [(String, Any)] = [("feature_entrance", "editor"),
                                     ("feature_entrance_detail", "editor-elements-captions-subtitle_recognition"),
                                     ("feature_key", "subtitle_recognition"), ("scenario", "video_editor")]
        var caption: [(String, Any)] = [
            ("adjust_endtime", 200), ("audio", up.vid), ("audio_type", "vid"), ("caption_type", 0),
            ("client_request_id", UUID().uuidString.lowercased()), ("duration", up.durationMs), ("enable_cache", true),
            ("enter_from", "asr"), ("max_lines", 1), ("md5", up.md5),
            ("pack_options", [("need_attribute", true)] as [(String, Any)]), ("words_per_line", 15),
            ("songs_info", [[("end_time", max(0, up.durationMs - 10)), ("id", ""), ("start_time", 0)] as [(String, Any)]] as [Any]),
            ("use_translation", false),
        ]
        if language != "auto" { caption.append(("language", language)) }
        let payload = CapCut.compactJSON([("cap_json", caption)] as [(String, Any)])
        let body: [(String, Any)] = [
            ("bind_id", UUID().uuidString.uppercased()), ("can_queue", true), ("enter_from", "asr"),
            ("tasks", [[("context", UUID().uuidString.lowercased()), ("payload", payload),
                        ("req_key", "cc_audio_subtitle_asr"), ("task_version", "v3")] as [(String, Any)]] as [Any]),
        ]
        let created = try await CapCut.retrying(log: log) {
            try await CapCut.post(device, path: "/lv/v1/common_task/new", body: body, babi: babi)
        }
        let cdata = created["data"] as? [String: Any] ?? [:]
        guard let tasks = cdata["tasks"] as? [[String: Any]], let first = tasks.first,
              let idAny = first["id"], let token = first["token"] as? String else {
            throw CapCutError.message("CapCut không nhận yêu cầu nhận dạng")
        }
        let taskID = "\(idAny)"
        let bindID = (first["bind_id"] as? String) ?? (cdata["bind_id"] as? String) ?? ""
        let query: [(String, Any)] = [("tasks", [[("bind_id", bindID), ("id", taskID), ("token", token),
                                                  ("req_key", "cc_audio_subtitle_asr"), ("task_version", "v3")] as [(String, Any)]] as [Any])]
        let limit = min(600.0, max(120.0, Double(up.durationMs) / 1000 * 1.5))
        let started = Date()
        while Date().timeIntervalSince(started) < limit {
            try Task.checkCancellation()
            let res = try await CapCut.retrying(log: log) {
                try await CapCut.post(device, path: "/lv/v1/common_task/query", body: query, includeRegion: false)
            }
            let task = try CapCut.matchingTask(res, id: taskID)
            let status = CapCut.taskStatus(task)
            if CapCut.failed.contains(status) {
                let msg = (task["err_msg"] as? String) ?? (task["errmsg"] as? String) ?? status
                throw CapCutError.message("CapCut báo nhận dạng thất bại: \(msg.prefix(160))")
            }
            if CapCut.succeeded.contains(status) {
                let p = try CapCut.payload(task, stage: "nhận dạng")
                guard let utterances = p["utterances"] as? [[String: Any]] else {
                    throw CapCutError.message("CapCut trả kết quả không có câu nào")
                }
                return Self.words(from: utterances)
            }
            try await Task.sleep(nanoseconds: 1_000_000_000)
        }
        throw CapCutError.message("CapCut nhận dạng quá \(Int(limit)) giây chưa xong")
    }

    private static func number(_ v: Any?) -> Double? {
        if let d = v as? Double { return d }
        if let i = v as? Int { return Double(i) }
        if let s = v as? String { return Double(s) }
        return nil
    }

    /// Câu và từ của CapCut (mili giây) -> từ có thời gian (giây).
    static func words(from utterances: [[String: Any]]) -> [TimedWord] {
        var out: [TimedWord] = []
        for u in utterances {
            var ws: [TimedWord] = []
            for w in u["words"] as? [[String: Any]] ?? [] {
                let text = ((w["text"] as? String) ?? (w["label"] as? String) ?? (w["word"] as? String) ?? "")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if text.isEmpty { continue }
                let s = (number(w["start_time"] ?? w["start"]) ?? 0) / 1000
                let e = (number(w["end_time"] ?? w["end"]) ?? s * 1000) / 1000
                ws.append(TimedWord(start: s, end: max(s, e), text: text))
            }
            if ws.isEmpty {
                let text = ((u["text"] as? String) ?? (u["transcript"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                if text.isEmpty { continue }
                let s = (number(u["start_time"] ?? u["start"]) ?? 0) / 1000
                let e = (number(u["end_time"] ?? u["end"]) ?? s * 1000) / 1000
                // Không có thời gian từng từ: chia đều thời gian câu cho các từ.
                let parts = text.split(separator: " ").map(String.init)
                let step = max(0.01, (e - s) / Double(max(1, parts.count)))
                for (k, p) in parts.enumerated() {
                    ws.append(TimedWord(start: s + Double(k) * step, end: s + Double(k + 1) * step, text: p))
                }
            }
            if !ws.isEmpty { ws[ws.count - 1].breakAfter = true }   // hết một câu của CapCut: ngắt phụ đề ở đây
            out.append(contentsOf: ws)
        }
        return out
    }
}
