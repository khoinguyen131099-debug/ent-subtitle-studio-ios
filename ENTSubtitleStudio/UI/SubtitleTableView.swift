// Bảng phụ đề: ID | Bắt đầu | Kết thúc | Phụ đề tiếng Anh | Bản dịch tiếng Việt | Trạng thái.
// Chạm một dòng để xem và sửa bản dịch. Trên iPhone (màn hẹp) mỗi phụ đề là một thẻ.
import SwiftUI

struct SubtitleTableView: View {
    @EnvironmentObject var project: ProjectModel
    @Binding var selected: Int?
    @Binding var scrollRequest: Int?
    var onOpen: (Int) -> Void
    @Environment(\.horizontalSizeClass) private var hsc

    private let idW: CGFloat = 54, timeW: CGFloat = 120, statusW: CGFloat = 112
    /// Bảng hẹp (iPad cầm dọc): gộp Bắt đầu/Kết thúc thành một cột Thời gian, mỗi mốc một dòng.
    @State private var tableWidth: CGFloat = 1000
    private var narrow: Bool { tableWidth < 820 }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 0, pinnedViews: [.sectionHeaders]) {
                    Section(header: hsc == .compact ? nil : header) {
                        ForEach(project.doc.entries) { e in
                            Group {
                                if hsc == .compact { card(e) } else { row(e) }
                            }
                            .id(e.position)
                            .contentShape(Rectangle())
                            .onTapGesture { onOpen(e.position) }
                        }
                    }
                }
            }
            .background(Theme.panel)
            .background(GeometryReader { g in
                Color.clear
                    .onAppear { tableWidth = g.size.width }
                    .onChange(of: g.size.width) { w in tableWidth = w }
            })
            .onChange(of: scrollRequest) { pos in
                guard let pos = pos else { return }
                withAnimation(.easeInOut(duration: 0.25)) { proxy.scrollTo(pos, anchor: .center) }
                DispatchQueue.main.async { scrollRequest = nil }
            }
        }
    }

    private var header: some View {
        HStack(spacing: 0) {
            cell("ID", width: idW)
            if narrow {
                cell("Thời gian", width: timeW)
            } else {
                cell("Bắt đầu", width: timeW)
                cell("Kết thúc", width: timeW)
            }
            cell("Phụ đề tiếng Anh", width: nil)
            cell("Bản dịch tiếng Việt", width: nil)
            cell("Trạng thái", width: statusW)
        }
        .font(.system(size: 13, weight: .semibold))
        .foregroundColor(Theme.muted)
        .background(Theme.header)
        .overlay(Rectangle().frame(height: 1).foregroundColor(Theme.borderStrong), alignment: .bottom)
    }

    private func cell(_ text: String, width: CGFloat?) -> some View {
        Text(text)
            .lineLimit(1)
            .padding(.horizontal, 8).padding(.vertical, 8)
            .frame(width: width, alignment: .leading)
            .frame(maxWidth: width == nil ? .infinity : width, alignment: .leading)
    }

    private func background(_ e: SubtitleEntry) -> Color {
        if selected == e.position { return Theme.selectedTab }
        if e.parseError { return Theme.rowFailed }
        return Theme.rowColor(e.status)
    }

    private func timeText(_ t: String) -> some View {
        Text(t).font(.system(size: 13, design: .monospaced))
            .lineLimit(1).minimumScaleFactor(0.75)
    }

    private func row(_ e: SubtitleEntry) -> some View {
        HStack(alignment: .top, spacing: 0) {
            Text(e.displayID).monospacedDigit()
                .padding(8).frame(width: idW, alignment: .leading)
            if narrow {
                VStack(alignment: .leading, spacing: 2) {
                    timeText(e.startTimestamp)
                    timeText(e.endTimestamp).foregroundColor(Theme.muted)
                }
                .padding(8).frame(width: timeW, alignment: .leading)
            } else {
                timeText(e.startTimestamp)
                    .padding(8).frame(width: timeW, alignment: .leading)
                timeText(e.endTimestamp)
                    .padding(8).frame(width: timeW, alignment: .leading)
            }
            Text(e.parseError ? e.rawBlock.joined(separator: "\n") : e.originalText)
                .foregroundColor(e.parseError ? Theme.danger : Theme.text)
                .padding(8).frame(maxWidth: .infinity, alignment: .leading)
            Text(e.translatedText)
                .padding(8).frame(maxWidth: .infinity, alignment: .leading)
            statusView(e)
                .padding(8).frame(width: statusW, alignment: .leading)
        }
        .font(.system(size: 14))
        .fixedSize(horizontal: false, vertical: true)
        .background(background(e))
        .overlay(Rectangle().frame(height: 1).foregroundColor(Theme.border), alignment: .bottom)
    }

    private func card(_ e: SubtitleEntry) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text("#\(e.displayID)").font(.system(size: 13, weight: .semibold))
                Text("\(e.startTimestamp) → \(e.endTimestamp)").font(.system(size: 12, design: .monospaced))
                    .foregroundColor(Theme.muted)
                Spacer()
                statusView(e)
            }
            Text(e.parseError ? e.rawBlock.joined(separator: "\n") : e.originalText)
                .font(.system(size: 14)).foregroundColor(e.parseError ? Theme.danger : Theme.muted)
            if e.hasTranslation {
                Text(e.translatedText).font(.system(size: 15))
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(background(e))
        .overlay(Rectangle().frame(height: 1).foregroundColor(Theme.border), alignment: .bottom)
    }

    private func statusView(_ e: SubtitleEntry) -> some View {
        let label = e.parseError ? "Lỗi cấu trúc" : e.status.label
        let color = e.parseError ? Theme.danger : Theme.statusColor(e.status)
        return HStack(spacing: 4) {
            if e.status == .translating { ProgressView().scaleEffect(0.7) }
            Text(label).font(.system(size: 13, weight: .medium)).foregroundColor(color)
        }
    }
}
