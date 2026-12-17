// Mục 8. Tiếng Pháp: bài tự luyện của từng Leçon. Chấm từng câu ngay khi bấm Kiểm tra, mỗi câu có
// câu tiếng Pháp đầy đủ (nghe được), dịch nghĩa và giải thích. Cuối bài có điểm trên thang 10,
// danh sách câu đúng sai và nút làm lại câu sai. Điểm cao nhất của từng Leçon được nhớ trong máy.
// Nội dung ở TuLuyen.json (gộp từ scripts/tu-luyen bằng scripts/gop-tu-luyen.py).
import SwiftUI
import AVFoundation

// MARK: - Nội dung

struct TLItem: Decodable, Identifiable {
    enum Kind: String, Decodable { case chon, viet }
    var id: String { q }
    let kind: Kind
    let q: String
    let options: [String]
    let answerIndex: Int
    let answers: [String]
    let fr: String
    let vi: String
    let why: String

    private enum K: String, CodingKey { case t, q, o, a, fr, vi, why }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: K.self)
        kind = try c.decode(Kind.self, forKey: .t)
        q = try c.decode(String.self, forKey: .q)
        fr = try c.decode(String.self, forKey: .fr)
        vi = try c.decode(String.self, forKey: .vi)
        why = try c.decode(String.self, forKey: .why)
        options = try c.decodeIfPresent([String].self, forKey: .o) ?? []
        if kind == .chon {
            answerIndex = try c.decode(Int.self, forKey: .a)
            answers = []
        } else {
            answerIndex = -1
            answers = try c.decode([String].self, forKey: .a)
        }
    }

    /// Đáp án để hiện cho người học.
    var shownAnswer: String { kind == .chon ? (options.indices.contains(answerIndex) ? options[answerIndex] : "") : (answers.first ?? "") }
}

enum TuLuyen {
    private struct File: Decodable {
        struct L: Decodable { let lesson: String; let items: [TLItem] }
        let lessons: [L]
    }

    static let items: [String: [TLItem]] = {
        guard let url = Bundle.main.url(forResource: "TuLuyen", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let f = try? JSONDecoder().decode(File.self, from: data) else { return [:] }
        return Dictionary(f.lessons.map { ($0.lesson, $0.items) }, uniquingKeysWith: { a, _ in a })
    }()

    static var total: Int { items.values.reduce(0) { $0 + $1.count } }

    // MARK: Chấm câu tự viết

    enum Verdict { case right, nearly(String), wrong }

    /// Đúng hẳn: 1 điểm. Chỉ sai dấu (é, è, ç…) hoặc dấu gạch nối: 0,5 điểm. Còn lại: 0.
    static func grade(_ input: String, _ answers: [String]) -> Verdict {
        let a = base(input)
        guard !a.isEmpty else { return .wrong }
        if answers.contains(where: { base($0) == a }) { return .right }
        let loose = plain(a)
        if let hit = answers.first(where: { plain(base($0)) == loose }) {
            let h = base(hit)
            // Khác nhau ngoài gạch nối thì là khác dấu chữ; khác nhau ngoài dấu chữ thì là khác gạch nối.
            let accentDiff = h.replacingOccurrences(of: "-", with: " ") != a.replacingOccurrences(of: "-", with: " ")
            let hyphenDiff = fold(h) != fold(a)
            if accentDiff && !hyphenDiff { return .nearly("Đúng từ nhưng sai hoặc thiếu dấu (é, è, ê, à, ç…).") }
            if hyphenDiff && !accentDiff { return .nearly("Đúng từ nhưng sai hoặc thiếu dấu gạch nối.") }
            return .nearly("Đúng từ nhưng sai dấu (é, è, ç…) và dấu gạch nối.")
        }
        return .wrong
    }

    /// Chữ thường, ’ thành ', œ thành oe, bỏ dấu câu và khoảng trắng thừa.
    static func base(_ s: String) -> String {
        var t = s.lowercased()
        for (x, y) in [("’", "'"), ("‘", "'"), ("`", "'"), ("´", "'"), ("œ", "oe"), ("æ", "ae"), ("\u{00A0}", " "), ("–", "-"), ("—", "-")] {
            t = t.replacingOccurrences(of: x, with: y)
        }
        t = String(t.map { ".,!?;:«»\"()…".contains($0) ? " " : $0 })
        t = t.replacingOccurrences(of: " '", with: "'").replacingOccurrences(of: "' ", with: "'")
        return t.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }

    static func fold(_ s: String) -> String {
        s.folding(options: .diacriticInsensitive, locale: Locale(identifier: "fr"))
    }

    /// Bỏ cả dấu chữ và gạch nối, để nhận ra câu đúng từ nhưng sai dấu.
    static func plain(_ s: String) -> String {
        fold(s)
            .replacingOccurrences(of: "-", with: " ")
            .split(separator: " ").joined(separator: " ")
    }

    // MARK: Điểm cao nhất

    static func best(_ lesson: String) -> Double? {
        let k = "french.tuluyen.best.\(lesson)"
        return UserDefaults.standard.object(forKey: k) == nil ? nil : UserDefaults.standard.double(forKey: k)
    }

    static func saveBest(_ lesson: String, _ score: Double) {
        if let b = best(lesson), b >= score { return }
        UserDefaults.standard.set(score, forKey: "french.tuluyen.best.\(lesson)")
    }
}

/// Đọc câu tiếng Pháp: giọng Piper nếu đã tải, không thì giọng tiếng Pháp của máy.
@MainActor
enum FrenchSay {
    private static let synth = AVSpeechSynthesizer()
    static func say(_ text: String) {
        if FrenchSpeech.shared.installed {
            FrenchSpeech.shared.speak(text, rate: 0.95)
        } else {
            synth.stopSpeaking(at: .immediate)
            let u = AVSpeechUtterance(string: text)
            u.voice = AVSpeechSynthesisVoice(language: "fr-FR")
            u.rate = AVSpeechUtteranceDefaultSpeechRate * 0.92
            synth.speak(u)
        }
    }
    static func stop() {
        FrenchSpeech.shared.stop()
        synth.stopSpeaking(at: .immediate)
    }
}

struct PracticeTarget: Identifiable, Equatable { let id: String }

// MARK: - Màn hình làm bài

struct FrenchPracticeView: View {
    let lesson: FrenchLesson
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var hSize
    @ObservedObject private var look = FrenchLook.shared

