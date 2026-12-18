// Bộ dịch (theo translator/engine.py, batching.py, protocol.py, reconcile.py của bản Windows).
// - Chia các dòng cần dịch thành batch theo số dòng và ước tính token (1 token ≈ 3 byte UTF-8).
// - Mỗi khóa API bật chạy song song tối đa N batch; tất cả lấy chung một hàng đợi.
// - Ghép bản dịch CHỈ theo uid; src_echo phải trùng đúng từng ký tự với nguồn; kiểm tra cứng/mềm từng dòng.
// - Phản hồi bị cắt -> chia đôi batch; lỗi tạm thời -> thử lại 2/5/15/30 giây; khóa hỏng -> tắt khóa trong lần chạy.
// - "Dừng dịch" chờ các batch đang gửi xong rồi dừng.
import Foundation
import UIKit

struct EngineConfig {
    var kind: ProviderKind
    var model: String
    var baseURL: String
    var batchSize: Int          // số dòng tối đa mỗi batch (1–200)
    var perKey: Int             // số request song song mỗi khóa (1–5)
    var tokenCap: Int           // 0 = không giới hạn
    var glossaryKey: String
    var contextLines = 2
    var maxInputTokens = 6000
    var maxOutputTokens = 8000
}

private struct PlannedBatch {
    let batchID: String
    let positions: [Int]
    let sources: [String: String]   // uid -> nguồn đã gửi
    let order: [String]             // uid theo thứ tự SRT
    let payload: String
    let estIn: Int
    let estOut: Int
    var attempts = 0
}

private struct Slot {
    let keyID: String
    let label: String
    let secret: String
}

private struct PayloadDoc: Encodable {
    struct Term: Encodable { let en: String; let vi: String }
    struct Item: Encodable { let uid: String; let text: String }
    let batch_id: String
    let glossary: [Term]
    let context_before: [String]
    let context_after: [String]
    let items: [Item]
}

@MainActor
final class TranslationEngine: ObservableObject {
    @Published private(set) var running = false
    @Published private(set) var stopping = false

    private var queue: [PlannedBatch] = []
    private var inFlight = 0
    private var disabledKeys = Set<String>()
    private var spentThisRun = 0
    private var capReached = false
    private var config: EngineConfig?
    private var systemPrompt = ""
    private var topic: GlossaryTopic?
    private var usable: [(position: Int, text: String)] = []
    private var usableIndex: [Int: Int] = [:]
    private weak var project: ProjectModel?
    private var runTask: Task<Void, Never>?
    private var bgTask: UIBackgroundTaskIdentifier = .invalid

    private static let itemOverhead = 24
    private static let outItemOverhead = 30
    private static let backoff: [Double] = [2, 5, 15, 30]
    private static let maxAttempts = 4

    // MARK: tiện ích thuần

