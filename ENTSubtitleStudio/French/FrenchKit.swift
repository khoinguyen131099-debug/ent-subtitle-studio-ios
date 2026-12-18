// Mảnh giao diện dùng chung cho các phần luyện thêm của mục 8:
// khung màn hình, hàng phím dấu tiếng Pháp, chữ chạm để tra từ, bảng tra từ, chấm từng từ.
import SwiftUI

// MARK: - Mở công cụ

enum FrenchTool: String, Identifiable, CaseIterable {
    case cards, listen, dictee, speak, verbs, topics, remind
    var id: String { rawValue }
}

struct FrenchToolTarget: Identifiable, Equatable {
    let tool: FrenchTool
    var topic: String? = nil
    var id: String { tool.rawValue + (topic ?? "") }
}

struct LookupItem: Identifiable, Equatable {
    let id = UUID()
    let word: String
    var sentence: String = ""
}

/// Tham số chạy thử trên máy ảo (chỉ bản Debug).
enum FrenchDemo {
    static func arg(_ name: String) -> String? {
        #if DEBUG
        let a = ProcessInfo.processInfo.arguments
        if let i = a.firstIndex(of: name), i + 1 < a.count { return a[i + 1] }
        #endif
        return nil
    }
}

// MARK: - Khung màn hình

struct FrenchToolFrame<Content: View, Trailing: View>: View {
    let title: String
    var subtitle: String = ""
    @ViewBuilder var trailing: () -> Trailing
    @ViewBuilder var content: () -> Content
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var look = FrenchLook.shared

    var body: some View {
        ZStack {
            FP.bg.ignoresSafeArea()
            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    Button { FrenchSay.stop(); dismiss() } label: {
                        Image(systemName: "xmark").font(.system(size: 17, weight: .bold))
                            .frame(width: 40, height: 40)
                            .background(Circle().fill(FP.panel))
                    }
                    .accessibilityLabel("Đóng")
                    VStack(alignment: .leading, spacing: 1) {
                        Text(title).font(.system(size: 18, weight: .heavy)).lineLimit(1)
                        if !subtitle.isEmpty {
                            Text(subtitle).font(.system(size: 12, weight: .medium)).foregroundColor(FP.secondary).lineLimit(1)
                        }
                    }
                    Spacer(minLength: 0)
                    trailing()
                }
                .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 8)
                content()
            }
            .frame(maxWidth: 820)
            .frame(maxWidth: .infinity)
        }
        .foregroundColor(FP.fg)
        .environment(\.colorScheme, FP.scheme)
        .frenchLookup()
    }
}

extension FrenchToolFrame where Trailing == EmptyView {
    init(title: String, subtitle: String = "", @ViewBuilder content: @escaping () -> Content) {
        self.title = title
        self.subtitle = subtitle
        self.trailing = { EmptyView() }
        self.content = content
    }
}

/// Nút tròn nhỏ đọc câu tiếng Pháp.
struct SayButton: View {
    let text: String
    var size: CGFloat = 34
    var body: some View {
        Button { FrenchSay.say(text) } label: {
            Image(systemName: "speaker.wave.2.fill").font(.system(size: size * 0.42, weight: .semibold))
                .frame(width: size, height: size)
                .background(Circle().fill(NetflixStyle.red))
                .foregroundColor(.white)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Nghe")
    }
}

/// Hàng phím gõ nhanh chữ có dấu.
struct AccentBar: View {
    @Binding var text: String
    private let keys = ["é", "è", "ê", "à", "â", "ç", "ô", "î", "û", "ù", "ë", "ï", "œ", "’"]
    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(keys, id: \.self) { k in
                    Button { text += k == "’" ? "'" : k } label: {
                        Text(k).font(.system(size: 17, weight: .semibold))
                            .frame(minWidth: 34, minHeight: 34)
                            .background(RoundedRectangle(cornerRadius: 7).fill(FP.panel))
                            .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(FP.line, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

struct FrenchButtonStyle: ButtonStyle {
    var fill: Color = NetflixStyle.red
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 15, weight: .bold))
            .foregroundColor(.white)
            .padding(.horizontal, 16).padding(.vertical, 11)
            .background(RoundedRectangle(cornerRadius: 9).fill(fill.opacity(configuration.isPressed ? 0.7 : 1)))
    }
}

// MARK: - Chữ chạm để tra từ

/// Câu tiếng Pháp mà mỗi từ chạm được để tra (mở bảng tra từ).
struct LookupText: View {
    let text: String
    var size: CGFloat = 17
    var weight: Font.Weight = .semibold
    var color: Color? = nil

