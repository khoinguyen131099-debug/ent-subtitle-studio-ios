// Thẻ ôn từ vựng Taxi 1! và Taxi 2! (#1, #27).
// Lặp lại ngắt quãng kiểu SM-2: từ bấm "Quên" quay lại ngay trong buổi và hôm sau,
// từ nhớ tốt giãn dần ra (1, 3, 7, 16… ngày). Mỗi ngày thêm một số từ mới.
import SwiftUI

struct CardState: Codable {
    var ease: Double = 2.5
    var interval: Double = 0
    var due: Int = 0
    var reps: Int = 0
    var lapses: Int = 0
}

@MainActor
final class FrenchCards: ObservableObject {
    static let shared = FrenchCards()

    @Published private(set) var states: [String: CardState] = [:]
    /// Từ người học tự thêm từ bảng tra, ôn trước hết trong ngày.
    @Published private(set) var front: [String] = []
    @Published var newPerDay: Int { didSet { UserDefaults.standard.set(newPerDay, forKey: "french.cards.newPerDay") } }
    /// 0: cả hai quyển, 1: Taxi 1!, 2: Taxi 2!
    @Published var book: Int { didSet { UserDefaults.standard.set(book, forKey: "french.cards.book") } }
    /// true: nhìn tiếng Việt, nhớ tiếng Pháp.
    @Published var reverse: Bool { didSet { UserDefaults.standard.set(reverse, forKey: "french.cards.reverse") } }

    private let key = "french.cards.v1"

    private init() {
        newPerDay = 12; book = 0; reverse = false
        reload()
    }

    /// Đọc lại từ UserDefaults (sau khi nạp tiến độ từ máy khác).
    func reload() {
        let d = UserDefaults.standard
        newPerDay = d.object(forKey: "french.cards.newPerDay") as? Int ?? 12
        book = d.integer(forKey: "french.cards.book")
        reverse = d.bool(forKey: "french.cards.reverse")
        if let data = d.data(forKey: key), let s = try? JSONDecoder().decode([String: CardState].self, from: data) {
            states = s
        }
        front = d.stringArray(forKey: "french.cards.front") ?? []
    }

    static var today: Int {
        let ref = Calendar.current.startOfDay(for: Date(timeIntervalSince1970: 946_684_800))
        return Calendar.current.dateComponents([.day], from: ref, to: Calendar.current.startOfDay(for: Date())).day ?? 0
    }

    private func save() {
        if let data = try? JSONEncoder().encode(states) { UserDefaults.standard.set(data, forKey: key) }
        UserDefaults.standard.set(front, forKey: "french.cards.front")
    }

    func isTracked(_ id: String) -> Bool { states[id] != nil || front.contains(id) }

    func addFront(_ id: String) {
        guard !isTracked(id) else { return }
        front.append(id)
        save()
    }

    private func inBook(_ w: FWord) -> Bool { book == 0 || w.book == book }

    var dueIds: [String] {
        let t = Self.today
        return states.filter { $0.value.due <= t && $0.value.reps > 0 }
            .compactMap { FrenchData.wordById[$0.key] != nil && inBook(FrenchData.wordById[$0.key]!) ? $0 : nil }
            .sorted { $0.value.due < $1.value.due }
            .map(\.key)
    }

    var dueCount: Int { dueIds.count + front.count }

    var newToday: Int {
        UserDefaults.standard.integer(forKey: "french.cards.new.\(Self.today)")
    }

    var learned: Int { states.values.filter { $0.reps > 0 }.count }

    /// Từ mới chưa học, theo thứ tự sách (Taxi 1! trước).
    func freshIds(limit: Int, among: [String]? = nil) -> [String] {
        guard limit > 0 else { return [] }
        var out: [String] = []
        let pool = among.map { $0.compactMap { FrenchData.wordById[$0] } } ?? FrenchData.words
        for w in pool where states[w.id] == nil && !front.contains(w.id) && (among != nil || inBook(w)) {
            out.append(w.id)
            if out.count >= limit { break }
        }
        return out
    }