    private struct Answer { var score: Double; var given: String; var note: String? }

    @State private var queue: [Int] = []
    @State private var pos = 0
    @State private var picked: Int? = nil
    @State private var typed = ""
    @State private var checked = false
    @State private var answers: [Int: Answer] = [:]
    @State private var finished = false
    @State private var round = 1
    @State private var openRow: Int? = nil
    @FocusState private var typing: Bool

    private var items: [TLItem] { TuLuyen.items[lesson.id] ?? [] }
    private var current: TLItem? { queue.indices.contains(pos) ? items[queue[pos]] : nil }
    private var wide: Bool { hSize == .regular }
    private var score10: Double {
        guard !items.isEmpty else { return 0 }
        let s = items.indices.reduce(0.0) { $0 + (answers[$1]?.score ?? 0) }
        return (s / Double(items.count) * 100).rounded() / 10
    }

    var body: some View {
        ZStack {
            FP.bg.ignoresSafeArea()
            VStack(spacing: 0) {
                header
                if items.isEmpty {
                    Spacer()
                    Text("Leçon này chưa có bài tự luyện.").foregroundColor(FP.secondary)
                    Spacer()
                } else if finished {
                    results
                } else if let it = current {
                    question(it)
                }
            }
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
        }
        .foregroundColor(FP.fg)
        .environment(\.colorScheme, FP.scheme)
        .onAppear(perform: start)
        .onDisappear { FrenchSay.stop() }
    }

