// Màn hình "Làm nhiều video": chọn nhiều video rồi bấm một nút để app tự làm lần lượt từng video.
import SwiftUI
import UniformTypeIdentifiers

/// Hai lựa chọn dùng chung: báo khi xong và chạy tiếp khi tắt màn hình.
struct BackgroundJobRows: View {
    @ObservedObject private var n = JobNotifier.shared

    var body: some View {
        Toggle("Báo khi xong", isOn: $n.notify)
        Toggle("Chạy tiếp khi tắt màn hình", isOn: $n.keepAlive)
        Text(n.keepAlive
             ? "App phát một luồng âm thanh im lặng để iOS không tạm dừng khi bạn khóa máy hay mở app khác. Tốn pin hơn; nên cắm sạc khi làm dài. Máy nóng hoặc thiếu bộ nhớ thì iOS vẫn có thể dừng app."
             : "Tắt: iOS chỉ cho chạy nền khoảng 30 giây, nên cần để màn hình sáng và mở app.")
            .font(.footnote).foregroundColor(Theme.muted)
    }
}

struct BatchView: View {
    @ObservedObject private var runner = BatchRunner.shared
    @ObservedObject private var capture = CaptureSettings.shared
    @ObservedObject private var library = VideoLibrary.shared
    @Environment(\.dismiss) private var dismiss
    @State private var picking = false
    @State private var pickLibrary = false
    @State private var askCapCut = false
    @State private var askDraft = false
    @State private var estimate: (Int, Int) = (0, 0)
    @ObservedObject private var tsettings = TranslateSettings.shared