    /// Bỏ khung ```json … ``` mà một số model tự thêm quanh JSON.
    nonisolated static func stripFences(_ s: String) -> String {
        var t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.hasPrefix("```") {
            if let nl = t.firstIndex(where: { $0.isNewline }) {
                t = String(t[t.index(after: nl)...])
            } else {
                t = String(t.dropFirst(3))
            }
            t = t.trimmingCharacters(in: .whitespacesAndNewlines)
            if t.hasSuffix("```") { t = String(t.dropLast(3)) }
        }
        return t.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    nonisolated static func estimateTokens(_ text: String) -> Int {
        text.isEmpty ? 0 : (text.utf8.count + 2) / 3 + 1
    }

    nonisolated static func estimateOutput(_ text: String) -> Int {
        outItemOverhead + Int((Double(estimateTokens(text)) * 3.0).rounded(.up))
    }

    nonisolated static func responseSchema(count: Int) -> [String: Any] {
        [
            "type": "object",
            "properties": [
                "batch_id": ["type": "string"],
                "items": [
                    "type": "array",
                    "minItems": count, "maxItems": count,
                    "items": [
                        "type": "object",
                        "properties": ["uid": ["type": "string"], "src_echo": ["type": "string"], "vi": ["type": "string"]],
                        "required": ["uid", "src_echo", "vi"],
                        "additionalProperties": false,
                    ] as [String: Any],
                ] as [String: Any],
            ] as [String: Any],
            "required": ["batch_id", "items"],
            "additionalProperties": false,
        ]
    }

    private static func needsWork(_ e: SubtitleEntry) -> Bool {
        e.isTranslatable && [.pending, .failed, .unknown, .translating].contains(e.status)
    }

    // MARK: bắt đầu / dừng

    /// Trả về thông báo lỗi nếu không thể bắt đầu.
    func start(project: ProjectModel, config: EngineConfig) -> String? {
        guard !running else { return "Đang dịch." }
        guard !project.isEmpty else { return "Chưa có phụ đề. Hãy nhập file SRT trước." }
        let model = config.model.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !model.isEmpty else { return "Chưa chọn model." }
        if config.kind == .openaiCompatible {
            do { _ = try Providers.checkBaseURL(config.baseURL) } catch { return (error as? ProviderFailure)?.code ?? "Base URL không hợp lệ" }
        }
        var slots: [Slot] = []
        for k in KeyStore.shared.keys(for: config.kind) where k.enabled {
            if let s = KeyStore.shared.secret(for: k), !s.isEmpty { slots.append(Slot(keyID: k.id, label: k.label, secret: s)) }
        }
        if slots.isEmpty {
            if config.kind == .openaiCompatible {
                slots.append(Slot(keyID: "khong-khoa", label: "không khóa", secret: ""))
            } else {
                return "Chưa có khóa API nào đang bật cho \(config.kind.title). Mở \"Khóa API…\" để thêm."
            }
        }
        let pending = project.doc.entries.filter { TranslationEngine.needsWork($0) }
        guard !pending.isEmpty else { return "Không còn dòng nào cần dịch." }

        self.project = project
        self.config = config
        self.systemPrompt = PromptStore.compose(for: project.doc)
        self.topic = GlossaryStore.load(config.glossaryKey)
        disabledKeys = []
        spentThisRun = 0
        capReached = false
        inFlight = 0
        usable = project.doc.entries.filter { $0.isTranslatable }.map { ($0.position, $0.sourceText) }
        usableIndex = [:]
        for (i, u) in usable.enumerated() { usableIndex[u.position] = i }
        queue = plan(pending)

        for e in pending { setStatus(e.position, .pending) }
        running = true
        stopping = false
        JobNotifier.shared.begin("dich")
        project.addLog("Bắt đầu dịch \(pending.count) dòng bằng \(config.kind.title) / \(model): \(queue.count) batch, \(slots.count) khóa × \(config.perKey) luồng.")
        bgTask = UIApplication.shared.beginBackgroundTask(withName: "dich-phu-de") { [weak self] in
            Task { @MainActor in self?.backgroundExpired() }
        }
        runTask = Task { @MainActor in
            await withTaskGroup(of: Void.self) { group in
                for slot in slots {
                    for _ in 0..<max(1, min(5, config.perKey)) {
                        group.addTask { await self.worker(slot) }
                    }
                }
            }
            self.finish()
        }
        return nil
    }

    /// iPadOS sắp dừng app chạy nền: ngừng gửi batch mới và trả lại thời gian chạy nền.
    private func backgroundExpired() {
        project?.addLog("App đã chạy nền quá lâu nên tạm dừng dịch. Mở app và bấm \"Bắt đầu dịch\" để dịch tiếp.", error: true)
        stop()
        if bgTask != .invalid {
            UIApplication.shared.endBackgroundTask(bgTask)
            bgTask = .invalid
        }
    }

    func stop() {
        guard running, !stopping else { return }
        stopping = true
        project?.addLog("Đang dừng: chờ các batch đang gửi trả về…")
    }

    private func finish() {
        guard let project = project else { return }
        for i in project.doc.entries.indices where project.doc.entries[i].status == .translating {
            project.doc.entries[i].status = .pending
        }
        let left = project.doc.entries.filter { TranslationEngine.needsWork($0) }.count
        let failed = project.count(.failed)
        var msg = stopping ? "Đã dừng." : "Dịch xong."
        if capReached { msg = "Đã dừng vì chạm trần token." }
        project.addLog("\(msg) Đã dịch \(project.translatedCount)/\(project.doc.entries.filter { $0.isTranslatable }.count) dòng; còn \(left) dòng chưa dịch (trong đó \(failed) lỗi).")
        project.autosave()
        JobNotifier.shared.finish("dich", title: stopping && !capReached ? nil : msg,
                                  body: "Đã dịch \(project.translatedCount) dòng, còn \(left) dòng chưa dịch.")
        queue = []
        running = false
        stopping = false
        if bgTask != .invalid {
            UIApplication.shared.endBackgroundTask(bgTask)
            bgTask = .invalid
        }
    }

    // MARK: chia batch

    private func plan(_ pending: [SubtitleEntry]) -> [PlannedBatch] {
        guard let config = config else { return [] }
        let full = topic?.pairs ?? []
        let ctxMax = usable.map { TranslationEngine.estimateTokens($0.text) }.max() ?? 0
        let fixed = TranslationEngine.estimateTokens(systemPrompt) + 40
            + full.reduce(0) { $0 + TranslationEngine.estimateTokens($1.0) + TranslationEngine.estimateTokens($1.1) + 8 }
            + 2 * config.contextLines * (ctxMax + 2)
        var out: [PlannedBatch] = []
        var cur: [SubtitleEntry] = []
        var curIn = 0, curOut = 20
        for e in pending {
            let addIn = TranslationEngine.itemOverhead + TranslationEngine.estimateTokens(e.sourceText)
            let addOut = TranslationEngine.estimateOutput(e.sourceText)
            var contiguous = true
            if let last = cur.last, let a = usableIndex[last.position], let b = usableIndex[e.position] {
                contiguous = a + 1 == b
            }
            if !cur.isEmpty && (cur.count >= config.batchSize || fixed + curIn + addIn > config.maxInputTokens
                                || curOut + addOut > config.maxOutputTokens || !contiguous) {
                out.append(makeBatch(cur.map { $0.position }))
                cur = []
                curIn = 0
                curOut = 20
            }
            cur.append(e)
            curIn += addIn
            curOut += addOut
        }
        if !cur.isEmpty { out.append(makeBatch(cur.map { $0.position })) }
        return out
    }

    private func makeBatch(_ positions: [Int], attempts: Int = 0) -> PlannedBatch {
        let n = config?.contextLines ?? 2
        var items: [PayloadDoc.Item] = []
        var sources: [String: String] = [:]
        var order: [String] = []
        for p in positions {
            guard let i = project?.index(of: p), let e = project?.doc.entries[i] else { continue }
            items.append(.init(uid: e.uid, text: e.sourceText))
            sources[e.uid] = e.sourceText
            order.append(e.uid)
        }
        var before: [String] = [], after: [String] = []
        if let first = positions.first, let last = positions.last,
           let a = usableIndex[first], let b = usableIndex[last], n > 0 {
            before = usable[max(0, a - n)..<a].map { $0.text }
            after = usable[min(usable.count, b + 1)..<min(usable.count, b + 1 + n)].map { $0.text }
        }
        let terms = GlossaryStore.selectTerms(topic, texts: items.map { $0.text } + before + after)
        let batchID = UUID().uuidString.lowercased()
        let doc = PayloadDoc(batch_id: batchID, glossary: terms.map { .init(en: $0.0, vi: $0.1) },
                             context_before: before, context_after: after, items: items)
        let enc = JSONEncoder()
        enc.outputFormatting = [.withoutEscapingSlashes]
        let payload = (try? enc.encode(doc)).flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
        let estIn = TranslationEngine.estimateTokens(systemPrompt) + TranslationEngine.estimateTokens(payload)
        let estOut = 20 + items.reduce(0) { $0 + TranslationEngine.estimateOutput($1.text) }
        return PlannedBatch(batchID: batchID, positions: positions, sources: sources, order: order,
                            payload: payload, estIn: estIn, estOut: estOut, attempts: attempts)
    }

    // MARK: luồng gửi

    private func worker(_ slot: Slot) async {
        while true {
            if stopping || capReached || Task.isCancelled || disabledKeys.contains(slot.keyID) { return }
            guard !queue.isEmpty else {
                if inFlight == 0 { return }
                try? await Task.sleep(nanoseconds: 300_000_000)
                continue
            }
            guard let config = config else { return }
            let batch = queue.removeFirst()
            if config.tokenCap > 0 && spentThisRun + batch.estIn + batch.estOut > config.tokenCap {
                queue.insert(batch, at: 0)
                if !capReached {
                    capReached = true
                    project?.addLog("Chạm trần token (\(config.tokenCap)); không gửi thêm batch mới.", error: true)
                }
                return
            }
            inFlight += 1
            for p in batch.positions { setStatus(p, .translating) }
            await process(batch, slot: slot, config: config)
            inFlight -= 1
        }
    }

    private func process(_ batch: PlannedBatch, slot: Slot, config: EngineConfig) async {
        let req = ProviderRequest(systemPrompt: systemPrompt, payload: batch.payload,
                                  schema: config.kind == .openaiCompatible ? nil : TranslationEngine.responseSchema(count: batch.order.count),
                                  maxOutputTokens: config.maxOutputTokens)
        let label = "Batch \(batch.positions.first.map(displayID) ?? "?")–\(batch.positions.last.map(displayID) ?? "?")"
        do {
            let result = try await Providers.send(kind: config.kind, model: config.model, key: slot.secret,
                                                  baseURL: config.baseURL, req: req)
            project?.tokensIn += result.inputTokens
            project?.tokensOut += result.outputTokens
            spentThisRun += result.inputTokens + result.outputTokens
            switch result.finish {
            case .truncated:
                if batch.positions.count > 1 {
                    let mid = batch.positions.count / 2
                    let a = makeBatch(Array(batch.positions[..<mid])), b = makeBatch(Array(batch.positions[mid...]))
                    queue.insert(contentsOf: [a, b], at: 0)
                    for p in batch.positions { setStatus(p, .pending) }
                    project?.addLog("\(label): phản hồi bị cắt vì quá dài; chia đôi và gửi lại.")
                } else {
                    markFailed(batch.positions)
                    project?.addLog("\(label): phản hồi bị cắt ngay cả với một dòng.", error: true)
                }
            case .blocked:
                markFailed(batch.positions)
                project?.addLog("\(label): nhà cung cấp chặn nội dung (bộ lọc an toàn).", error: true)
            case .complete, .other:
                reconcile(batch, text: result.text, label: label)
            }
        } catch is CancellationError {
            for p in batch.positions { setStatus(p, .pending) }
        } catch let f as ProviderFailure {
            await handleFailure(f, batch: batch, slot: slot, label: label)
        } catch {
            markFailed(batch.positions)
            project?.addLog("\(label): \(error.localizedDescription)", error: true)
        }
        project?.autosave()
    }

    private func handleFailure(_ f: ProviderFailure, batch: PlannedBatch, slot: Slot, label: String) async {
        if f.badKey {
            disabledKeys.insert(slot.keyID)
            for p in batch.positions { setStatus(p, .pending) }
            queue.insert(batch, at: 0)
            project?.addLog("Khóa \"\(slot.label)\": \(f.message). Đã tạm tắt khóa này trong lần dịch này.", error: true)
            return
        }
        if f.retryable && batch.attempts + 1 < TranslationEngine.maxAttempts {
            let wait = min(120, f.retryAfter ?? TranslationEngine.backoff[min(batch.attempts, TranslationEngine.backoff.count - 1)])
            project?.addLog("\(label): \(f.message). Thử lại sau \(Int(wait)) giây.")
            try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000))
            var again = batch
            again.attempts += 1
            for p in batch.positions { setStatus(p, .pending) }
            queue.insert(again, at: 0)
            return
        }
        markFailed(batch.positions)
        project?.addLog("\(label): \(f.message)", error: true)
        // lỗi cấu hình (model sai, Base URL sai, request sai): gửi tiếp cũng sẽ lỗi như vậy
        if f.status == -1 || f.status == 400 || f.status == 404 || f.status == 422 {
            project?.addLog("Dừng dịch vì lỗi cấu hình. Hãy kiểm tra model, Base URL hoặc khóa API.", error: true)
            stopping = true
        }
    }

    // MARK: đối chiếu phản hồi

    private func reconcile(_ batch: PlannedBatch, text: String, label: String) {
        guard let project = project else { return }
        let body = TranslationEngine.stripFences(text)
        guard let data = body.data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              Set(root.keys) == ["batch_id", "items"],
              let rid = root["batch_id"] as? String, let rawItems = root["items"] as? [Any] else {
            rejectWhole(batch, label: label, reason: "phản hồi không đúng định dạng JSON yêu cầu")
            return
        }
        guard rid == batch.batchID else {
            rejectWhole(batch, label: label, reason: "batch_id không khớp")
            return
        }
        guard rawItems.count <= 4 * batch.order.count + 20 else {
            rejectWhole(batch, label: label, reason: "quá nhiều phần tử")
            return
        }
        var copies: [String: [[String: Any]]] = [:]
        var unknown = 0
        for raw in rawItems {
            guard let d = raw as? [String: Any], let uid = d["uid"] as? String, batch.sources[uid] != nil else {
                unknown += 1
                continue
            }
            copies[uid, default: []].append(d)
        }
        var accepted = 0, review = 0
        var retry: [Int] = []
        var reasons: [String: Int] = [:]
        for (k, uid) in batch.order.enumerated() {
            let pos = batch.positions[k]
            let source = batch.sources[uid] ?? ""
            guard let list = copies[uid], !list.isEmpty else {
                retry.append(pos); reasons["thiếu dòng", default: 0] += 1; continue
            }
            guard list.count == 1 else {
                retry.append(pos); reasons["uid trùng", default: 0] += 1; continue
            }
            let d = list[0]
            guard Set(d.keys) == ["uid", "src_echo", "vi"], let echo = d["src_echo"] as? String, let vi = d["vi"] as? String else {
                retry.append(pos); reasons["sai cấu trúc", default: 0] += 1; continue
            }
            guard Array(echo.unicodeScalars) == Array(source.unicodeScalars) else {
                retry.append(pos); reasons["src_echo không khớp", default: 0] += 1; continue
            }
            let v = Validation.check(source: source, vi: vi)
            guard v.ok else {
                retry.append(pos)
                for h in v.hard { reasons[Validation.flagLabels[h] ?? h, default: 0] += 1 }
                continue
            }
            guard let i = project.index(of: pos) else { continue }
            project.doc.entries[i].translatedText = v.text
            project.doc.entries[i].reviewFlags = v.soft
            project.doc.entries[i].status = v.soft.isEmpty ? .completed : .needsReview
            accepted += 1
            if !v.soft.isEmpty { review += 1 }
        }
        var line = "\(label): nhận \(accepted)/\(batch.order.count) dòng"
        if review > 0 { line += ", \(review) dòng cần xem lại" }
        if unknown > 0 { line += ", bỏ \(unknown) phần tử lạ" }
        if !retry.isEmpty {
            line += "; lỗi: " + reasons.map { "\($0.key) \($0.value)" }.sorted().joined(separator: ", ")
        }
        project.addLog(line + ".", error: !retry.isEmpty && accepted == 0)
        guard !retry.isEmpty else { return }
        if batch.attempts + 1 < 2 {
            for p in retry { setStatus(p, .pending) }
            queue.insert(makeBatch(retry, attempts: batch.attempts + 1), at: 0)
        } else {
            markFailed(retry)
        }
    }

    private func rejectWhole(_ batch: PlannedBatch, label: String, reason: String) {
        if batch.attempts + 1 < 2 {
            project?.addLog("\(label): \(reason); gửi lại một lần.")
            for p in batch.positions { setStatus(p, .pending) }
            queue.insert(makeBatch(batch.positions, attempts: batch.attempts + 1), at: 0)
        } else {
            markFailed(batch.positions)
            project?.addLog("\(label): \(reason).", error: true)
        }
    }

    // MARK: cập nhật dòng

    private func displayID(_ position: Int) -> String {
        guard let p = project, let i = p.index(of: position) else { return "\(position)" }
        return p.doc.entries[i].displayID
    }

    private func setStatus(_ position: Int, _ s: TranslationStatus) {
        guard let p = project, let i = p.index(of: position) else { return }
        p.doc.entries[i].status = s
    }

    private func markFailed(_ positions: [Int]) {
        for p in positions { setStatus(p, .failed) }
    }
}
