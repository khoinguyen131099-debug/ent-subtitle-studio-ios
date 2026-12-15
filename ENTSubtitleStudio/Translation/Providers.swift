// Nhà cung cấp AI (theo translator/providers của bản Windows): Gemini, OpenAI (Responses API),
// Anthropic (Messages API), và tương thích OpenAI (Chat Completions, Base URL do người dùng nhập).
import Foundation

enum ProviderKind: String, CaseIterable, Codable, Identifiable {
    case gemini, openai, anthropic
    case openaiCompatible = "openai_compatible"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .gemini: return "Google Gemini"
        case .openai: return "OpenAI"
        case .anthropic: return "Anthropic"
        case .openaiCompatible: return "OpenAI-compatible"
        }
    }

    var modelSuggestions: [String] {
        switch self {
        case .gemini: return ["gemini-3.1-flash-lite"]
        case .anthropic: return ["claude-sonnet-5-5", "claude-haiku-5-5"]
        case .openai, .openaiCompatible: return []
        }
    }
}

struct ProviderRequest {
    let systemPrompt: String
    let payload: String
    let schema: [String: Any]?
    let maxOutputTokens: Int?
}

enum Finish { case complete, truncated, blocked, other }

struct ProviderResult {
    let text: String
    let finish: Finish
    let inputTokens: Int
    let outputTokens: Int
}

struct ProviderFailure: Error {
    let status: Int          // mã HTTP; 0 = lỗi mạng
    let code: String
    let retryAfter: Double?

    /// Khóa sai/hết quyền: tắt khóa trong lần chạy này.
    var badKey: Bool { status == 401 || status == 403 }
    /// Nên thử lại (giới hạn tốc độ, máy chủ bận, mạng chập chờn).
    var retryable: Bool { status == 0 || status == 408 || status == 409 || status == 429 || status >= 500 }

    var message: String {
        switch status {
        case 0: return "Lỗi mạng: \(code)"
        case 401, 403: return "Khóa API không hợp lệ hoặc không có quyền (\(status) \(code))"
        case 429: return "Bị giới hạn tốc độ hoặc hết hạn mức (429 \(code))"
        default: return "Nhà cung cấp báo lỗi \(status) \(code)"
        }
    }
}

enum Providers {
    static let anthropicVersion = "2026-10-21"   // theo bản Windows (tài liệu chính thức đọc 2026-12-04)
    static let anthropicDefaultMax = 8192

    static func checkBaseURL(_ raw: String) throws -> String {
        let t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let u = URLComponents(string: t), let host = u.host?.lowercased(), !host.isEmpty,
              u.user == nil, u.password == nil, u.query == nil, u.fragment == nil else {
            throw ProviderFailure(status: -1, code: "Base URL không hợp lệ", retryAfter: nil)
        }
        let local = ["localhost", "127.0.0.1", "::1"].contains(host)
        guard u.scheme == "https" || (u.scheme == "http" && local) else {
            throw ProviderFailure(status: -1, code: "Base URL phải dùng https", retryAfter: nil)
        }
        var s = t
        while s.hasSuffix("/") { s.removeLast() }
        return s
    }

