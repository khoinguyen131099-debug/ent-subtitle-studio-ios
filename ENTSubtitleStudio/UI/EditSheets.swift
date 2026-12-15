// Cửa sổ sửa bản dịch một dòng, chọn cách xuất, danh sách lỗi.
import SwiftUI

struct EditSheet: View {
    @EnvironmentObject var project: ProjectModel
    @Environment(\.dismiss) private var dismiss
    @State var position: Int
    var onMove: (Int) -> Void
    @State private var text = ""
    @State private var loaded = false

    private var entry: SubtitleEntry? { project.index(of: position).map { project.doc.entries[$0] } }

    var body: some View {
        NavigationStack {
            Form {
                if let e = entry {
                    Section("Phụ đề #\(e.displayID) · \(e.startTimestamp) → \(e.endTimestamp)") {
                        Text(e.parseError ? e.rawBlock.joined(separator: "\n") : e.originalText)
                            .textSelection(.enabled)
                            .foregroundColor(e.parseError ? Theme.danger : Theme.text)
                        HStack {
                            Text("Trạng thái").foregroundColor(Theme.muted)
                            Spacer()
                            Text(e.status.label).foregroundColor(Theme.statusColor(e.status))
                        }
                        if !e.reviewFlags.isEmpty {
                            Text(e.reviewFlags.map { Validation.flagLabels[$0] ?? $0 }.joined(separator: " · "))
                                .font(.system(size: 13)).foregroundColor(Theme.statusColor(.needsReview))
                        }
                    }
                    Section("Bản dịch tiếng Việt") {
                        TextEditor(text: $text)
                            .frame(minHeight: 120)
                            .disabled(!project.canEdit(position))
                        if e.parseError {
                            Text("Khối này sai cấu trúc nên không sửa được; khi xuất sẽ giữ nguyên văn.")
                                .font(.system(size: 13)).foregroundColor(Theme.muted)
                        } else if e.status == .translating {
                            Text("Dòng này đang được dịch; hãy sửa sau khi xong.")
                                .font(.system(size: 13)).foregroundColor(Theme.muted)
                        }
                    }
                }
            }
            .navigationTitle("Sửa bản dịch")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Đóng") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Lưu") { save(); dismiss() }.disabled(!project.canEdit(position))
                }
                ToolbarItemGroup(placement: .bottomBar) {
                    Button("◀ Trước") { move(-1) }.disabled(neighbor(-1) == nil)
                    Spacer()
                    Button("Sau ▶") { move(1) }.disabled(neighbor(1) == nil)
                }
            }
            .onAppear { if !loaded { text = entry?.translatedText ?? ""; loaded = true } }
        }
    }

    private func neighbor(_ step: Int) -> Int? {
        guard let i = project.index(of: position) else { return nil }
        let j = i + step
        return project.doc.entries.indices.contains(j) ? project.doc.entries[j].position : nil
    }

    private func save() {
        guard let e = entry, project.canEdit(position) else { return }
        if Validation.canonical(text) != e.translatedText { project.edit(position: position, text: text) }
    }

    private func move(_ step: Int) {
        save()
        guard let next = neighbor(step) else { return }
        position = next
        text = entry?.translatedText ?? ""
        onMove(next)
    }
}

struct ExportOptionsSheet: View {
    @EnvironmentObject var project: ProjectModel
    @Environment(\.dismiss) private var dismiss
    var onExport: (UntranslatedPolicy, ExportEncoding) -> Void
    @State private var englishForUntranslated = true
    @State private var keepEncoding = true

    var body: some View {
        NavigationStack {
            Form {
                let left = project.doc.untranslatedCount
                if left > 0 {
                    Section {
                        Picker("Dòng chưa dịch", selection: $englishForUntranslated) {
                            Text("Giữ tiếng Anh").tag(true)
                            Text("Để trống").tag(false)
                        }
                        .pickerStyle(.inline)
                    } header: {
                        Text("Còn \(left) dòng chưa có bản dịch")
                    }
                }
                if !project.doc.isPlainUTF8 {
                    Section {
                        Picker("Bảng mã", selection: $keepEncoding) {
                            Text("Giữ bảng mã gốc (\(project.doc.encodingName))").tag(true)
                            Text("Chuyển sang UTF-8").tag(false)
                        }
                        .pickerStyle(.inline)
                    } header: {
                        Text("File gốc không phải UTF-8 thuần")
                    }
                }
                Section {
                    Text("ID, thời gian và cách xuống dòng của file gốc được giữ nguyên; chỉ phần chữ được thay bằng bản dịch.")
                        .font(.system(size: 13)).foregroundColor(Theme.muted)
                }
            }
            .navigationTitle("Xuất phụ đề")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Hủy") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Xuất") {
                        onExport(englishForUntranslated ? .english : .blank,
                                 project.doc.isPlainUTF8 || !keepEncoding ? .utf8 : .original)
                    }
                }
            }
        }
    }
}

struct IssuesSheet: View {
    @EnvironmentObject var project: ProjectModel
    @EnvironmentObject var engine: TranslationEngine
    @Environment(\.dismiss) private var dismiss
    var onJump: (Int) -> Void

    var body: some View {
        NavigationStack {
            List {
                if !project.doc.issues.isEmpty {
                    Section("Lỗi trong file SRT (\(project.doc.errors.count) nghiêm trọng, \(project.doc.warnings.count) cảnh báo)") {
                        ForEach(project.doc.issues) { issue in
                            Button {
                                if let p = issue.position { onJump(p) }
                            } label: {
                                HStack(alignment: .top, spacing: 8) {
                                    Image(systemName: issue.severity == .error ? "xmark.octagon.fill" : "exclamationmark.triangle.fill")
                                        .foregroundColor(issue.severity == .error ? Theme.danger : Theme.statusColor(.needsReview))
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(issue.location).font(.system(size: 13, weight: .semibold))
                                        Text(issue.message).font(.system(size: 13))
                                    }
                                }
                                .foregroundColor(Theme.text)
                            }
                        }
                    }
                }
                let failed = project.doc.entries.filter { $0.status == .failed }
                let review = project.doc.entries.filter { $0.status == .needsReview }
                Section {
                    Button("Đặt lại \(failed.count) dòng lỗi để dịch lại") {
                        project.resetForRetranslate([.failed])
                        dismiss()
                    }
                    .disabled(failed.isEmpty || engine.running)
                    Button("Đặt lại \(review.count) dòng cần xem lại để dịch lại") {
                        project.resetForRetranslate([.needsReview])
                        dismiss()
                    }
                    .disabled(review.isEmpty || engine.running)
                } header: {
                    Text("Dòng dịch lỗi hoặc cần xem lại")
                } footer: {
                    Text("Sau khi đặt lại, bấm \"Bắt đầu dịch\" để gửi các dòng này đi dịch lần nữa.")
                }
                ForEach(failed + review) { e in
                    Button { onJump(e.position) } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("#\(e.displayID) · \(e.status.label)").font(.system(size: 13, weight: .semibold))
                                .foregroundColor(Theme.statusColor(e.status))
                            Text(e.originalText).font(.system(size: 13)).foregroundColor(Theme.text).lineLimit(2)
                            if !e.reviewFlags.isEmpty {
                                Text(e.reviewFlags.map { Validation.flagLabels[$0] ?? $0 }.joined(separator: " · "))
                                    .font(.system(size: 12)).foregroundColor(Theme.muted)
                            }
                        }
                    }
                }
            }
            .navigationTitle("Lỗi")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Xong") { dismiss() } } }
        }
    }
}