    var body: some View {
        Text(Self.attributed(text))
            .font(.system(size: size, weight: weight))
            .foregroundColor(color ?? FP.fg)
            .tint(color ?? FP.fg)
            .fixedSize(horizontal: false, vertical: true)
    }

    static func attributed(_ s: String) -> AttributedString {
        var out = AttributedString()
        var word = ""
        func flush() {
            guard !word.isEmpty else { return }
            var a = AttributedString(word)
            var c = URLComponents()
            c.scheme = "frword"; c.host = "lookup"
            c.queryItems = [URLQueryItem(name: "w", value: word), URLQueryItem(name: "s", value: s)]
            if let u = c.url { a.link = u }
            out += a
            word = ""
        }
        for ch in s {
            if ch.isLetter || ch == "-" || ((ch == "'" || ch == "’") && !word.isEmpty) {
                word.append(ch)
                if ch == "'" || ch == "’" { flush() }
            } else {
                flush()
                out += AttributedString(String(ch))
            }
        }
        flush()
        return out
    }
}

private struct LookupModifier: ViewModifier {
    @State private var item: LookupItem? = nil
    func body(content: Content) -> some View {
        content
            .environment(\.openURL, OpenURLAction { url in
                guard url.scheme == "frword" else { return .systemAction }
                let q = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
                let w = q.first { $0.name == "w" }?.value ?? ""
                let s = q.first { $0.name == "s" }?.value ?? ""
                item = LookupItem(word: w, sentence: s)
                return .handled
            })
            .sheet(item: $item) { it in
                FrenchLookupSheet(item: it)
            }
    }
}

extension View {
    /// Bật chạm từ để tra trong màn hình này.
    func frenchLookup() -> some View { modifier(LookupModifier()) }
}

// MARK: - Bảng tra từ (#12)

struct FrenchLookupSheet: View {
    let item: LookupItem
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var look = FrenchLook.shared
    @ObservedObject private var cards = FrenchCards.shared

