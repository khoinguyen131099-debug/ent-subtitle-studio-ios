// Phần giao diện dùng chung cho bước 1, 3, 4: khung nhật ký, hàng chọn tệp, ô số.
import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct StepLogPanel: View {
    let title: String
    let lines: [LogLine]
    var progress: Double? = nil
    var stage: String = ""

    private static let timeFormat: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        return f
    }()

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 12) {
                Text(title).font(.system(size: 13, weight: .semibold)).foregroundColor(Theme.groupTitle)
                if let p = progress {
                    ProgressView(value: p).tint(Theme.progress).frame(maxWidth: 240)
                }
                Text(stage).font(.system(size: 13)).foregroundColor(Theme.muted).lineLimit(1)
                Spacer(minLength: 0)
                if lines.contains(where: { $0.isError }) {
                    Button("Chép lỗi") {
                        UIPasteboard.general.string = lines.filter { $0.isError }.map { text($0) }.joined(separator: "\n")
                    }
                    .buttonStyle(SoftButtonStyle())
                }
            }
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        if lines.isEmpty { Text("Nhật ký hoạt động…").foregroundColor(Theme.muted2) }
                        ForEach(lines) { l in
                            Text(text(l)).foregroundColor(l.isError ? Theme.danger : Theme.text)
                                .textSelection(.enabled).id(l.id)
                        }
                    }
                    .font(.system(size: 12, design: .monospaced))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(6)
                }
                .frame(minHeight: 70, maxHeight: 140)
                .background(RoundedRectangle(cornerRadius: 6).fill(Theme.panel))
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Theme.border))
                .onChange(of: lines.count) { _ in
                    if let last = lines.last { proxy.scrollTo(last.id, anchor: .bottom) }
                }
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 6)
        .background(Theme.header)
        .overlay(Rectangle().frame(height: 1).foregroundColor(Theme.borderStrong), alignment: .top)
    }

    private func text(_ l: LogLine) -> String { "[\(StepLogPanel.timeFormat.string(from: l.time))] \(l.text)" }
}

/// Hàng hiển thị tệp đã chọn và nút chọn.
struct FileRow: View {
    let label: String
    let name: String
    let button: String
    let action: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Text(label).foregroundColor(Theme.muted).frame(width: 92, alignment: .leading)
            Text(name.isEmpty ? "Chưa chọn" : name)
                .lineLimit(1).truncationMode(.middle)
                .foregroundColor(name.isEmpty ? Theme.muted2 : Theme.text)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button(button, action: action).buttonStyle(SoftButtonStyle())
        }
    }
}

/// Ô chỉnh số có nhãn (dùng Stepper cho gọn trên iPad).
struct NumberRow: View {
    let label: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let step: Double
    var format = "%.1f"
    var suffix = ""

    var body: some View {
        Stepper(value: $value, in: range, step: step) {
            HStack {
                Text(label)
                Spacer()
                Text(String(format: format, value) + suffix).monospacedDigit().foregroundColor(Theme.muted)
            }
        }
    }
}

/// Thanh trượt phần trăm có nhãn.
struct PercentRow: View {
    let label: String
    @Binding var value: Double
    var range: ClosedRange<Double> = 0...2

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(label)
                Spacer()
                Text("\(Int((value * 100).rounded()))%").monospacedDigit().foregroundColor(Theme.muted)
            }
            Slider(value: $value, in: range, step: 0.05)
        }
    }
}

extension UTType {
    static var mediaFiles: [UTType] { [.movie, .video, .audio, .mpeg4Movie, .quickTimeMovie, .mpeg4Audio, .mp3] }
}