    var body: some View {
        NavigationStack {
            List {
                Section {
                    stepRow(1, "Lấy phụ đề", capture.source.title, on: .constant(true), fixed: true)
                    stepRow(2, "Dịch sang tiếng Việt", "Bỏ qua nếu phụ đề đã là tiếng Việt", on: $runner.doTranslate)
                    if runner.doTranslate {
                        Toggle(isOn: $runner.autoDraft) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Tự nhờ AI soạn lời dặn cho mỗi video")
                                Text("AI đọc lướt phụ đề rồi viết chủ đề, thuật ngữ, văn phong riêng trước khi dịch")
                                    .font(.footnote).foregroundColor(Theme.muted)
                            }
                        }
                        .disabled(runner.running)
                        .padding(.leading, 18)
                    }
                    stepRow(3, "Tạo giọng đọc", "Giọng đang chọn ở bước 3", on: $runner.doVoice)
                    stepRow(4, "Xuất video", "Kiểu chữ, âm lượng, logo… như bước 4", on: $runner.doRender)
                    Toggle("Thêm kết quả vào mục 7. Video", isOn: $runner.addToLibrary)
                } header: {
                    Text("Các bước cho mỗi video")
                } footer: {
                    Text("Mỗi bước dùng đúng cài đặt bạn đang chọn ở bước đó. Phụ đề, bản dịch và giọng đọc lưu ở Tệp > ENT Subtitle Studio > Làm nhiều video; video xuất lưu như ở bước 4. Phiên đang mở ở bước 2 không bị đổi.")
                }
                Section("Khi chạy lâu") { BackgroundJobRows() }
                Section {
                    if runner.jobs.isEmpty {
                        Text("Chưa có video nào. Bấm Thêm video.").foregroundColor(Theme.muted)
                    }
                    ForEach(runner.jobs) { j in jobRow(j) }
                        .onDelete { idx in idx.map { runner.jobs[$0].id }.forEach { runner.remove($0) } }
                } header: {
                    HStack {
                        Text("Video (\(runner.jobs.count))")
                        Spacer()
                        Menu {
                            Button { picking = true } label: { Label("Từ ứng dụng Tệp", systemImage: "folder") }
                            Button { pickLibrary = true } label: { Label("Từ mục 7. Video", systemImage: "play.tv") }
                                .disabled(library.items.isEmpty)
                        } label: { Label("Thêm video", systemImage: "plus") }
                        .textCase(nil)
                    }
                }
            }
            .navigationTitle("Làm nhiều video")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Đóng") { dismiss() } }
                ToolbarItemGroup(placement: .bottomBar) {
                    if runner.jobs.contains(where: { $0.state.finished }) && !runner.running {
                        Menu("Dọn") {
                            Button("Chạy lại video lỗi") { runner.retryFailed() }
                            Button("Bỏ video đã xong khỏi danh sách") { runner.clearFinished() }
                        }
                    }
                    Spacer()
                    if runner.running {
                        Button(role: .destructive) { runner.stop() } label: {
                            Label(runner.stopping ? "Đang dừng…" : "Dừng", systemImage: "stop.fill")
                        }
                        .disabled(runner.stopping)
                    } else {
                        Button {
                            if runner.doTranslate && runner.autoDraft {
                                Task {
                                    estimate = await runner.draftEstimate()
                                    askDraft = true
                                }
                            } else {
                                startOrAskCapCut()
                            }
                        } label: {
                            Label("Bắt đầu \(runner.waitingCount) video", systemImage: "play.fill").bold()
                        }
                        .disabled(runner.waitingCount == 0)
                    }
                }
            }
            .fileImporter(isPresented: $picking, allowedContentTypes: [.movie, .video, .mpeg4Movie, .quickTimeMovie, .audio],
                          allowsMultipleSelection: true) { r in
                if case .success(let urls) = r { runner.add(urls) }
            }
            .sheet(isPresented: $pickLibrary) {
                LibraryPicker { runner.addFromLibrary($0) }
            }
            .alert("Soạn lời dặn dịch bằng AI", isPresented: $askDraft) {
                Button("Tiếp tục") { DispatchQueue.main.async { startOrAskCapCut() } }
                Button("Hủy", role: .cancel) {}
            } message: {
                Text("Trước khi dịch, mỗi video gửi thêm một lượt phụ đề đã lấy mẫu tới \(tsettings.provider.title), model \(tsettings.model), bằng khóa API của bạn để soạn lời dặn riêng. Ước tính khoảng \(estimate.0.formatted()) token cho \(runner.waitingCount) video (nhiều nhất khoảng \(estimate.1.formatted())), chưa kể phần dịch. Video đã có yêu cầu riêng bạn tự viết thì giữ nguyên, không soạn lại.")
            }
            .alert("Gửi âm thanh lên mạng", isPresented: $askCapCut) {
                Button("Gửi \(runner.waitingCount) video lên CapCut") { runner.start() }
                Button("Hủy", role: .cancel) {}
            } message: {
                Text("Âm thanh của \(runner.waitingCount) video sẽ được gửi lên máy chủ của CapCut để nhận dạng. Đây là cách gọi không chính thức, CapCut có thể đổi hoặc chặn bất cứ lúc nào. Đừng dùng với video có thông tin bệnh nhân chưa được phép chia sẻ. Muốn nhận dạng ngay trên máy thì đổi ở cài đặt bước 1.")
            }
        }
    }

    private func startOrAskCapCut() {
        if capture.source == .capcut { askCapCut = true } else { runner.start() }
    }

    private func stepRow(_ n: Int, _ title: String, _ sub: String, on: Binding<Bool>, fixed: Bool = false) -> some View {
        Toggle(isOn: on) {
            VStack(alignment: .leading, spacing: 2) {
                Text("\(n). \(title)")
                Text(sub).font(.footnote).foregroundColor(Theme.muted)
            }
        }
        .disabled(fixed || runner.running)
    }

    @ViewBuilder
    private func jobRow(_ j: BatchJob) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                icon(j.state)
                Text(j.name).font(.subheadline.weight(.semibold)).lineLimit(2)
                Spacer(minLength: 0)
                Text(label(j.state)).font(.caption).foregroundColor(Theme.muted)
            }
            if case .working = j.state {
                ProgressView(value: min(1, max(0, j.progress))).tint(Theme.progress)
            }
            if !j.detail.isEmpty && j.state != .done {
                Text(j.detail).font(.caption).foregroundColor(isError(j.state) ? Theme.danger : Theme.muted).lineLimit(3)
            }
            if j.state == .done && !j.outputs.isEmpty {
                Text(j.outputs.map { $0.lastPathComponent }.joined(separator: " · "))
                    .font(.caption).foregroundColor(Theme.muted).lineLimit(3)
            }
        }
        .padding(.vertical, 2)
    }

    private func isError(_ s: BatchState) -> Bool {
        if case .failed = s { return true }
        return false
    }

    private func label(_ s: BatchState) -> String {
        switch s {
        case .waiting: return "Đang chờ"
        case .working(let step): return step.title
        case .done: return "Xong"
        case .failed: return "Lỗi"
        case .stopped: return "Đã dừng"
        }
    }

    @ViewBuilder
    private func icon(_ s: BatchState) -> some View {
        switch s {
        case .waiting: Image(systemName: "clock").foregroundColor(Theme.muted)
        case .working: ProgressView().controlSize(.small)
        case .done: Image(systemName: "checkmark.circle.fill").foregroundColor(.green)
        case .failed: Image(systemName: "exclamationmark.triangle.fill").foregroundColor(Theme.danger)
        case .stopped: Image(systemName: "stop.circle").foregroundColor(Theme.muted)
        }
    }
}

/// Chọn nhiều video trong mục 7. Video.
private struct LibraryPicker: View {
    let onPick: ([VideoItem]) -> Void
    @ObservedObject private var library = VideoLibrary.shared
    @Environment(\.dismiss) private var dismiss
    @State private var chosen: Set<UUID> = []

    var body: some View {
        NavigationStack {
            List(library.items) { v in
                Button {
                    if chosen.contains(v.id) { chosen.remove(v.id) } else { chosen.insert(v.id) }
                } label: {
                    HStack {
                        Image(systemName: chosen.contains(v.id) ? "checkmark.circle.fill" : "circle")
                            .foregroundColor(chosen.contains(v.id) ? Theme.primary : Theme.muted)
                        Text(v.title).foregroundColor(Theme.text)
                    }
                }
            }
            .navigationTitle("Chọn video")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Hủy") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Thêm \(chosen.count)") {
                        onPick(library.items.filter { chosen.contains($0.id) })
                        dismiss()
                    }
                    .disabled(chosen.isEmpty)
                }
            }
        }
    }
}