    private var hit: FrenchData.Hit? { FrenchData.lookup(item.word, sentence: item.sentence) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if let h = hit, let w = h.word {
                        wordBlock(w, h)
                    } else if let h = hit, let v = h.verb {
                        verbHead(v, h.form)
                    } else {
                        notFound
                    }
                    if let v = hit?.verb { verbTable(v) }
                }
                .padding(18)
            }
            .background(FP.bg.ignoresSafeArea())
            .navigationTitle("Tra từ")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Xong") { dismiss() } }
            }
        }
        .foregroundColor(FP.fg)
        .environment(\.colorScheme, FP.scheme)
        .presentationDetents([.medium, .large])
    }

    private func wordBlock(_ w: FWord, _ h: FrenchData.Hit) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(w.withArticle).font(.system(size: 28, weight: .heavy))
                    if TuLuyen.base(item.word) != TuLuyen.base(w.fr) {
                        Text("Bạn chạm: \(item.word)").font(.system(size: 13)).foregroundColor(FP.secondary)
                    }
                }
                Spacer()
                SayButton(text: w.withArticle, size: 46)
            }
            Text(w.vi).font(.system(size: 19, weight: .semibold))
            HStack(spacing: 8) {
                chip(w.posVi)
                if let g = w.genderVi { chip(g, color: w.gender == "f" ? Color(hex: 0xC2185B) : Color(hex: 0x1F5FBF)) }
                chip(w.bookTag)
            }
            if let f = h.form { Text(f).font(.system(size: 14)).foregroundColor(FP.secondary) }
            if !w.exFr.isEmpty {
                exampleRow(w.exFr, w.exVi, nil)
            }
            ForEach(Array(FrenchData.lessonSentences(for: w).enumerated()), id: \.offset) { _, s in
                exampleRow(s.fr, s.vi, s.tag)
            }
            Button {
                cards.addFront(w.id)
            } label: {
                Label(cards.isTracked(w.id) ? "Đã có trong thẻ ôn" : "Thêm vào thẻ ôn hôm nay",
                      systemImage: cards.isTracked(w.id) ? "checkmark" : "plus.rectangle.on.rectangle")
            }
            .buttonStyle(FrenchButtonStyle(fill: cards.isTracked(w.id) ? Color.gray : NetflixStyle.red))
            .disabled(cards.isTracked(w.id))
        }
    }

    private func verbHead(_ v: FVerb, _ form: String?) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(v.inf).font(.system(size: 28, weight: .heavy))
                Spacer()
                SayButton(text: v.inf, size: 46)
            }
            Text(v.vi).font(.system(size: 19, weight: .semibold))
            HStack(spacing: 8) { chip("động từ"); chip("Taxi \(v.book)!") }
            if let form { Text("\(item.word): \(form)").font(.system(size: 14)).foregroundColor(FP.secondary) }
        }
    }

    private func verbTable(_ v: FVerb) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Chia \(v.inf)").font(.system(size: 16, weight: .bold)).padding(.top, 4)
            ForEach(["present", "passe_compose"], id: \.self) { t in
                VStack(alignment: .leading, spacing: 4) {
                    Text(FVerb.tenseVi(t)).font(.system(size: 13, weight: .semibold)).foregroundColor(FP.secondary)
                    ForEach(FVerb.persons, id: \.self) { p in
                        if let f = v.tenses[t]?[p] {
                            Text(FVerb.subject(p, before: f) + f).font(.system(size: 15))
                        }
                    }
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 9).fill(FP.panel))
            }
        }
    }

    private var notFound: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(item.word).font(.system(size: 28, weight: .heavy))
                Spacer()
                SayButton(text: item.word, size: 46)
            }
            Text("Từ này chưa có trong từ vựng Taxi 1! và Taxi 2!. Bạn vẫn nghe được cách đọc.")
                .font(.system(size: 15)).foregroundColor(FP.secondary)
        }
    }

    private func exampleRow(_ fr: String, _ vi: String, _ tag: String?) -> some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                Text(fr).font(.system(size: 16, weight: .semibold))
                Text(vi).font(.system(size: 14)).foregroundColor(FP.fg2)
                if let tag { Text(tag).font(.system(size: 11, weight: .semibold)).foregroundColor(FP.secondary) }
            }
            Spacer(minLength: 0)
            SayButton(text: fr)
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 10).fill(FP.panel))
    }

    private func chip(_ s: String, color: Color? = nil) -> some View {
        Text(s).font(.system(size: 12, weight: .bold))
            .padding(.horizontal, 9).padding(.vertical, 5)
            .foregroundColor(color == nil ? FP.fg : .white)
            .background(Capsule().fill(color ?? FP.panel))
            .overlay(Capsule().strokeBorder(FP.line, lineWidth: color == nil ? 1 : 0))
    }
}

// MARK: - Chấm từng từ (dictée, luyện nói)

enum WordMark { case ok, accent, wrong, missing, extra }

struct MarkedWord: Identifiable {
    let id: Int
    let text: String
    let mark: WordMark
    /// Từ người học đã viết/nói ở vị trí này (khi sai).
    var given: String? = nil
}

enum WordDiff {
    static func tokens(_ s: String) -> [String] {
        TuLuyen.base(s).replacingOccurrences(of: "'", with: "' ").split(separator: " ").map(String.init)
    }

