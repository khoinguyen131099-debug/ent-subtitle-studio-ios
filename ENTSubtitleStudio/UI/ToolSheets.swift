// Khóa API, Prompt dịch, Quản lý thuật ngữ.
import SwiftUI

struct KeysSheet: View {
    @ObservedObject private var keys = KeyStore.shared
    @Environment(\.dismiss) private var dismiss
    @State private var provider: ProviderKind = TranslateSettings.shared.provider
    @State private var label = ""
    @State private var secret = ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Nhà cung cấp", selection: $provider) {
                        ForEach(ProviderKind.allCases) { k in Text(k.title).tag(k) }
                    }
                    TextField("Tên gợi nhớ (ví dụ: Key cá nhân)", text: $label)
                    SecureField("Dán khóa API vào đây", text: $secret)
                        .textInputAutocapitalization(.never).disableAutocorrection(true)
                    Button("Thêm khóa") {
                        keys.add(provider: provider, label: label.isEmpty ? "Key \(keys.keys(for: provider).count + 1)" : label,
                                 secret: secret.trimmingCharacters(in: .whitespacesAndNewlines))
                        label = ""
                        secret = ""
                    }
                    .disabled(secret.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                } header: {
                    Text("Thêm khóa")
                } footer: {
                    Text("Khóa được cất trong Keychain của máy này, không ghi vào dự án hay nhật ký và không đồng bộ sang máy khác.")
                }
                ForEach(ProviderKind.allCases) { kind in
                    let list = keys.keys(for: kind)
                    if !list.isEmpty {
                        Section(kind.title) {
                            ForEach(list) { k in
                                Toggle(isOn: Binding(get: { k.enabled }, set: { keys.setEnabled(k, $0) })) {
                                    VStack(alignment: .leading) {
                                        Text(k.label)
                                        Text("…\(k.hint)").font(.system(size: 12, design: .monospaced)).foregroundColor(Theme.muted)
                                    }
                                }
                            }
                            .onDelete { idx in idx.map { list[$0] }.forEach { keys.remove($0) } }
                        }
                    }
                }
            }
            .navigationTitle("Khóa API")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Xong") { dismiss() } } }
        }
    }
}

struct PromptSheet: View {
    @EnvironmentObject var project: ProjectModel
    @Environment(\.dismiss) private var dismiss
    @State private var general = PromptStore.load("chung")
    @State private var perFile = ""
    @State private var showBase = false
    @State private var drafting = false
    @State private var error: String? = nil

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextEditor(text: $general).frame(minHeight: 110)
                } header: {
                    Text("Yêu cầu chung cho mọi file")
                } footer: {
                    Text("Ví dụ: chủ đề, cách xưng hô, văn phong, thuật ngữ ưa dùng. Tối đa \(PromptStore.maxExtraChars) ký tự.")
                }
                if !project.isEmpty {
                    Section {
                        TextEditor(text: $perFile).frame(minHeight: 130)
                        Button {
                            Task { await draft() }
                        } label: {
                            HStack {
                                if drafting { ProgressView() }
                                Text(drafting ? "AI đang đọc bài…" : "Nhờ AI soạn đề xuất cho file này")
                            }
                        }
                        .disabled(drafting)
                    } header: {
                        Text("Yêu cầu riêng cho \(project.doc.sourceName ?? "file này")")
                    } footer: {
                        Text("AI đọc lướt cả bài rồi đề xuất; bạn đọc, sửa rồi bấm Lưu. Lần đề xuất này dùng một request với nhà cung cấp và khóa đang chọn.")
                    }
                }
                Section {
                    DisclosureGroup("Xem prompt gốc (không sửa được)", isExpanded: $showBase) {
                        Text(PromptStore.baseText).font(.system(size: 12, design: .monospaced)).textSelection(.enabled)
                    }
                }
            }
            .navigationTitle("Prompt dịch")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Hủy") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Lưu") {
                        PromptStore.save("chung", general)
                        if !project.isEmpty { PromptStore.save(PromptStore.fileKey(project.doc), perFile) }
                        dismiss()
                    }
                }
            }
            .onAppear { if !project.isEmpty { perFile = PromptStore.load(PromptStore.fileKey(project.doc)) } }
            .alert("Không soạn được", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
                Button("Đóng", role: .cancel) {}
            } message: { Text(error ?? "") }
        }
    }

    private func draft() async {
        let s = TranslateSettings.shared
        let key = KeyStore.shared.keys(for: s.provider).first(where: { $0.enabled }).flatMap { KeyStore.shared.secret(for: $0) } ?? ""
        if key.isEmpty && s.provider != .openaiCompatible {
            error = "Chưa có khóa API nào đang bật cho \(s.provider.title)."
            return
        }
        drafting = true
        defer { drafting = false }
        do {
            perFile = try await PromptStore.draft(doc: project.doc, kind: s.provider, model: s.model, key: key, baseURL: s.baseURL)
            project.addLog("AI đã soạn đề xuất yêu cầu dịch cho file này.")
        } catch let f as ProviderFailure {
            error = f.status == -1 ? f.code : f.message
        } catch {
            self.error = error.localizedDescription
        }
    }
}