    // MARK: Đầu trang

    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Button { dismiss() } label: {
                    Image(systemName: "xmark").font(.system(size: 17, weight: .bold))
                        .frame(width: 40, height: 40).background(Circle().fill(FP.fg.opacity(0.14)))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Đóng")
                VStack(alignment: .leading, spacing: 1) {
                    Text("TỰ LUYỆN").font(.system(size: 11, weight: .heavy)).kerning(1.4).foregroundColor(NetflixStyle.red)
                    Text(lesson.titleVi).font(.system(size: 16, weight: .bold)).lineLimit(1)
                }
                Spacer()
                if !finished, !queue.isEmpty {
                    Text("Câu \(min(pos + 1, queue.count))/\(queue.count)")
                        .font(.system(size: 14, weight: .semibold)).foregroundColor(FP.secondary)
                }
            }
            if !finished, !queue.isEmpty {
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(FP.fg.opacity(0.15))
                        Capsule().fill(NetflixStyle.red)
                            .frame(width: g.size.width * CGFloat(pos + (checked ? 1 : 0)) / CGFloat(max(1, queue.count)))
                    }
                }
                .frame(height: 4)
            }
        }
        .padding(.horizontal, 16).padding(.top, 10).padding(.bottom, 8)
    }

    // MARK: Một câu

    private func question(_ it: TLItem) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if round > 1 {
                        Text("Làm lại câu sai, lượt \(round)").font(.system(size: 12.5, weight: .semibold))
                            .foregroundColor(Color(hex: 0xFFB74D))
                    }
                    Text(it.kind == .chon ? "Chọn đáp án đúng" : "Tự viết câu trả lời")
                        .font(.system(size: 12.5, weight: .heavy)).kerning(0.8).foregroundColor(FP.secondary)
                    Text(it.q).font(.system(size: wide ? 24 : 20, weight: .bold))
                        .fixedSize(horizontal: false, vertical: true)
                    if it.kind == .chon { options(it) } else { writing(it) }
                    if checked { feedback(it).id("fb") }
                    actionButton(it)
                        .id("act")
                }
                .padding(16).padding(.bottom, 30)
            }
            .scrollDismissesKeyboardCompat()
            .onChange(of: checked) { now in
                if now { withAnimation(.easeOut(duration: 0.25)) { proxy.scrollTo("fb", anchor: .top) } }
            }
        }
    }

    private func options(_ it: TLItem) -> some View {
        VStack(spacing: 10) {
            ForEach(Array(it.options.enumerated()), id: \.offset) { i, o in
                Button {
                    guard !checked else { return }
                    picked = i
                } label: {
                    HStack(spacing: 12) {
                        Text(String(UnicodeScalar(65 + i)!)).font(.system(size: 14, weight: .heavy))
                            .frame(width: 30, height: 30)
                            .background(Circle().fill(letterFill(it, i)))
                            .foregroundColor(letterText(it, i))
                        Text(o).font(.system(size: 17, weight: .medium)).multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                        if checked && i == it.answerIndex {
                            Image(systemName: "checkmark.circle.fill").foregroundColor(Color(hex: 0x46D369))
                        } else if checked && i == picked {
                            Image(systemName: "xmark.circle.fill").foregroundColor(NetflixStyle.red)
                        }
                    }
                    .padding(12)
                    .background(RoundedRectangle(cornerRadius: 10).fill(rowFill(it, i)))
                    .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(rowBorder(it, i), lineWidth: 1.5))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func letterFill(_ it: TLItem, _ i: Int) -> Color {
        if checked { return i == it.answerIndex ? Color(hex: 0x2E9E4F) : (i == picked ? NetflixStyle.red : FP.fg.opacity(0.14)) }
        return i == picked ? FP.fg : FP.fg.opacity(0.14)
    }
    private func letterText(_ it: TLItem, _ i: Int) -> Color {
        if checked { return (i == it.answerIndex || i == picked) ? .white : FP.fg }
        return i == picked ? FP.onFg : FP.fg
    }
    private func rowFill(_ it: TLItem, _ i: Int) -> Color {
        if checked && i == it.answerIndex { return Color(hex: 0x46D369).opacity(0.16) }
        if checked && i == picked { return NetflixStyle.red.opacity(0.18) }
        return FP.panel
    }
    private func rowBorder(_ it: TLItem, _ i: Int) -> Color {
        if checked && i == it.answerIndex { return Color(hex: 0x46D369) }
        if checked && i == picked { return NetflixStyle.red }
        return i == picked ? FP.fg : FP.fg.opacity(0.1)
    }

    private func writing(_ it: TLItem) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            TextField("Gõ câu trả lời bằng tiếng Pháp", text: $typed, axis: .vertical)
                .font(.system(size: 18, weight: .medium))
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled(true)
                .focused($typing)
                .disabled(checked)
                .lineLimit(1...4)
                .padding(12)
                .background(RoundedRectangle(cornerRadius: 10).fill(FP.panel))
                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(typing ? FP.fg : FP.fg.opacity(0.15), lineWidth: 1.5))
                .onSubmit { if !checked { check(it) } }
            if !checked {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(["é", "è", "ê", "à", "â", "ç", "ô", "î", "û", "ù", "ë", "ï", "œ", "'"], id: \.self) { ch in
                            Button { typed += ch } label: {
                                Text(ch).font(.system(size: 17, weight: .semibold))
                                    .frame(width: 38, height: 36)
                                    .background(RoundedRectangle(cornerRadius: 8).fill(FP.fg.opacity(0.12)))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                Text("Không phân biệt chữ hoa, chữ thường và dấu câu. Đúng từ nhưng sai dấu được nửa điểm.")
                    .font(.system(size: 12.5)).foregroundColor(FP.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    // MARK: Kết quả từng câu

    private func feedback(_ it: TLItem) -> some View {
        let a = queue.indices.contains(pos) ? answers[queue[pos]] : nil
        let s = a?.score ?? 0
        let (title, color, icon): (String, Color, String) =
            s >= 1 ? ("Chính xác! +1 điểm", Color(hex: 0x46D369), "checkmark.seal.fill")
            : s > 0 ? ("Gần đúng: +0,5 điểm", Color(hex: 0xFFB74D), "exclamationmark.circle.fill")
            : ("Chưa đúng: 0 điểm", NetflixStyle.red, "xmark.octagon.fill")
        return VStack(alignment: .leading, spacing: 12) {
            Label(title, systemImage: icon).font(.system(size: 17, weight: .heavy)).foregroundColor(color)
            if let note = a?.note {
                Text(note).font(.system(size: 14)).foregroundColor(FP.fg2)
            }
            if s < 1 {
                VStack(alignment: .leading, spacing: 3) {
                    Text("ĐÁP ÁN ĐÚNG").font(.system(size: 11, weight: .heavy)).kerning(1).foregroundColor(FP.secondary)
                    Text(it.shownAnswer).font(.system(size: 17, weight: .bold))
                    if it.kind == .viet, let given = a?.given, !given.isEmpty {
                        Text("Bạn viết: \(given)").font(.system(size: 13.5)).foregroundColor(FP.secondary)
                    }
                }
            }
            Divider().background(FP.fg.opacity(0.15))
            HStack(alignment: .top, spacing: 10) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("CÂU TIẾNG PHÁP").font(.system(size: 11, weight: .heavy)).kerning(1).foregroundColor(FP.secondary)
                    Text(it.fr).font(.system(size: 18, weight: .semibold)).italic()
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                Button { FrenchSay.say(it.fr) } label: {
                    Label("Nghe", systemImage: "speaker.wave.2.fill").font(.system(size: 14, weight: .bold))
                        .padding(.horizontal, 12).frame(height: 36)
                        .background(Capsule().fill(FP.fg.opacity(0.16)))
                }
                .buttonStyle(.plain)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text("DỊCH NGHĨA").font(.system(size: 11, weight: .heavy)).kerning(1).foregroundColor(FP.secondary)
                Text(it.vi).font(.system(size: 16)).fixedSize(horizontal: false, vertical: true)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text("GIẢI THÍCH").font(.system(size: 11, weight: .heavy)).kerning(1).foregroundColor(FP.secondary)
                Text(it.why).font(.system(size: 15.5)).foregroundColor(FP.fg2)
                    .lineSpacing(3).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 12).fill(FP.panel))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(color.opacity(0.6), lineWidth: 1.5))
        .transition(.opacity)
    }

    private func actionButton(_ it: TLItem) -> some View {
        let ready = it.kind == .chon ? picked != nil : !typed.trimmingCharacters(in: .whitespaces).isEmpty
        let last = pos + 1 >= queue.count
        let title = !checked ? "Kiểm tra" : (last ? "Xem kết quả" : "Câu tiếp")
        return Button {
            if checked { next() } else { check(it) }
        } label: {
            Text(title).font(.system(size: 17, weight: .bold)).foregroundColor(FP.onFg)
                .frame(maxWidth: .infinity).frame(height: 50)
                .background(RoundedRectangle(cornerRadius: 8).fill(FP.fg.opacity(checked || ready ? 1 : 0.35)))
        }
        .buttonStyle(.plain)
        .disabled(!checked && !ready)
    }

    // MARK: Kết quả cả bài

    private var results: some View {
        let right = items.indices.filter { (answers[$0]?.score ?? 0) >= 1 }.count
        let half = items.indices.filter { let s = answers[$0]?.score ?? 0; return s > 0 && s < 1 }.count
        let wrongIdx = items.indices.filter { (answers[$0]?.score ?? 0) < 1 }
        let best = TuLuyen.best(lesson.id)
        return ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(spacing: 6) {
                    Text(String(format: "%.1f", score10).replacingOccurrences(of: ".", with: ","))
                        .font(.system(size: 64, weight: .black))
                        + Text(" / 10").font(.system(size: 22, weight: .bold)).foregroundColor(NetflixStyle.secondary)
                    Text(comment).font(.system(size: 16, weight: .semibold)).multilineTextAlignment(.center)
                    Text("\(right) câu đúng, \(half) câu gần đúng, \(items.count - right - half) câu sai"
                         + (best.map { String(format: ". Cao nhất: %.1f", $0).replacingOccurrences(of: ".", with: ",") } ?? ""))
                        .font(.system(size: 13.5)).foregroundColor(NetflixStyle.secondary).multilineTextAlignment(.center)
                }
                .foregroundColor(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 18)
                .background(RoundedRectangle(cornerRadius: 14).fill(
                    LinearGradient(colors: [score10 >= 8 ? Color(hex: 0x1E6B34) : (score10 >= 5 ? Color(hex: 0x7A4A0E) : Color(hex: 0x7A0E16)), Color(white: 0.07)],
                                   startPoint: .top, endPoint: .bottom)))
                HStack(spacing: 10) {
                    if !wrongIdx.isEmpty {
                        Button { retry(wrongIdx) } label: {
                            Label("Làm lại \(wrongIdx.count) câu chưa đúng", systemImage: "arrow.uturn.backward")
                                .font(.system(size: 15, weight: .bold)).foregroundColor(FP.onFg)
                                .frame(maxWidth: .infinity).frame(height: 46)
                                .background(RoundedRectangle(cornerRadius: 8).fill(FP.fg))
                        }
                    }
                    Button { start() } label: {
                        Label("Làm lại từ đầu", systemImage: "arrow.clockwise")
                            .font(.system(size: 15, weight: .bold))
                            .frame(maxWidth: .infinity).frame(height: 46)
                            .background(RoundedRectangle(cornerRadius: 8).fill(FP.fg.opacity(0.18)))
                    }
                }
                .buttonStyle(.plain)
                Text("Xem lại từng câu").font(.system(size: 18, weight: .bold)).padding(.top, 4)
                ForEach(items.indices, id: \.self) { i in reviewRow(i) }
            }
            .padding(16).padding(.bottom, 30)
        }
    }

    private var comment: String {
        switch score10 {
        case 9...: return "Xuất sắc! Bạn nắm rất chắc bài này."
        case 7..<9: return "Tốt lắm, còn vài chỗ cần xem lại."
        case 5..<7: return "Khá, nên làm lại các câu chưa đúng."
        default: return "Nên ôn lại bài rồi làm lại nhé."
        }
    }

    private func reviewRow(_ i: Int) -> some View {
        let it = items[i]
        let s = answers[i]?.score ?? 0
        let open = openRow == i
        return VStack(alignment: .leading, spacing: 8) {
            Button { withAnimation(.easeInOut(duration: 0.2)) { openRow = open ? nil : i } } label: {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: s >= 1 ? "checkmark.circle.fill" : (s > 0 ? "circle.lefthalf.filled" : "xmark.circle.fill"))
                        .foregroundColor(s >= 1 ? Color(hex: 0x46D369) : (s > 0 ? Color(hex: 0xFFB74D) : NetflixStyle.red))
                        .font(.system(size: 18))
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Câu \(i + 1). \(it.q)").font(.system(size: 14.5, weight: .semibold))
                            .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                        Text(it.fr).font(.system(size: 13.5)).italic().foregroundColor(FP.secondary)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: open ? "chevron.up" : "chevron.down").font(.system(size: 13, weight: .bold))
                        .foregroundColor(FP.secondary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if open {
                VStack(alignment: .leading, spacing: 6) {
                    if let g = answers[i]?.given, !g.isEmpty, s < 1 {
                        Text("Bạn trả lời: \(g)").font(.system(size: 13.5)).foregroundColor(Color(hex: 0xFF8A80))
                    }
                    Text("Đáp án: \(it.shownAnswer)").font(.system(size: 14, weight: .bold))
                    Text(it.vi).font(.system(size: 14))
                    Text(it.why).font(.system(size: 14)).foregroundColor(FP.fg2).lineSpacing(2)
                        .fixedSize(horizontal: false, vertical: true)
                    Button { FrenchSay.say(it.fr) } label: {
                        Label("Nghe câu", systemImage: "speaker.wave.2.fill").font(.system(size: 13.5, weight: .bold))
                    }
                    .buttonStyle(.plain).padding(.top, 2)
                }
                .padding(.leading, 28)
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 10).fill(FP.panel))
    }

    // MARK: Xử lý

    private func start() {
        queue = Array(items.indices)
        answers = [:]
        round = 1
        resetQuestion()
        pos = 0
        finished = false
        openRow = nil
        #if DEBUG
        debugDemo()
        #endif
    }

    private func retry(_ idx: [Int]) {
        queue = idx
        pos = 0
        round += 1
        finished = false
        openRow = nil
        resetQuestion()
    }

    private func resetQuestion() {
        picked = nil
        typed = ""
        checked = false
    }

    private func check(_ it: TLItem) {
        guard let idx = queue.indices.contains(pos) ? queue[pos] : nil else { return }
        typing = false
        var a: Answer
        if it.kind == .chon {
            guard let p = picked else { return }
            a = Answer(score: p == it.answerIndex ? 1 : 0, given: it.options[p], note: nil)
        } else {
            switch TuLuyen.grade(typed, it.answers) {
            case .right: a = Answer(score: 1, given: typed, note: nil)
            case .nearly(let n): a = Answer(score: 0.5, given: typed, note: n)
            case .wrong: a = Answer(score: 0, given: typed, note: nil)
            }
        }
        answers[idx] = a
        withAnimation(.easeOut(duration: 0.2)) { checked = true }
        if a.score >= 1 { UINotificationFeedbackGenerator().notificationOccurred(.success) }
        else { UINotificationFeedbackGenerator().notificationOccurred(.error) }
    }

    private func next() {
        FrenchSay.stop()
        if pos + 1 >= queue.count {
            TuLuyen.saveBest(lesson.id, score10)
            FrenchNav.shared.practiceChanged()
            withAnimation { finished = true }
        } else {
            pos += 1
            resetQuestion()
        }
    }

    #if DEBUG
    /// Máy ảo chụp thử: -frpdemo chon | viet | ketqua
    private func debugDemo() {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "-frpdemo"), i + 1 < args.count else { return }
        switch args[i + 1] {
        case "chon":
            if let it = current, it.kind == .chon {
                picked = (it.answerIndex + 1) % it.options.count
                check(it)
            }
        case "viet":
            if let j = queue.firstIndex(where: { items[$0].kind == .viet && TuLuyen.fold(items[$0].answers[0]) != items[$0].answers[0] })
                ?? queue.firstIndex(where: { items[$0].kind == .viet }) {
                pos = j
                let it = items[queue[j]]
                typed = TuLuyen.fold(it.answers[0])
                check(it)
            }
        case "ketqua":
            for (n, k) in items.indices.enumerated() {
                let it = items[k]
                let s: Double = n % 4 == 3 ? 0 : (n % 5 == 2 ? 0.5 : 1)
                answers[k] = Answer(score: s, given: s >= 1 ? it.shownAnswer : (it.kind == .chon ? it.options[(it.answerIndex + 1) % it.options.count] : "?"), note: nil)
            }
            finished = true
        default: break
        }
    }
    #endif
}

