// Khung "Cài đặt dịch" (như settings_panel.py).
import SwiftUI

/// Cài đặt dịch lưu lại giữa các lần mở app.
final class TranslateSettings: ObservableObject {
    static let shared = TranslateSettings()
    private let d = UserDefaults.standard

    @Published var provider: ProviderKind { didSet { d.set(provider.rawValue, forKey: "provider") } }
    @Published var models: [String: String] { didSet { d.set(models, forKey: "models") } }
    @Published var baseURL: String { didSet { d.set(baseURL, forKey: "baseURL") } }
    @Published var batchSize: Int { didSet { d.set(batchSize, forKey: "batchSize") } }
    @Published var perKey: Int { didSet { d.set(perKey, forKey: "perKey") } }
    @Published var tokenCapK: Int { didSet { d.set(tokenCapK, forKey: "tokenCapK") } }
    @Published var glossaryKey: String { didSet { d.set(glossaryKey, forKey: "glossaryKey") } }

    init() {
        provider = ProviderKind(rawValue: d.string(forKey: "provider") ?? "") ?? .gemini
        models = (d.dictionary(forKey: "models") as? [String: String])
            ?? ["gemini": "gemini-3.1-flash-lite", "anthropic": "claude-sonnet-5-5"]
        baseURL = d.string(forKey: "baseURL") ?? ""
        batchSize = d.object(forKey: "batchSize") as? Int ?? 40
        perKey = d.object(forKey: "perKey") as? Int ?? 2
        tokenCapK = d.object(forKey: "tokenCapK") as? Int ?? 0
        glossaryKey = d.string(forKey: "glossaryKey") ?? "tai"
    }

    var model: String {
        get { models[provider.rawValue] ?? provider.modelSuggestions.first ?? "" }
        set { models[provider.rawValue] = newValue }
    }

    var engineConfig: EngineConfig {
        EngineConfig(kind: provider, model: model, baseURL: baseURL,
                     batchSize: min(200, max(1, batchSize)), perKey: min(5, max(1, perKey)),
                     tokenCap: max(0, tokenCapK) * 1000, glossaryKey: glossaryKey)
    }
}

struct SettingsPanelView: View {
    @EnvironmentObject var project: ProjectModel
    @EnvironmentObject var engine: TranslationEngine
    @EnvironmentObject var keys: KeyStore
    @ObservedObject private var s = TranslateSettings.shared
    var onOpenIssues: () -> Void

    @State private var topics: [TopicItem] = []
    @State private var showGlossary = false
    @State private var showPrompt = false
    @State private var showKeys = false
    @State private var message: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            GroupBoxView(title: "Cài đặt dịch") {
                labeled("Nhà cung cấp AI") {
                    Picker("Nhà cung cấp AI", selection: $s.provider) {
                        ForEach(ProviderKind.allCases) { k in Text(k.title).tag(k) }
                    }
                    .pickerStyle(.menu)
                }
                labeled("Model") {
                    HStack(spacing: 6) {
                        TextField("Tên model", text: Binding(get: { s.model }, set: { s.model = $0 }))
                            .textInputAutocapitalization(.never).disableAutocorrection(true)
                            .textFieldStyle(.roundedBorder)
                        if !s.provider.modelSuggestions.isEmpty {
                            Menu {
                                ForEach(s.provider.modelSuggestions, id: \.self) { m in Button(m) { s.model = m } }
                            } label: { Image(systemName: "chevron.down.circle") }
                        }
                    }
                }
                if s.provider == .openaiCompatible {
                    labeled("Base URL") {
                        TextField("https://…/v1", text: $s.baseURL)
                            .keyboardType(.URL).textInputAutocapitalization(.never).disableAutocorrection(true)
                            .textFieldStyle(.roundedBorder)
                    }
                }
                Stepper(value: $s.batchSize, in: 1...200) {
                    row("Cỡ batch", "\(s.batchSize) dòng")
                }
                Stepper(value: $s.perKey, in: 1...5) {
                    row("Gửi cùng lúc / key", "\(s.perKey)")
                }
                Stepper(value: $s.tokenCapK, in: 0...100_000, step: 50) {
                    row("Trần (nghìn token)", s.tokenCapK == 0 ? "Không giới hạn" : "\(s.tokenCapK)")
                }
                labeled("Thuật ngữ") {
                    Picker("Thuật ngữ", selection: $s.glossaryKey) {
                        Text("Không dùng thuật ngữ").tag(GlossaryStore.noneKey)
                        ForEach(topics) { t in Text(t.name).tag(t.id) }
                    }
                    .pickerStyle(.menu)
                }
                HStack(spacing: 8) {
                    Button("Quản lý thuật ngữ…") { showGlossary = true }.buttonStyle(SoftButtonStyle())
                    Button("Prompt dịch…") { showPrompt = true }
                        .buttonStyle(SoftButtonStyle(fill: Theme.promptButton, stroke: Theme.promptBorder))
                }
            }

            GroupBoxView(title: "Key dùng cho lần dịch này") {
                let list = keys.keys(for: s.provider)
                if list.isEmpty {
                    Text(s.provider == .openaiCompatible
                         ? "Chưa có key. Máy chủ tương thích không cần key thì vẫn dịch được."
                         : "Chưa có key: Cài đặt → Khóa API…")
                        .font(.system(size: 13)).foregroundColor(Theme.muted)
                } else {
                    ForEach(list) { k in
                        Toggle(isOn: Binding(get: { k.enabled }, set: { keys.setEnabled(k, $0) })) {
                            Text("\(k.label)  …\(k.hint)").font(.system(size: 14))
                        }
                        .disabled(engine.running)
                    }
                }
                Button("Khóa API…") { showKeys = true }.buttonStyle(SoftButtonStyle())
            }

            Button {
                if engine.running {
                    engine.stop()
                } else {
                    message = engine.start(project: project, config: s.engineConfig)
                }
            } label: {
                HStack {
                    Spacer()
                    if engine.stopping { ProgressView().tint(.white) }
                    Text(engine.running ? (engine.stopping ? "Đang dừng…" : "Dừng dịch") : "Bắt đầu dịch")
                    Spacer()
                }
            }
            .buttonStyle(PrimaryButtonStyle(color: engine.running ? Theme.danger : Theme.primary))
            .disabled(engine.stopping)

            if project.count(.failed) > 0 || project.count(.needsReview) > 0 {
                Button("Xử lý dòng lỗi…") { onOpenIssues() }.buttonStyle(SoftButtonStyle())
            }

            Text("Bản dịch y khoa cần người có chuyên môn rà soát.")
                .font(.system(size: 12)).foregroundColor(Theme.muted2)
        }
        .onAppear { topics = TopicItem.all() }
        .sheet(isPresented: $showGlossary, onDismiss: { topics = TopicItem.all() }) {
            GlossarySheet(selectedKey: $s.glossaryKey)
        }
        .sheet(isPresented: $showPrompt) { PromptSheet() }
        .sheet(isPresented: $showKeys) { KeysSheet() }
        .alert("Chưa thể dịch", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("Đóng", role: .cancel) {}
        } message: { Text(message ?? "") }
    }

    private func labeled<C: View>(_ title: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.system(size: 13)).foregroundColor(Theme.muted)
            content()
        }
    }

    private func row(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title).font(.system(size: 14))
            Spacer()
            Text(value).font(.system(size: 14, weight: .medium)).monospacedDigit()
        }
    }
}

struct TopicItem: Identifiable, Hashable {
    let id: String
    let name: String
    static func all() -> [TopicItem] { GlossaryStore.topics().map { TopicItem(id: $0.0, name: $0.1) } }
}