    /// Hàng đợi một buổi ôn: thẻ tự thêm, thẻ đến hạn, rồi thẻ mới.
    func session(topic: [String]? = nil) -> [String] {
        if let topic {
            let t = Self.today
            let due = topic.filter { (states[$0]?.due ?? Int.max) <= t }
            return Array((due + freshIds(limit: 20, among: topic)).prefix(30))
        }
        let left = max(0, newPerDay - newToday)
        return front + dueIds + freshIds(limit: left)
    }

    enum Grade: Int { case again, hard, good, easy }

    /// Khoảng cách tới lần ôn sau nếu chọn mức này (để ghi dưới nút).
    func preview(_ id: String, _ g: Grade) -> String {
        let s = next(states[id] ?? CardState(), g)
        if g == .again { return "ôn lại ngay" }
        let d = Int(s.interval.rounded())
        return d <= 1 ? "1 ngày" : "\(d) ngày"
    }

    private func next(_ old: CardState, _ g: Grade) -> CardState {
        var s = old
        switch g {
        case .again:
            s.lapses += old.reps > 0 ? 1 : 0
            s.ease = max(1.3, s.ease - 0.2)
            s.interval = 0
        case .hard:
            s.ease = max(1.3, s.ease - 0.15)
            s.interval = s.reps == 0 ? 1 : max(1, s.interval * 1.2)
        case .good:
            s.interval = s.reps == 0 ? 1 : (s.interval < 2 ? 3 : s.interval * s.ease)
        case .easy:
            s.ease += 0.15
            s.interval = s.reps == 0 ? 4 : max(4, s.interval * s.ease * 1.3)
        }
        return s
    }

    /// Chấm một thẻ. Trả về true nếu thẻ cần quay lại trong buổi này.
    @discardableResult
    func grade(_ id: String, _ g: Grade) -> Bool {
        let isNew = states[id] == nil
        var s = next(states[id] ?? CardState(), g)
        if g == .again {
            s.due = Self.today
        } else {
            s.reps += 1
            s.due = Self.today + max(1, Int(s.interval.rounded()))
        }
        states[id] = s
        if let i = front.firstIndex(of: id) { front.remove(at: i) }
        if isNew {
            let k = "french.cards.new.\(Self.today)"
            UserDefaults.standard.set(UserDefaults.standard.integer(forKey: k) + 1, forKey: k)
        }
        save()
        FrenchStudy.shared.mark()
        return g == .again
    }
}

// MARK: - Màn hình ôn thẻ

struct FrenchCardsView: View {
    var topic: FTopic? = nil
    @ObservedObject private var cards = FrenchCards.shared
    @ObservedObject private var look = FrenchLook.shared
    @State private var queue: [String] = []
    @State private var pos = 0
    @State private var shown = false
    @State private var done = 0
    @State private var again = 0
    @State private var started = false
    @State private var settings = false

    private var current: FWord? { queue.indices.contains(pos) ? FrenchData.wordById[queue[pos]] : nil }

    var body: some View {
        FrenchToolFrame(title: topic.map { "Thẻ ôn: \($0.name)" } ?? "Thẻ ôn từ vựng",
                        subtitle: started ? "Còn \(max(0, queue.count - pos)) thẻ · đã ôn \(done)" : "Taxi 1! và Taxi 2!") {
            if topic == nil {
                Button { settings = true } label: {
                    Image(systemName: "slider.horizontal.3").font(.system(size: 16, weight: .bold))
                        .frame(width: 40, height: 40).background(Circle().fill(FP.panel))
                }
                .accessibilityLabel("Tùy chỉnh thẻ ôn")
            }
        } content: {
            if !started {
                startPanel
            } else if let w = current {
                card(w)
            } else {
                finishedPanel
            }
        }
        .sheet(isPresented: $settings) { settingsSheet }
        .onAppear {
            if topic != nil { begin() }
            if FrenchDemo.arg("-frxdemo") == "reveal" { begin(); shown = true }
        }
    }

    // MARK: Bắt đầu