private extension View {
    @ViewBuilder func scrollDismissesKeyboardCompat() -> some View {
        if #available(iOS 16.0, *) { self.scrollDismissesKeyboard(.interactively) } else { self }
    }
}

// MARK: - Hàng "Tự luyện từng Leçon" ở trang đầu

struct FrenchPracticeRow: View {
    @ObservedObject private var nav = FrenchNav.shared
    @ObservedObject private var look = FrenchLook.shared
    let wide: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("Tự luyện từng Leçon").font(.system(size: 19, weight: .bold))
                Text("\(TuLuyen.total) câu, chấm từng câu").font(.system(size: 13.5, weight: .semibold))
                    .foregroundColor(FP.secondary)
            }
            .padding(.horizontal, 16)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 10) {
                    ForEach(FrenchCatalog.lessons.filter { TuLuyen.items[$0.id] != nil }) { card($0) }
                }
                .padding(.horizontal, 16)
            }
        }
    }

    private func card(_ l: FrenchLesson) -> some View {
        let w: CGFloat = wide ? 210 : 158
        let n = TuLuyen.items[l.id]?.count ?? 0
        let best = nav.practiceVersion >= 0 ? TuLuyen.best(l.id) : nil
        return Button { nav.practice = PracticeTarget(id: l.id) } label: {
            VStack(alignment: .leading, spacing: 7) {
                ZStack(alignment: .topLeading) {
                    LinearGradient(colors: [Color(hex: FrenchStyle.pairs[(FrenchStyle.seed(l) + 4) % FrenchStyle.pairs.count].0), Color(white: 0.05)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing)
                    Image(systemName: "pencil.and.list.clipboard")
                        .font(.system(size: w * 0.32, weight: .bold)).foregroundColor(.white.opacity(0.13))
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing).padding(10)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(l.number == nil ? "BÀI MẪU" : "TAXI \(l.book)! · LEÇON \(l.badge)").font(.system(size: 12, weight: .heavy)).opacity(0.85)
                        Text("\(n) câu").font(.system(size: 22, weight: .black))
                    }
                    .padding(10)
                    if let b = best {
                        Text(String(format: "%.1f/10", b).replacingOccurrences(of: ".", with: ","))
                            .font(.system(size: 12.5, weight: .heavy)).foregroundColor(.black)
                            .padding(.horizontal, 8).frame(height: 22)
                            .background(Capsule().fill(b >= 8 ? Color(hex: 0x46D369) : (b >= 5 ? Color(hex: 0xFFB74D) : Color.white)))
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading).padding(10)
                    }
                }
                .foregroundColor(.white)
                .frame(width: w, height: w * 9 / 16)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                Text(l.shortVi).font(.system(size: 13, weight: .semibold)).foregroundColor(FP.fg2)
                    .lineLimit(1).frame(width: w, alignment: .leading)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Tự luyện \(l.titleVi)")
    }
}