    /// So câu mẫu với câu người học viết/nói, theo từng từ.
    /// strictAccents = false khi luyện nói (máy nhận dạng tự thêm dấu).
    static func compare(target: String, given: String, strictAccents: Bool = true) -> (marks: [MarkedWord], score: Double) {
        // Giữ chữ hiển thị gốc của câu mẫu.
        let shown = target.replacingOccurrences(of: "’", with: "'").replacingOccurrences(of: "'", with: "' ")
            .split(whereSeparator: { $0.isWhitespace }).map(String.init)
            .flatMap { w -> [String] in
                let t = w.trimmingCharacters(in: .punctuationCharacters.subtracting(CharacterSet(charactersIn: "'-")))
                return t.isEmpty ? [] : [w]
            }
        let a = tokens(target)
        let b = tokens(given)
        let fa = a.map { TuLuyen.fold($0) }, fb = b.map { TuLuyen.fold($0) }
        // LCS theo chữ đã bỏ dấu.
        let n = a.count, m = b.count
        var dp = Array(repeating: Array(repeating: 0, count: m + 1), count: n + 1)
        if n > 0 && m > 0 {
            for i in stride(from: n - 1, through: 0, by: -1) {
                for j in stride(from: m - 1, through: 0, by: -1) {
                    dp[i][j] = fa[i] == fb[j] ? dp[i + 1][j + 1] + 1 : max(dp[i + 1][j], dp[i][j + 1])
                }
            }
        }
        var out: [MarkedWord] = []
        var i = 0, j = 0, k = 0
        var pendingGiven: [String] = []
        func disp(_ i: Int) -> String { shown.count == a.count ? shown[i] : a[i] }
        while i < n {
            if j < m && fa[i] == fb[j] {
                let mark: WordMark = (a[i] == b[j] || !strictAccents) ? .ok : .accent
                out.append(MarkedWord(id: k, text: disp(i), mark: mark, given: mark == .accent ? b[j] : nil)); k += 1
                pendingGiven = []
                i += 1; j += 1
            } else if j < m && dp[i][j + 1] >= dp[i + 1][j] {
                pendingGiven.append(b[j]); j += 1
            } else {
                let g = pendingGiven.isEmpty ? nil : pendingGiven.joined(separator: " ")
                out.append(MarkedWord(id: k, text: disp(i), mark: g == nil ? .missing : .wrong, given: g)); k += 1
                pendingGiven = []
                i += 1
            }
        }
        let ok = out.filter { $0.mark == .ok }.count
        let acc = out.filter { $0.mark == .accent }.count
        let extra = max(0, m - (dp.first?.first ?? 0) - out.filter { $0.mark == .wrong }.count)
        let denom = Double(max(1, n + extra / 2))
        let score = n == 0 ? 0 : (Double(ok) + 0.5 * Double(acc)) / denom
        return (out, min(1, score))
    }
}

struct MarkedSentence: View {
    let words: [MarkedWord]
    var body: some View {
        FlowLayout(spacing: 5) {
            ForEach(words) { w in
                VStack(spacing: 1) {
                    Text(w.text)
                        .font(.system(size: 17, weight: .semibold))
                        .strikethrough(w.mark == .wrong)
                        .foregroundColor(color(w.mark))
                        .padding(.horizontal, 4).padding(.vertical, 2)
                        .background(RoundedRectangle(cornerRadius: 5).fill(color(w.mark).opacity(w.mark == .ok ? 0 : 0.14)))
                    if let g = w.given, w.mark != .ok {
                        Text(g).font(.system(size: 11)).foregroundColor(FP.secondary)
                    }
                }
            }
        }
    }

    private func color(_ m: WordMark) -> Color {
        switch m {
        case .ok: return Color(hex: 0x2E9E4F)
        case .accent: return Color(hex: 0xD98A00)
        case .wrong, .missing, .extra: return Color(hex: 0xE53935)
        }
    }
}

/// Xếp các ô chữ thành dòng, tự xuống dòng.
struct FlowLayout: Layout {
    var spacing: CGFloat = 6
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxW = proposal.width ?? 600
        var x: CGFloat = 0, y: CGFloat = 0, row: CGFloat = 0, widest: CGFloat = 0
        for s in subviews {
            let z = s.sizeThatFits(.unspecified)
            if x > 0 && x + z.width > maxW { y += row + spacing; x = 0; row = 0 }
            x += z.width + spacing
            row = max(row, z.height)
            widest = max(widest, x)
        }
        return CGSize(width: min(maxW, widest), height: y + row)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, row: CGFloat = 0
        for s in subviews {
            let z = s.sizeThatFits(.unspecified)
            if x > bounds.minX && x + z.width > bounds.maxX { y += row + spacing; x = bounds.minX; row = 0 }
            s.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(z))
            x += z.width + spacing
            row = max(row, z.height)
        }
    }
}
