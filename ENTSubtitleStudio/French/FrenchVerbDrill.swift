// Luyện chia động từ nhanh (#13): app ra động từ, ngôi và thì; gõ dạng chia, chấm ngay.
// Động từ lấy từ verbs.json của Taxi 1! và Taxi 2!.
import SwiftUI

struct VerbQuestion: Identifiable, Equatable {
    let id = UUID()
    let verb: String   // id
    let tense: String
    let person: String
    static func == (a: VerbQuestion, b: VerbQuestion) -> Bool { a.id == b.id }
}

struct FrenchVerbDrill: View {
    @AppStorage("french.verbs.tenses") private var tensesRaw = "present,passe_compose"
    @AppStorage("french.verbs.book") private var book = 0
    @AppStorage("french.verbs.count") private var count = 10
    @State private var queue: [VerbQuestion] = []
    @State private var pos = 0
    @State private var typed = ""
    @State private var verdict: TuLuyen.Verdict? = nil
    @State private var results: [(VerbQuestion, Double, String)] = []
    @State private var started = false
    @State private var startTime = Date()
    @State private var elapsed: TimeInterval = 0
    @State private var streak = 0
    @FocusState private var typing: Bool

    private var tenses: Set<String> { Set(tensesRaw.split(separator: ",").map(String.init)) }
    private var pool: [FVerb] { FrenchData.verbs.filter { book == 0 || $0.book == book } }
    private var current: VerbQuestion? { queue.indices.contains(pos) ? queue[pos] : nil }

    var body: some View {
        FrenchToolFrame(title: "Chia động từ nhanh", subtitle: started ? "Câu \(min(pos + 1, queue.count))/\(queue.count) · chuỗi đúng \(streak)" : "\(pool.count) động từ của Taxi 1! và Taxi 2!") {
            if !started {
                setup
            } else if let q = current, let v = FrenchData.verbs.first(where: { $0.id == q.verb }) {
                question(q, v)
            } else {
                summary
            }
        }
        .onAppear {
            if FrenchDemo.arg("-frxdemo") == "verb", !started {
                begin()
                if let q = current, let v = FrenchData.verbs.first(where: { $0.id == q.verb }) {
                    typed = TuLuyen.fold(v.tenses[q.tense]?[q.person] ?? "x") + (TuLuyen.fold(v.tenses[q.tense]?[q.person] ?? "") == (v.tenses[q.tense]?[q.person] ?? "") ? "s" : "")
                    check(q, v)
                }
            }
        }
    }

    // MARK: Chọn thì

