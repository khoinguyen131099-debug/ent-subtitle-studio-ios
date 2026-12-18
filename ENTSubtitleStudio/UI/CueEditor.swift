// Sửa một phụ đề ngay ở mục 6. Xem thử: đổi chữ, kéo hai đầu thanh để chỉnh lúc hiện và lúc tắt.
import SwiftUI

/// Một câu có thể sửa: key là số thứ tự phụ đề (bản dịch bước 2) hoặc vị trí trong danh sách (bước 1, tệp khác).
struct EditableCue: Identifiable, Equatable {
    let key: Int
    var start: Double
    var end: Double
    var text: String
    var id: Int { key }
}

struct CueTimingSheet: View {
    let cue: EditableCue
    /// Giới hạn kéo: không lấn sang câu trước và sau quá xa.
    let lowerBound: Double
    let upperBound: Double
    /// Giây đang xem trên video gốc (nil khi video có đoạn làm chậm, lúc đó không quy đổi chính xác được).
    let playhead: Double?
    let title: String
    let onPlay: (Double, Double) -> Void
    let onSave: (EditableCue) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var start = 0.0
    @State private var end = 0.0

    var body: some View {
        NavigationStack {
            Form {
                Section("Chữ") {
                    TextEditor(text: $text).frame(minHeight: 90)
                }
                Section {
                    TimingBar(start: $start, end: $end, lower: lowerBound, upper: upperBound)
                        .frame(height: 64)
                        .padding(.vertical, 6)
                    HStack {
                        stepper("Bắt đầu", value: $start, min: lowerBound, max: end - 0.1)
                        Divider()
                        stepper("Kết thúc", value: $end, min: start + 0.1, max: upperBound)
                    }
                    if let p = playhead {
                        HStack {
                            Button("Bắt đầu = chỗ đang xem") { start = min(max(lowerBound, p), end - 0.1) }
                            Spacer()
                            Button("Kết thúc = chỗ đang xem") { end = max(min(upperBound, p), start + 0.1) }
                        }
                        .font(.footnote)
                        .buttonStyle(.borderless)
                    }
                    Button { onPlay(start, end) } label: { Label("Phát thử đoạn này", systemImage: "play.circle") }
                } header: {
                    Text("Thời gian · \(SRTText.timestamp(start)) → \(SRTText.timestamp(end))")
                } footer: {
                    Text("Kéo hai đầu thanh màu để chỉnh lúc phụ đề hiện và tắt, kéo giữa thanh để dời cả câu. Nút ± chỉnh từng 0,1 giây.")
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Hủy") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Lưu") {
                        var c = cue
                        c.text = text
                        c.start = start
                        c.end = end
                        onSave(c)
                        dismiss()
                    }
                }
            }
            .onAppear {
                text = cue.text
                start = cue.start
                end = cue.end
            }
        }
    }

    private func stepper(_ label: String, value: Binding<Double>, min lo: Double, max hi: Double) -> some View {
        VStack(spacing: 4) {
            Text(label).font(.caption).foregroundColor(Theme.muted)
            HStack(spacing: 10) {
                Button { value.wrappedValue = Swift.max(lo, value.wrappedValue - 0.1) } label: {
                    Image(systemName: "minus.circle.fill").font(.title3)
                }
                Text(String(format: "%.1f", value.wrappedValue)).monospacedDigit().frame(minWidth: 52)
                Button { value.wrappedValue = Swift.min(hi, value.wrappedValue + 0.1) } label: {
                    Image(systemName: "plus.circle.fill").font(.title3)
                }
            }
            .buttonStyle(.borderless)
        }
        .frame(maxWidth: .infinity)
    }
}

/// Thanh thời gian có hai tay nắm: kéo đầu trái (lúc hiện), đầu phải (lúc tắt), hoặc kéo giữa để dời cả câu.
struct TimingBar: View {
    @Binding var start: Double
    @Binding var end: Double
    let lower: Double
    let upper: Double
    @State private var dragOrigin: (Double, Double)? = nil

    var body: some View {
        GeometryReader { g in
            let span = max(0.5, upper - lower)
            let w = g.size.width
            let x0 = CGFloat((start - lower) / span) * w
            let x1 = CGFloat((end - lower) / span) * w
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.muted.opacity(0.18)).frame(height: 10)
                    .frame(maxHeight: .infinity)
                // tick mỗi giây
                ForEach(0..<min(Int(span) + 1, 60), id: \.self) { i in
                    let t = ceil(lower) + Double(i)
                    if t <= upper {
                        Rectangle().fill(Theme.muted.opacity(0.35))
                            .frame(width: 1, height: 14)
                            .offset(x: CGFloat((t - lower) / span) * w)
                    }
                }
                RoundedRectangle(cornerRadius: 6).fill(Theme.primary.opacity(0.35))
                    .frame(width: max(4, x1 - x0), height: 26)
                    .offset(x: x0)
                    .gesture(DragGesture(minimumDistance: 2).onChanged { v in
                        let o = dragOrigin ?? (start, end)
                        dragOrigin = o
                        let len = o.1 - o.0
                        var d = Double(v.translation.width / w) * span
                        d = max(lower - o.0, min(upper - o.1, d))
                        start = round1(o.0 + d)
                        end = round1(o.0 + d + len)
                    }.onEnded { _ in dragOrigin = nil })
                handle(at: x0) { x in
                    start = round1(min(end - 0.1, max(lower, lower + Double(x / w) * span)))
                }
                handle(at: x1) { x in
                    end = round1(max(start + 0.1, min(upper, lower + Double(x / w) * span)))
                }
            }
            .frame(maxHeight: .infinity)
            .coordinateSpace(name: "timingbar")
        }
    }

    private func round1(_ v: Double) -> Double { (v * 20).rounded() / 20 }

    private func handle(at x: CGFloat, move: @escaping (CGFloat) -> Void) -> some View {
        Capsule().fill(Theme.primary)
            .frame(width: 14, height: 40)
            .overlay(Capsule().stroke(Color.white, lineWidth: 2))
            .shadow(color: .black.opacity(0.2), radius: 3, y: 1)
            .frame(width: 44, height: 56)
            .contentShape(Rectangle())
            .offset(x: x - 22)
            .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .named("timingbar")).onChanged { v in
                move(v.location.x)
            })
    }
}

extension Array {
    subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil }
}