    private var startPanel: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 12) {
                    stat("\(cards.dueIds.count + cards.front.count)", "đến hạn")
                    stat("\(max(0, cards.newPerDay - cards.newToday))", "từ mới hôm nay")
                    stat("\(cards.learned)", "đã học")
                }
                Text("Lật thẻ, tự nhớ nghĩa rồi chấm: Quên, Khó, Nhớ hay Dễ. Từ quên sẽ quay lại ngay trong buổi và hôm sau; từ nhớ tốt giãn dần ra vài ngày, vài tuần.")
                    .font(.system(size: 15)).foregroundColor(FP.fg2)
                Picker("Quyển", selection: $cards.book) {
                    Text("Cả hai quyển").tag(0)
                    Text("Taxi 1!").tag(1)
                    Text("Taxi 2!").tag(2)
                }
                .pickerStyle(.segmented)
                Toggle("Nhìn tiếng Việt, nhớ tiếng Pháp", isOn: $cards.reverse).font(.system(size: 15, weight: .semibold))
                Button { begin() } label: {
                    Text(cards.session().isEmpty ? "Hôm nay ôn xong rồi" : "Bắt đầu ôn").frame(maxWidth: .infinity)
                }
                .buttonStyle(FrenchButtonStyle())
                .disabled(cards.session().isEmpty)
            }
            .padding(16)
        }
    }

    private func stat(_ n: String, _ label: String) -> some View {
        VStack(spacing: 2) {
            Text(n).font(.system(size: 26, weight: .heavy))
            Text(label).font(.system(size: 12, weight: .medium)).foregroundColor(FP.secondary)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 12)
        .background(RoundedRectangle(cornerRadius: 10).fill(FP.panel))
    }

    private func begin() {
        queue = cards.session(topic: topic?.words)
        pos = 0; shown = false; done = 0; again = 0
        started = true
        if let w = current, !cards.reverse { FrenchSay.say(w.withArticle) }
    }

    // MARK: Thẻ

    private func card(_ w: FWord) -> some View {
        VStack(spacing: 14) {
            ProgressView(value: Double(pos), total: Double(max(1, queue.count))).tint(NetflixStyle.red).padding(.horizontal, 16)
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 8) {
                        tag(cards.states[w.id] == nil ? "Từ mới" : "Ôn lại")
                        tag(w.bookTag)
                        if let g = w.genderVi, shown || cards.reverse == false { tag(g) }
                        Spacer()
                    }
                    if cards.reverse && !shown {
                        Text(w.vi).font(.system(size: 26, weight: .heavy))
                        Text("Từ tiếng Pháp là gì?").foregroundColor(FP.secondary)
                    } else {
                        HStack(alignment: .center) {
                            Text(w.withArticle).font(.system(size: 34, weight: .heavy)).minimumScaleFactor(0.5)
                            Spacer()
                            SayButton(text: w.withArticle, size: 48)
                        }
                    }
                    if shown {
                        Divider().overlay(FP.line)
                        if !cards.reverse { Text(w.vi).font(.system(size: 22, weight: .bold)) }
                        Text(w.posVi).font(.system(size: 13, weight: .semibold)).foregroundColor(FP.secondary)
                        examples(w)
                    }
                }
                .padding(18)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 16).fill(FP.panel))
                .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(FP.line, lineWidth: 1))
                .padding(.horizontal, 16)
                .contentShape(Rectangle())
                .onTapGesture { if !shown { reveal(w) } }
            }
            if shown { gradeBar(w) } else {
                Button { reveal(w) } label: { Text("Lật thẻ").frame(maxWidth: .infinity) }
                    .buttonStyle(FrenchButtonStyle())
                    .padding(.horizontal, 16).padding(.bottom, 12)
            }
        }
    }

    /// Câu ví dụ có dịch và giọng đọc (#27): câu mẫu của từ và tới 2 câu thoại trong bài có từ này.
    private func examples(_ w: FWord) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Câu ví dụ · chạm từ để tra").font(.system(size: 12, weight: .bold)).foregroundColor(FP.secondary)
            if !w.exFr.isEmpty { exampleRow(w.exFr, w.exVi, nil) }
            ForEach(Array(FrenchData.lessonSentences(for: w).enumerated()), id: \.offset) { _, s in
                exampleRow(s.fr, s.vi, s.tag)
            }
        }
    }

    private func exampleRow(_ fr: String, _ vi: String, _ tag: String?) -> some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                LookupText(text: fr, size: 16)
                Text(vi).font(.system(size: 14)).foregroundColor(FP.fg2)
                if let tag { Text(tag).font(.system(size: 11, weight: .semibold)).foregroundColor(FP.secondary) }
            }
            Spacer(minLength: 0)
            SayButton(text: fr, size: 32)
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 10).fill(FP.bg.opacity(0.6)))
    }

    private func tag(_ s: String) -> some View {
        Text(s).font(.system(size: 11, weight: .bold)).padding(.horizontal, 8).padding(.vertical, 4)
            .background(Capsule().fill(FP.bg)).overlay(Capsule().strokeBorder(FP.line, lineWidth: 1))
    }

    private func reveal(_ w: FWord) {
        withAnimation(.easeOut(duration: 0.18)) { shown = true }
        if cards.reverse { FrenchSay.say(w.withArticle) }
    }

    private func gradeBar(_ w: FWord) -> some View {
        HStack(spacing: 8) {
            gradeButton(w, .again, "Quên", 0xE53935)
            gradeButton(w, .hard, "Khó", 0xD98A00)
            gradeButton(w, .good, "Nhớ", 0x2E9E4F)
            gradeButton(w, .easy, "Dễ", 0x1F5FBF)
        }
        .padding(.horizontal, 16).padding(.bottom, 12)
    }

    private func gradeButton(_ w: FWord, _ g: FrenchCards.Grade, _ label: String, _ c: UInt32) -> some View {
        Button {
            let back = cards.grade(w.id, g)
            done += 1
            if back {
                again += 1
                let at = min(queue.count, pos + 4)
                queue.insert(w.id, at: at)
            }
            pos += 1
            shown = false
            if let n = current, !cards.reverse { FrenchSay.say(n.withArticle) }
        } label: {
            VStack(spacing: 2) {
                Text(label).font(.system(size: 15, weight: .bold))
                Text(cards.preview(w.id, g)).font(.system(size: 10, weight: .medium)).opacity(0.9)
            }
            .foregroundColor(.white)
            .frame(maxWidth: .infinity).padding(.vertical, 9)
            .background(RoundedRectangle(cornerRadius: 9).fill(Color(hex: c)))
        }
        .buttonStyle(.plain)
    }

    private var finishedPanel: some View {
        VStack(spacing: 14) {
            Spacer()
            Image(systemName: "checkmark.seal.fill").font(.system(size: 56)).foregroundColor(Color(hex: 0x2E9E4F))
            Text("Xong buổi ôn").font(.system(size: 24, weight: .heavy))
            Text("Đã ôn \(done) lượt, \(again) lần bấm Quên. Chuỗi học: \(FrenchStudy.shared.streak) ngày.")
                .foregroundColor(FP.fg2).multilineTextAlignment(.center)
            if topic == nil && !cards.session().isEmpty {
                Button("Ôn thêm") { begin() }.buttonStyle(FrenchButtonStyle())
            }
            Spacer()
        }
        .padding(24)
    }

    private var settingsSheet: some View {
        NavigationStack {
            Form {
                Stepper("Từ mới mỗi ngày: \(cards.newPerDay)", value: $cards.newPerDay, in: 0...50, step: 2)
                Picker("Quyển", selection: $cards.book) {
                    Text("Cả hai quyển").tag(0); Text("Taxi 1!").tag(1); Text("Taxi 2!").tag(2)
                }
                Toggle("Nhìn tiếng Việt, nhớ tiếng Pháp", isOn: $cards.reverse)
            }
            .navigationTitle("Thẻ ôn")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Xong") { settings = false } } }
        }
        .presentationDetents([.medium])
    }
}