struct GlossarySheet: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var selectedKey: String
    @State private var topics: [TopicItem] = []
    @State private var key = ""
    @State private var topic: GlossaryTopic? = nil
    @State private var newName = ""
    @State private var askNew = false
    @State private var confirmDelete = false
    @State private var dirty = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Chủ đề", selection: $key) {
                        ForEach(topics) { t in Text(t.name).tag(t.id) }
                    }
                    HStack {
                        Button("Chủ đề mới…") { askNew = true }
                        Spacer()
                        Button("Xóa chủ đề", role: .destructive) { confirmDelete = true }.disabled(topic == nil)
                    }
                    .buttonStyle(.borderless)
                } footer: {
                    Text("Các chủ đề được lưu thành tệp JSON trong thư mục \"Thuat ngu\" của app, mở được bằng app Tệp.")
                }
                if topic != nil {
                    Section("Thuật ngữ (\(topic?.terms.count ?? 0))") {
                        ForEach(Array((topic?.terms ?? []).indices), id: \.self) { i in
                            VStack(spacing: 4) {
                                TextField("Tiếng Anh", text: termBinding(i, \.en))
                                    .textInputAutocapitalization(.never).disableAutocorrection(true)
                                TextField("Tiếng Việt", text: termBinding(i, \.vi))
                                TextField("Ghi chú", text: termBinding(i, \.note)).font(.system(size: 13)).foregroundColor(Theme.muted)
                            }
                        }
                        .onDelete { idx in topic?.terms.remove(atOffsets: idx); dirty = true }
                        Button("Thêm thuật ngữ") {
                            topic?.terms.append(GlossaryTerm(en: "", vi: "", note: ""))
                            dirty = true
                        }
                    }
                }
            }
            .navigationTitle("Quản lý thuật ngữ")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Đóng") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Lưu") { save(); selectedKey = key; dismiss() }.disabled(topic == nil)
                }
            }
            .onAppear {
                topics = TopicItem.all()
                key = topics.contains(where: { $0.id == selectedKey }) ? selectedKey : (topics.first?.id ?? "")
                topic = GlossaryStore.load(key)
            }
            .onChange(of: key) { k in
                if dirty { save() }
                topic = GlossaryStore.load(k)
                dirty = false
            }
            .alert("Tên chủ đề mới", isPresented: $askNew) {
                TextField("Ví dụ: Thanh quản", text: $newName)
                Button("Tạo") {
                    let name = newName.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !name.isEmpty, let k = try? GlossaryStore.newTopic(name: name) {
                        if dirty { save() }
                        topics = TopicItem.all()
                        key = k
                    }
                    newName = ""
                }
                Button("Hủy", role: .cancel) { newName = "" }
            }
            .confirmationDialog("Xóa chủ đề \"\(topic?.name ?? "")\"?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Xóa", role: .destructive) {
                    GlossaryStore.delete(key)
                    dirty = false
                    topics = TopicItem.all()
                    if selectedKey == key { selectedKey = GlossaryStore.noneKey }
                    key = topics.first?.id ?? ""
                    topic = GlossaryStore.load(key)
                }
            }
        }
    }

    private func termBinding(_ i: Int, _ path: WritableKeyPath<GlossaryTerm, String>) -> Binding<String> {
        Binding(
            get: { (topic?.terms.indices.contains(i) ?? false) ? topic!.terms[i][keyPath: path] : "" },
            set: { v in
                guard topic?.terms.indices.contains(i) ?? false else { return }
                topic?.terms[i][keyPath: path] = v
                dirty = true
            })
    }

    private func save() {
        guard var t = topic, !key.isEmpty else { return }
        t.terms = t.terms.filter { !$0.en.trimmingCharacters(in: .whitespaces).isEmpty || !$0.vi.trimmingCharacters(in: .whitespaces).isEmpty }
        try? GlossaryStore.save(key, t)
        dirty = false
    }
}