    static func buildRequest(kind: ProviderKind, model: String, key: String, baseURL: String,
                             req: ProviderRequest) throws -> URLRequest {
        let m = model.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !m.isEmpty, !m.contains("/") || kind == .openaiCompatible else {
            throw ProviderFailure(status: -1, code: "Tên model không hợp lệ", retryAfter: nil)
        }
        var body: [String: Any] = [:]
        var url: URL
        var headers: [String: String] = ["content-type": "application/json"]
        switch kind {
        case .openai:
            url = URL(string: "https://api.openai.com/v1/responses")!
            body = ["model": m, "instructions": req.systemPrompt, "input": req.payload, "store": false]
            if let mx = req.maxOutputTokens { body["max_output_tokens"] = mx }
            if let schema = req.schema {
                body["text"] = ["format": ["type": "json_schema", "name": "subtitle_batch", "schema": schema, "strict": true]]
            }
            headers["authorization"] = "Bearer " + key
        case .anthropic:
            url = URL(string: "https://api.anthropic.com/v1/messages")!
            body = ["model": m, "max_tokens": req.maxOutputTokens ?? anthropicDefaultMax, "system": req.systemPrompt,
                    "messages": [["role": "user", "content": req.payload]]]
            if let schema = req.schema {
                body["output_config"] = ["format": ["type": "json_schema", "schema": schema]]
            }
            headers["x-api-key"] = key
            headers["anthropic-version"] = anthropicVersion
        case .gemini:
            let encoded = m.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? m
            url = URL(string: "https://generativelanguage.googleapis.com/v1beta/models/\(encoded):generateContent")!
            var gen: [String: Any] = [:]
            if let mx = req.maxOutputTokens { gen["maxOutputTokens"] = mx }
            if let schema = req.schema {
                gen["responseMimeType"] = "application/json"
                gen["responseJsonSchema"] = withoutArrayLimits(schema)
            }
            body = ["systemInstruction": ["parts": [["text": req.systemPrompt]]],
                    "contents": [["role": "user", "parts": [["text": req.payload]]]]]
            if !gen.isEmpty { body["generationConfig"] = gen }
            headers["x-goog-api-key"] = key
        case .openaiCompatible:
            guard let u = URL(string: try checkBaseURL(baseURL) + "/chat/completions") else {
                throw ProviderFailure(status: -1, code: "Base URL không hợp lệ", retryAfter: nil)
            }
            url = u
            body = ["model": m, "messages": [["role": "system", "content": req.systemPrompt],
                                             ["role": "user", "content": req.payload]]]
            if let mx = req.maxOutputTokens { body["max_tokens"] = mx }
            // mọi khả năng của model tương thích là CHƯA BIẾT: không gửi schema, không gửi temperature
            if !key.isEmpty { headers["authorization"] = "Bearer " + key }
        }
        var r = URLRequest(url: url)
        r.httpMethod = "POST"
        r.timeoutInterval = 300
        for (k, v) in headers { r.setValue(v, forHTTPHeaderField: k) }
        r.httpBody = try JSONSerialization.data(withJSONObject: body, options: [])
        return r
    }

    /// Gemini từ chối schema ép đúng số phần tử với batch lớn: bỏ minItems/maxItems.
    static func withoutArrayLimits(_ v: Any) -> Any {
        if let d = v as? [String: Any] {
            var out: [String: Any] = [:]
            for (k, x) in d where k != "minItems" && k != "maxItems" { out[k] = withoutArrayLimits(x) }
            return out
        }
        if let a = v as? [Any] { return a.map { withoutArrayLimits($0) } }
        return v
    }

    private static func int(_ v: Any?) -> Int { (v as? NSNumber)?.intValue ?? 0 }

