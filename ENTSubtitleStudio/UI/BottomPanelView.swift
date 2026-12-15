// Khung dưới: Tiến độ, số dòng đã dịch, token, Nhật ký / Lỗi (như bottom_panel.py).
import SwiftUI
import UIKit

struct BottomPanelView: View {
    @EnvironmentObject var project: ProjectModel
    @EnvironmentObject var engine: TranslationEngine
    @State private var tab = 0

    var body: some View {
        let total = project.doc.entries.filter { $0.isTranslatable }.count
        let done = project.translatedCount
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 14) {
                Text("Tiến độ").font(.system(size: 13, weight: .semibold)).foregroundColor(Theme.groupTitle)
                ProgressView(value: Double(done), total: Double(max(total, 1)))
                    .tint(Theme.progress)
                    .frame(maxWidth: 260)
                Text("Đã dịch: \(done) / \(total)").monospacedDigit()
                Text("Token đã dùng: \(project.tokensIn + project.tokensOut)").monospacedDigit().foregroundColor(Theme.muted)
                Spacer(minLength: 0)
            }
            .font(.system(size: 13))
            Text("Tổng \(project.doc.entries.count) | Hoàn thành \(project.count(.completed)) | Cần xem lại \(project.count(.needsReview)) | Đang dịch \(project.count(.translating)) | Chờ dịch \(project.count(.pending)) | Lỗi \(project.count(.failed))")
                .font(.system(size: 12)).foregroundColor(Theme.muted).lineLimit(1).minimumScaleFactor(0.7)
            HStack {
                Picker("", selection: $tab) {
                    Text("Nhật ký").tag(0)
                    Text("Lỗi (\(project.errorLines.count))").tag(1)
                }
                .pickerStyle(.segmented).frame(maxWidth: 260)
                Spacer()
                if tab == 1 && !project.errorLines.isEmpty {
                    Button("Chép lỗi") {
                        UIPasteboard.general.string = project.errorLines.map { line($0) }.joined(separator: "\n")
                    }
                    .buttonStyle(SoftButtonStyle())
                }
            }
            logView(tab == 0 ? project.log : project.errorLines)
        }
        .padding(.horizontal, 10).padding(.vertical, 6)
        .background(Theme.header)
        .overlay(Rectangle().frame(height: 1).foregroundColor(Theme.borderStrong), alignment: .top)
    }

    private static let timeFormat: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        return f
    }()

    private func line(_ l: LogLine) -> String { "[\(BottomPanelView.timeFormat.string(from: l.time))] \(l.text)" }

    private func logView(_ lines: [LogLine]) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    if lines.isEmpty {
                        Text(tab == 0 ? "Nhật ký hoạt động…" : "Chưa có lỗi.").foregroundColor(Theme.muted2)
                    }
                    ForEach(lines) { l in
                        Text(line(l))
                            .foregroundColor(l.isError ? Theme.danger : Theme.text)
                            .textSelection(.enabled)
                            .id(l.id)
                    }
                }
                .font(.system(size: 12, design: .monospaced))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(6)
            }
            .background(RoundedRectangle(cornerRadius: 6).fill(Theme.panel))
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(Theme.border))
            .onChange(of: lines.count) { _ in
                if let last = lines.last { proxy.scrollTo(last.id, anchor: .bottom) }
            }
        }
    }
}