// MARK: - Nút "Tự luyện" trong trang học

extension TuLuyen {
    /// Thêm khung "Tự luyện có chấm điểm" vào trang tổng quan của Leçon và bước cuối của Leçon.
    /// Bấm nút thì báo cho app mở màn hình tự luyện (không sửa tệp của trang học).
    static var webScript: String {
        let counts = items.mapValues { $0.count }
        let json = (try? JSONSerialization.data(withJSONObject: counts)).flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
        return """
        (function () {
          var TL = \(json);
          var bridge = window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.piperFR;
          if (!bridge) return;
          var st = document.createElement('style');
          st.textContent = '.ent-tl{border-left:4px solid #e50914!important}.ent-tl h2{margin:0 0 4px}.ent-tl p{margin:0 0 12px}.ent-tl button{min-height:44px;font-weight:700}';
          (document.head || document.documentElement).appendChild(st);
          function add() {
            var m = location.hash.match(/^#\\/lessons\\/([^\\/]+)(?:\\/(\\d+))?$/);
            if (!m) return;
            var id = decodeURIComponent(m[1]), n = TL[id];
            if (!n || document.getElementById('ent-tl')) return;
            var box = document.createElement('section');
            box.className = 'card ent-tl'; box.id = 'ent-tl';
            var h = document.createElement('h2'); h.textContent = 'Tự luyện có chấm điểm';
            var p = document.createElement('p'); p.className = 'muted';
            p.textContent = n + ' câu, chấm từng câu, mỗi câu có dịch nghĩa và giải thích cặn kẽ.';
            var b = document.createElement('button'); b.type = 'button'; b.className = 'primary';
            b.textContent = 'Bắt đầu tự luyện';
            b.onclick = function () { bridge.postMessage({ cmd: 'practice', lesson: id }); };
            box.appendChild(h); box.appendChild(p); box.appendChild(b);
            if (!m[2]) {
              var start = document.querySelector('[data-testid="lesson-start"]');
              var row = start && start.closest('.row');
              if (!row) return;
              row.parentNode.insertBefore(box, row.nextSibling);
            } else {
              var next = document.querySelector('[data-testid="lesson-next"]');
              if (!next || next.textContent.indexOf('Hoàn thành') < 0) return;
              var nav = next.closest('.row');
              if (!nav) return;
              nav.parentNode.insertBefore(box, nav);
            }
          }
          new MutationObserver(add).observe(document.documentElement, { childList: true, subtree: true });
          window.addEventListener('hashchange', add);
          add();
        })();
        """
    }
}