    private var setup: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("Chọn thì muốn luyện").font(.system(size: 16, weight: .bold))
                ForEach(FVerb.tenseOrder, id: \.self) { t in
                    Button { toggle(t) } label: {
                        HStack {
                            Image(systemName: tenses.contains(t) ? "checkmark.square.fill" : "square")
                                .foregroundColor(tenses.contains(t) ? NetflixStyle.red : FP.secondary)
                            Text(FVerb.tenseVi(t)).font(.system(size: 15, weight: .semibold))
                            Spacer()
                        }
                        .padding(12)
                        .background(RoundedRectangle(cornerRadius: 10).fill(FP.panel))
                    }
                    .buttonStyle(.plain)
                }
                Picker("Quyển", selection: $book) {
                    Text("Cả hai quyển").tag(0); Text("Taxi 1!").tag(1); Text("Taxi 2!").tag(2)
                }
                .pickerStyle(.segmented)
                Stepper("Số câu mỗi lượt: \(count)", value: $count, in: 5...40, step: 5)
                    .font(.system(size: 15, weight: .semibold))
                Button { begin() } label: { Text("Bắt đầu").frame(maxWidth: .infinity) }
                    .buttonStyle(FrenchButtonStyle())
                    .disabled(tenses.isEmpty || pool.isEmpty)
                Text("Gõ dạng chia, không cần gõ đại từ. Với passé composé dùng être, viết allé, allée hay allés đều được tính đúng.")
                    .font(.system(size: 13)).foregroundColor(FP.secondary)
            }
            .padding(16)
        }
    }

    private func toggle(_ t: String) {
        var s = tenses
        if s.contains(t) { s.remove(t) } else { s.insert(t) }
        tensesRaw = FVerb.tenseOrder.filter { s.contains($0) }.joined(separator: ",")
    }

    private func begin(_ only: [VerbQuestion]? = nil) {
        if let only {
            queue = only.map { VerbQuestion(verb: $0.verb, tense: $0.tense, person: $0.person) }.shuffled()
        } else {
            let ts = FVerb.tenseOrder.filter { tenses.contains($0) }
            // Ưu tiên động từ hay gặp (đầu danh sách mỗi quyển) nhưng vẫn trộn.
            let vs = pool
            queue = (0..<count).compactMap { i in
                let v = vs[min(vs.count - 1, Int(pow(Double.random(in: 0..<1), 1.6) * Double(vs.count)))]
                guard let t = ts.randomElement(), let p = FVerb.persons.randomElement(), v.tenses[t]?[p] != nil else { return nil }
                _ = i
                return VerbQuestion(verb: v.id, tense: t, person: p)
            }
        }
        pos = 0; typed = ""; verdict = nil; results = []; streak = 0
        startTime = Date()
        started = true
        typing = true
    }

    // MARK: Câu hỏi

    private func question(_ q: VerbQuestion, _ v: FVerb) -> some View {
        let form = v.tenses[q.tense]?[q.person] ?? ""
        return ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                ProgressView(value: Double(pos), total: Double(max(1, queue.count))).tint(NetflixStyle.red)
                VStack(alignment: .leading, spacing: 6) {
                    Text(FVerb.tenseVi(q.tense)).font(.system(size: 14, weight: .bold)).foregroundColor(NetflixStyle.red)
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text(v.inf).font(.system(size: 34, weight: .heavy))
                        Text(v.vi).font(.system(size: 16)).foregroundColor(FP.fg2)
                    }
                    HStack(spacing: 6) {
                        Text(Self.pronoun(q.person)).font(.system(size: 26, weight: .bold))
                        Text("…").font(.system(size: 26, weight: .bold)).foregroundColor(FP.secondary)
                    }
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 14).fill(FP.panel))

                TextField("Gõ dạng chia…", text: $typed)
                    .font(.system(size: 22, weight: .semibold))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .focused($typing)
                    .submitLabel(verdict == nil ? .done : .next)
                    .onSubmit { verdict == nil ? check(q, v) : next() }
                    .padding(12)
                    .background(RoundedRectangle(cornerRadius: 10).fill(FP.panel))
                    .disabled(verdict != nil)
                if verdict == nil {
                    AccentBar(text: $typed)
                    Button("Chấm") { check(q, v) }
                        .buttonStyle(FrenchButtonStyle())
                        .disabled(typed.trimmingCharacters(in: .whitespaces).isEmpty)
                } else if let vd = verdict {
                    feedback(vd, q, v, form)
                    Button(pos + 1 < queue.count ? "Câu tiếp" : "Xem kết quả") { next() }
                        .buttonStyle(FrenchButtonStyle())
                }
            }
            .padding(16)
        }
    }

    static func isRight(_ v: TuLuyen.Verdict) -> Bool {
        if case .right = v { return true }
        return false
    }

    static func pronoun(_ p: String) -> String {
        switch p {
        case "il": return "il / elle"
        case "ils": return "ils / elles"
        default: return p
        }
    }

    /// Các đáp án chấp nhận: dạng trong sách, có hoặc không có đại từ, hợp giống số với être.
    private func answers(_ q: VerbQuestion, _ v: FVerb) -> [String] {
        guard let f = v.tenses[q.tense]?[q.person] else { return [] }
        var forms = [f]
        if q.tense == "passe_compose", v.aux == "etre", !v.pp.isEmpty, f.hasSuffix(v.pp) {
            let stem = String(f.dropLast(v.pp.count))
            forms = [v.pp, v.pp + "e", v.pp + "s", v.pp + "es"].map { stem + $0 }
        }
        var out: [String] = []
        for x in forms {
            out.append(x)
            let subj = FVerb.subject(q.person, before: x)
            for s in subj.replacingOccurrences(of: " ", with: "").split(separator: "/") {
                let s = String(s)
                out.append(s.hasSuffix("'") ? s + x : s + " " + x)
            }
        }
        return out
    }

    private func check(_ q: VerbQuestion, _ v: FVerb) {
        guard verdict == nil else { return }
        let vd = TuLuyen.grade(typed, answers(q, v))
        verdict = vd
        let score: Double
        switch vd {
        case .right: score = 1; streak += 1
        case .nearly: score = 0.5; streak = 0
        case .wrong: score = 0; streak = 0
        }
        results.append((q, score, typed))
        FrenchStudy.shared.mark()
        if score == 1 {
            let subj = FVerb.subject(q.person, before: v.tenses[q.tense]?[q.person] ?? "")
            FrenchSay.say(subj.components(separatedBy: "/").first!.trimmingCharacters(in: .whitespaces) + (subj.hasSuffix("'") ? "" : " ") + (v.tenses[q.tense]?[q.person] ?? ""))
        }
    }

    private func next() {
        verdict = nil
        typed = ""
        pos += 1
        if pos >= queue.count { elapsed = Date().timeIntervalSince(startTime); typing = false } else { typing = true }
    }

    private func feedback(_ vd: TuLuyen.Verdict, _ q: VerbQuestion, _ v: FVerb, _ form: String) -> some View {
        let full = FVerb.subject(q.person, before: form) + form
        return VStack(alignment: .leading, spacing: 10) {
            switch vd {
            case .right:
                Label("Đúng: \(full)", systemImage: "checkmark.circle.fill").foregroundColor(Color(hex: 0x2E9E4F))
            case .nearly(let why):
                Label("Gần đúng: \(full)", systemImage: "exclamationmark.circle.fill").foregroundColor(Color(hex: 0xD98A00))
                Text(why).font(.system(size: 14)).foregroundColor(FP.fg2)
            case .wrong:
                Label("Chưa đúng. Đáp án: \(full)", systemImage: "xmark.circle.fill").foregroundColor(Color(hex: 0xE53935))
            }
            if q.tense == "passe_compose" {
                Text("Trợ động từ \(v.aux == "etre" ? "être" : "avoir"), phân từ \(v.pp)\(v.aux == "etre" ? " (hợp giống, số với chủ ngữ)" : "").")
                    .font(.system(size: 13)).foregroundColor(FP.secondary)
            }
            if !Self.isRight(vd) {
                VStack(alignment: .leading, spacing: 3) {
                    ForEach(FVerb.persons, id: \.self) { p in
                        if let f = v.tenses[q.tense]?[p] {
                            Text(FVerb.subject(p, before: f) + f)
                                .font(.system(size: 15, weight: p == q.person ? .bold : .regular))
                                .foregroundColor(p == q.person ? NetflixStyle.red : FP.fg)
                        }
                    }
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 10).fill(FP.panel))
            }
            if let ex = v.examples[q.tense] {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 2) {
                        LookupText(text: ex.fr, size: 15)
                        Text(ex.vi).font(.system(size: 13)).foregroundColor(FP.fg2)
                    }
                    Spacer(minLength: 0)
                    SayButton(text: ex.fr, size: 30)
                }
            }
        }
        .font(.system(size: 16, weight: .semibold))
    }

    // MARK: Kết quả

    private var summary: some View {
        let total = results.reduce(0) { $0 + $1.1 }
        let wrong = results.filter { $0.1 < 1 }
        return ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 12) {
                    box("\(String(format: "%.1f", total))/\(results.count)", "điểm")
                    box(String(format: "%.1f giây", elapsed / Double(max(1, results.count))), "mỗi câu")
                }
                if !wrong.isEmpty {
                    Text("Cần ôn lại").font(.system(size: 16, weight: .bold))
                    ForEach(Array(wrong.enumerated()), id: \.offset) { _, r in
                        if let v = FrenchData.verbs.first(where: { $0.id == r.0.verb }), let f = v.tenses[r.0.tense]?[r.0.person] {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("\(v.inf) · \(FVerb.tenseShort(r.0.tense))").font(.system(size: 13, weight: .bold)).foregroundColor(FP.secondary)
                                Text(FVerb.subject(r.0.person, before: f) + f).font(.system(size: 16, weight: .semibold))
                                if !r.2.isEmpty { Text("Bạn gõ: \(r.2)").font(.system(size: 13)).foregroundColor(Color(hex: 0xE53935)) }
                            }
                            .padding(10).frame(maxWidth: .infinity, alignment: .leading)
                            .background(RoundedRectangle(cornerRadius: 10).fill(FP.panel))
                        }
                    }
                    Button("Luyện lại các câu sai") { begin(wrong.map(\.0)) }.buttonStyle(FrenchButtonStyle())
                }
                Button("Lượt mới") { begin() }.buttonStyle(FrenchButtonStyle(fill: Color(hex: 0x2B5FA8)))
                Button("Đổi thì") { started = false }.buttonStyle(FrenchButtonStyle(fill: .gray))
            }
            .padding(16)
        }
    }

    private func box(_ n: String, _ label: String) -> some View {
        VStack(spacing: 2) {
            Text(n).font(.system(size: 26, weight: .heavy))
            Text(label).font(.system(size: 12)).foregroundColor(FP.secondary)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 14)
        .background(RoundedRectangle(cornerRadius: 10).fill(FP.panel))
    }
}