    static func errorFrom(status: Int, data: Data, headers: [AnyHashable: Any]) -> ProviderFailure {
        var code = ""
        if let doc = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            if let e = doc["error"] as? [String: Any] {
                code = (e["status"] as? String) ?? (e["code"] as? String) ?? (e["type"] as? String) ?? ""
                if let msg = e["message"] as? String, msg.lowercased().contains("api key not valid") {
                    return ProviderFailure(status: 401, code: "API_KEY_INVALID", retryAfter: nil)
                }
                if let details = e["details"] as? [[String: Any]],
                   details.contains(where: { ($0["reason"] as? String) == "API_KEY_INVALID" }) {
                    return ProviderFailure(status: 401, code: "API_KEY_INVALID", retryAfter: nil)
                }
            } else if let e = doc["error"] as? String {
                code = String(e.prefix(80))
            }
        }
        var retry: Double? = nil
        for (k, v) in headers where String(describing: k).lowercased() == "retry-after" {
            retry = Double(String(describing: v))
        }
        return ProviderFailure(status: status, code: code, retryAfter: retry)
    }

    static func parse(kind: ProviderKind, data: Data) throws -> ProviderResult {
        guard let doc = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw ProviderFailure(status: 500, code: "phản hồi không phải JSON", retryAfter: nil)
        }
        switch kind {
        case .openai:
            if (doc["status"] as? String) == "failed" {
                throw ProviderFailure(status: 500, code: "response_failed", retryAfter: nil)
            }
            var texts: [String] = [], refused = false
            for item in (doc["output"] as? [[String: Any]]) ?? [] where (item["type"] as? String) == "message" {
                for part in (item["content"] as? [[String: Any]]) ?? [] {
                    if (part["type"] as? String) == "output_text", let t = part["text"] as? String { texts.append(t) }
                    if (part["type"] as? String) == "refusal" { refused = true }
                }
            }
            let reason = (doc["incomplete_details"] as? [String: Any])?["reason"] as? String
            let status = doc["status"] as? String
            let finish: Finish = refused || reason == "content_filter" ? .blocked
                : status == "incomplete" ? (reason == "max_output_tokens" ? .truncated : .other)
                : status == "completed" ? .complete : .other
            let u = doc["usage"] as? [String: Any]
            var out = int(u?["output_tokens"])
            out -= int((u?["output_tokens_details"] as? [String: Any])?["reasoning_tokens"])
            return ProviderResult(text: texts.joined(), finish: finish, inputTokens: int(u?["input_tokens"]),
                                  outputTokens: max(0, out))
        case .anthropic:
            if (doc["type"] as? String) == "error" { throw ProviderFailure(status: 500, code: "error", retryAfter: nil) }
            let text = ((doc["content"] as? [[String: Any]]) ?? [])
                .filter { ($0["type"] as? String) == "text" }.compactMap { $0["text"] as? String }.joined()
            let map: [String: Finish] = ["end_turn": .complete, "stop_sequence": .complete, "max_tokens": .truncated,
                                         "model_context_window_exceeded": .truncated, "refusal": .blocked]
            let u = doc["usage"] as? [String: Any]
            let inp = int(u?["input_tokens"]) + int(u?["cache_read_input_tokens"]) + int(u?["cache_creation_input_tokens"])
            return ProviderResult(text: text, finish: map[(doc["stop_reason"] as? String) ?? ""] ?? .other,
                                  inputTokens: inp, outputTokens: int(u?["output_tokens"]))
        case .gemini:
            let u = doc["usageMetadata"] as? [String: Any]
            let inp = int(u?["promptTokenCount"]), out = int(u?["candidatesTokenCount"])
            if let fb = doc["promptFeedback"] as? [String: Any], fb["blockReason"] != nil {
                return ProviderResult(text: "", finish: .blocked, inputTokens: inp, outputTokens: out)
            }
            guard let cand = (doc["candidates"] as? [[String: Any]])?.first else {
                throw ProviderFailure(status: 500, code: "thiếu candidates", retryAfter: nil)
            }
            let parts = ((cand["content"] as? [String: Any])?["parts"] as? [[String: Any]]) ?? []
            let text = parts.filter { ($0["thought"] as? Bool) != true }.compactMap { $0["text"] as? String }.joined()
            let reason = cand["finishReason"] as? String
            let blocked: Set<String> = ["SAFETY", "RECITATION", "LANGUAGE", "BLOCKLIST", "PROHIBITED_CONTENT", "SPII", "IMAGE_SAFETY"]
            let finish: Finish = reason == "STOP" ? .complete : reason == "MAX_TOKENS" ? .truncated
                : blocked.contains(reason ?? "") ? .blocked : .other
            return ProviderResult(text: text, finish: finish, inputTokens: inp, outputTokens: out)
        case .openaiCompatible:
            if doc["error"] != nil { throw ProviderFailure(status: 500, code: "error", retryAfter: nil) }
            guard let choice = (doc["choices"] as? [[String: Any]])?.first else {
                throw ProviderFailure(status: 500, code: "thiếu choices", retryAfter: nil)
            }
            let text = ((choice["message"] as? [String: Any])?["content"] as? String) ?? ""
            let map: [String: Finish] = ["stop": .complete, "length": .truncated, "content_filter": .blocked]
            let u = doc["usage"] as? [String: Any]
            return ProviderResult(text: text, finish: map[(choice["finish_reason"] as? String) ?? ""] ?? .other,
                                  inputTokens: int(u?["prompt_tokens"]), outputTokens: int(u?["completion_tokens"]))
        }
    }

    /// Gửi một request (không tự thử lại; việc thử lại do bộ dịch quyết định).
    static func send(kind: ProviderKind, model: String, key: String, baseURL: String,
                     req: ProviderRequest) async throws -> ProviderResult {
        let request = try buildRequest(kind: kind, model: model, key: key, baseURL: baseURL, req: req)
        let pair: (Data, URLResponse)
        do {
            pair = try await URLSession.shared.data(for: request)
        } catch {
            if (error as? URLError)?.code == .cancelled || error is CancellationError { throw CancellationError() }
            throw ProviderFailure(status: 0, code: (error as NSError).localizedDescription, retryAfter: nil)
        }
        let data = pair.0
        let http = pair.1 as? HTTPURLResponse
        let status = http?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            throw errorFrom(status: status, data: data, headers: http?.allHeaderFields ?? [:])
        }
        return try parse(kind: kind, data: data)
    }
}
