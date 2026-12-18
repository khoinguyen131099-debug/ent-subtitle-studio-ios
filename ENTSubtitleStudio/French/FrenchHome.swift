// Mục 8. Tiếng Pháp: trang đầu kiểu Netflix (nền tối, Leçon đang học nổi bật, các hàng thẻ trượt ngang).
// Nội dung đọc thẳng từ FrenchA1/content/a1 đi kèm app; tiến độ Leçon đọc từ trang học (localStorage).
// Chạm một thẻ thì mở đúng trang đó trong trang học french-a1.
import SwiftUI

// MARK: - Nội dung

struct FrenchLesson: Identifiable {
    let id: String
    let number: Int?
    let titleVi: String
    let titleFr: String
    let minutes: Int
    let steps: [String]
    /// 1 là Taxi 1! (gói a1 của french-a1), 2 là Taxi 2! (gói a2 đi kèm app trong thư mục Taxi2).
    var book: Int { id.hasPrefix("a2.") ? 2 : 1 }

    /// "Leçon 10: Đi lối nào?" → "Đi lối nào?"
    var shortVi: String { Self.afterColon(titleVi) }
    /// "Leçon 10 : C'est par où ?" → "C'est par où ?"
    var shortFr: String { Self.afterColon(titleFr) }
    var badge: String { number.map(String.init) ?? "★" }

    private static func afterColon(_ s: String) -> String {
        guard let r = s.range(of: ":") else { return s }
        let rest = s[r.upperBound...].trimmingCharacters(in: .whitespaces)
        return rest.isEmpty ? s : rest
    }
}

struct FrenchTopic: Identifiable {
    let id: String
    let titleVi: String
    let titleFr: String
}

struct FrenchVerb: Identifiable {
    let id: String
    let inf: String
    let vi: String
}

enum FrenchCatalog {
    static let lessons: [FrenchLesson] = (load("lessons") + load("lessons", book: 2)).map { o in
        let id = o["id"] as? String ?? ""
        let steps = (o["steps"] as? [[String: Any]] ?? []).compactMap { $0["id"] as? String }
        return FrenchLesson(id: id, number: Int(id.components(separatedBy: ".").last ?? ""),
                            titleVi: TaxiBooks.mark(o["title_vi"] as? String ?? id, book: id.hasPrefix("a2.") ? 2 : 1),
                            titleFr: TaxiBooks.mark(o["title_fr"] as? String ?? "", book: id.hasPrefix("a2.") ? 2 : 1),
                            minutes: o["minutes"] as? Int ?? 0, steps: steps)
    }
    .sorted { ($0.book, $0.number ?? 10_000, $0.id) < ($1.book, $1.number ?? 10_000, $1.id) }

    static func lessons(book: Int) -> [FrenchLesson] { lessons.filter { $0.book == book } }

    static let grammar: [FrenchTopic] = (load("grammar") + load("grammar", book: 2)).map {
        FrenchTopic(id: $0["id"] as? String ?? "", titleVi: $0["title_vi"] as? String ?? "",
                    titleFr: $0["title_fr"] as? String ?? "")
    }

    static let verbs: [FrenchVerb] = (load("verbs") + load("verbs", book: 2)).map {
        FrenchVerb(id: $0["id"] as? String ?? "", inf: $0["inf"] as? String ?? "", vi: $0["vi"] as? String ?? "")
    }

    /// Động từ hay gặp ở A1 xếp trước, các động từ còn lại theo thứ tự của gói.
    static let commonVerbs: [FrenchVerb] = {
        let first = ["être", "avoir", "aller", "faire", "venir", "prendre", "vouloir", "pouvoir",
                     "parler", "habiter", "manger", "s'appeler"]
        let top = first.compactMap { inf in verbs.first { $0.inf == inf } }
        return top + verbs.filter { v in !first.contains(v.inf) }
    }()

    static let vocabCount = load("vocab").count + load("vocab", book: 2).count
    static let exerciseCount = load("exercises").count + load("exercises", book: 2).count

    /// book 1: FrenchA1/content/a1 (kho french-a1, chỉ đọc). book 2: Taxi2/content/a2 (Taxi 2! soạn riêng).
    private static func load(_ name: String, book: Int = 1) -> [[String: Any]] {
        guard let root = Bundle.main.url(forResource: book == 2 ? "Taxi2" : "FrenchA1", withExtension: nil),
              let data = try? Data(contentsOf: root.appendingPathComponent("content/\(book == 2 ? "a2" : "a1")/\(name).json")),
              let obj = try? JSONSerialization.jsonObject(with: data) else { return [] }
        if let arr = obj as? [[String: Any]] { return arr }
        if let dict = obj as? [String: Any], let arr = dict["items"] as? [[String: Any]] { return arr }
        return []
    }
}

// MARK: - Điều hướng giữa trang đầu và trang học

@MainActor
final class FrenchNav: ObservableObject {
    static let shared = FrenchNav()

    @Published var onHome = true
    /// id Leçon → các bước đã xong (đọc từ localStorage "french-a1-lessons" của trang học).
    @Published private(set) var done: [String: Set<String>] = [:]
    /// Leçon đang mở màn hình tự luyện (nil là đóng).
    @Published var practice: PracticeTarget? = nil
    /// Công cụ luyện thêm đang mở (thẻ ôn, nghe lặp, chép, nói, động từ, chủ đề, nhắc học).
    @Published var tool: FrenchToolTarget? = nil
    /// Từ vừa chạm trên trang bài học để tra.
    @Published var lookup: LookupItem? = nil
    /// Tăng mỗi khi làm xong một bài tự luyện, để trang đầu hiện điểm mới.
    @Published private(set) var practiceVersion = 0
    @Published var lastLesson: String? = UserDefaults.standard.string(forKey: "french.lastLesson") {
        didSet { UserDefaults.standard.set(lastLesson, forKey: "french.lastLesson") }
    }

    private init() {
        #if DEBUG
        let args = ProcessInfo.processInfo.arguments
        if args.contains("-frpage") { onHome = false }
        // Máy ảo chụp thử: mở thẳng bài tự luyện, ví dụ -frpractice a1.lesson.1
        if let i = args.firstIndex(of: "-frpractice"), i + 1 < args.count { practice = PracticeTarget(id: args[i + 1]) }
        if let w = FrenchDemo.arg("-frlookup") { lookup = LookupItem(word: w, sentence: "") }
        // Máy ảo chụp thử công cụ luyện thêm, ví dụ -frtool cards, -frtool topics:an-uong
        if let i = args.firstIndex(of: "-frtool"), i + 1 < args.count {
            let parts = args[i + 1].split(separator: ":").map(String.init)
            if let t = FrenchTool(rawValue: parts[0]) { tool = FrenchToolTarget(tool: t, topic: parts.count > 1 ? parts[1] : nil) }
        }
        // Máy ảo chụp thử nút Xem hết của Taxi 1!/Taxi 2!, ví dụ -frbook 2
        if let i = args.firstIndex(of: "-frbook"), i + 1 < args.count, let b = Int(args[i + 1]) {
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 6_000_000_000)
                self?.open("#/lessons", book: b)
            }
        }
        #endif
    }

    func practiceChanged() { practiceVersion += 1; FrenchStudy.shared.mark() }

    func open(_ hash: String, book: Int? = nil) {
        FrenchSpeech.shared.stop()
        FrenchWeb.shared.go(hash)
        withAnimation(.easeInOut(duration: 0.22)) { onHome = false }
        // Xem hết của Taxi 1!/Taxi 2!: cuộn danh sách Leçon tới đúng quyển (TaxiBooks.swift).
        if let book {
            let tok = String(Int(Date().timeIntervalSince1970 * 1000))
            let js = "window.__entDoJump && window.__entDoJump('\(book)', '\(tok)'); 0"
            for t in [0.15, 0.6, 1.5] {
                DispatchQueue.main.asyncAfter(deadline: .now() + t) {
                    Task { _ = await FrenchWeb.shared.evaluate(js) }
                }
            }
        }
    }

    func goHome() {
        FrenchSpeech.shared.stop()
        withAnimation(.easeInOut(duration: 0.22)) { onHome = true }
        refresh()
    }

    func refresh() {
        Task {
            guard let s = await FrenchWeb.shared.evaluate("localStorage.getItem('french-a1-lessons') || '{}'") as? String,
                  let obj = try? JSONSerialization.jsonObject(with: Data(s.utf8)) as? [String: Any] else { return }
            var out: [String: Set<String>] = [:]
            for (k, v) in obj {
                if let d = (v as? [String: Any])?["done"] as? [String] { out[k] = Set(d) }
            }
            if out != done { done = out }
        }
    }

    /// Trang học vừa đổi địa chỉ: nhớ Leçon đang mở để thẻ "Học tiếp" chỉ đúng bài.
    func routeChanged(_ hash: String) {
        let parts = hash.replacingOccurrences(of: "#", with: "").split(separator: "/").map(String.init)
        if parts.count >= 2, parts[0] == "lessons", FrenchCatalog.lessons.contains(where: { $0.id == parts[1] }) {
            lastLesson = parts[1]
            FrenchStudy.shared.mark()
        }
    }

    func doneCount(_ l: FrenchLesson) -> Int { l.steps.filter { done[l.id]?.contains($0) == true }.count }
    func finished(_ l: FrenchLesson) -> Bool { !l.steps.isEmpty && doneCount(l) >= l.steps.count }
    func started(_ l: FrenchLesson) -> Bool { doneCount(l) > 0 }
    /// Số thứ tự (từ 1) của bước đầu tiên chưa xong; xong hết thì 1.
    func nextStep(_ l: FrenchLesson) -> Int {
        (l.steps.firstIndex { done[l.id]?.contains($0) != true } ?? 0) + 1
    }

    /// Đang học dở: Leçon vừa mở lên đầu, rồi theo số bài.
    var inProgress: [FrenchLesson] {
        let list = FrenchCatalog.lessons.filter { started($0) && !finished($0) }
        guard let last = lastLesson, let i = list.firstIndex(where: { $0.id == last }) else { return list }
        var out = list
        out.insert(out.remove(at: i), at: 0)
        return out
    }

    /// Bài cho thẻ lớn: bài vừa mở (nếu chưa xong), bài đang dở, bài đầu tiên chưa học.
    var featured: FrenchLesson? {
        let all = FrenchCatalog.lessons
        if let last = lastLesson, let l = all.first(where: { $0.id == last }), !finished(l) { return l }
        if let l = inProgress.first { return l }
        return all.first { $0.number != nil && !finished($0) } ?? all.first
    }
}

// MARK: - Trang đầu

enum FrenchStyle {
    static let pairs: [(UInt32, UInt32)] = [
        (0x1F3FA0, 0x0A1433), (0x8C1B2E, 0x2A0710), (0x0E6E6A, 0x06231F), (0x6A2C91, 0x1C0B2A), (0xB4561B, 0x2E1306),
        (0x2B5FA8, 0x0B1A33), (0xA3204D, 0x2A0816), (0x3F7A2E, 0x0F2109), (0x1E4E7A, 0x08172A), (0x7A3B16, 0x200E05),
    ]
    static func gradient(_ seed: Int) -> LinearGradient {
        let p = pairs[abs(seed) % pairs.count]
        return LinearGradient(colors: [Color(hex: p.0), Color(hex: p.1)], startPoint: .topLeading, endPoint: .bottomTrailing)
    }
    static func seed(_ l: FrenchLesson) -> Int { (l.number ?? 7) + (l.book == 2 ? 5 : 0) }
}

/// Lá cờ Pháp nhỏ làm dấu hiệu trên thẻ.
struct FrenchFlag: View {
    var height: CGFloat = 14
    var body: some View {
        HStack(spacing: 0) {
            Color(hex: 0x1F4FD1); Color.white; Color(hex: 0xE50914)
        }
        .frame(width: height * 0.9, height: height)
        .clipShape(RoundedRectangle(cornerRadius: 1.5))
    }
}

struct FrenchHome: View {
    @ObservedObject private var look = FrenchLook.shared
    @ObservedObject private var nav = FrenchNav.shared
    @ObservedObject private var speech = FrenchSpeech.shared
    @Environment(\.horizontalSizeClass) private var hSize
    @State private var bannerLater = UserDefaults.standard.bool(forKey: "french.bannerLater")

    private var wide: Bool { hSize == .regular }
    private var lessons: [FrenchLesson] { FrenchCatalog.lessons }

    var body: some View {
        ZStack {
            FP.bg.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    brand
                    if showBanner { banner.padding(.horizontal, 16) }
                    if let f = nav.featured { hero(f) }
                    if !nav.inProgress.isEmpty {
                        section("Đang học dở", more: nil) {
                            ForEach(nav.inProgress) { continueCard($0) }
                        }
                    }
                    FrenchExtrasRow(wide: wide)
                    section("Taxi 1!", more: "#/lessons", book: 1) {
                        ForEach(FrenchCatalog.lessons(book: 1)) { poster($0) }
                    }
                    if !FrenchCatalog.lessons(book: 2).isEmpty {
                        section("Taxi 2!", more: "#/lessons", book: 2) {
                            ForEach(FrenchCatalog.lessons(book: 2)) { poster($0) }
                        }
                    }
                    FrenchPracticeRow(wide: wide)
                    section("Ngữ pháp", more: "#/grammar") {
                        ForEach(Array(FrenchCatalog.grammar.enumerated()), id: \.element.id) { i, t in grammarCard(t, i) }
                    }
                    section("Động từ hay gặp", more: "#/verbs") {
                        ForEach(Array(FrenchCatalog.commonVerbs.prefix(24).enumerated()), id: \.element.id) { i, v in verbCard(v, i) }
                    }
                    practice
                }
                .padding(.top, 4).padding(.bottom, 40)
                .frame(maxWidth: 1200)
                .frame(maxWidth: .infinity)
            }
        }
        .foregroundColor(FP.fg)
        .environment(\.colorScheme, FP.scheme)
        .onAppear { nav.refresh(); speech.refresh() }
    }

    // MARK: Đầu trang

    private var brand: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                FrenchFlag(height: 20)
                (Text("FRANÇAIS").foregroundColor(NetflixStyle.red) + Text(FrenchCatalog.lessons(book: 2).isEmpty ? " A1" : " A1·A2"))
                    .font(.system(size: 24, weight: .black))
                Spacer()
                FrenchLookButton()
                Button { nav.open("#/"); FrenchWeb.shared.openSearch() } label: {
                    Image(systemName: "magnifyingglass").font(.system(size: 20, weight: .semibold))
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Tìm kiếm")
            }
            .padding(.horizontal, 16)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    chip("Leçon", "#/lessons")
                    chip("Ngữ pháp", "#/grammar")
                    chip("Động từ", "#/verbs")
                    chip("Từ vựng", "#/flashcards")
                    chip("Bài tập", "#/practice")
                    if let f = nav.featured, TuLuyen.items[f.id] != nil {
                        Button { nav.practice = PracticeTarget(id: f.id) } label: {
                            Text("Tự luyện").font(.system(size: 14.5, weight: .medium))
                                .padding(.horizontal, 14).frame(height: 34)
                                .overlay(Capsule().strokeBorder(FP.fg.opacity(0.55), lineWidth: 1))
                                .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                    chip("Trang học", "#/")
                }
                .padding(.horizontal, 16)
            }
        }
    }

    private func chip(_ title: String, _ hash: String) -> some View {
        Button { nav.open(hash) } label: {
            Text(title).font(.system(size: 14.5, weight: .medium))
                .padding(.horizontal, 14).frame(height: 34)
                .overlay(Capsule().strokeBorder(FP.fg.opacity(0.55), lineWidth: 1))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    // MARK: Thẻ lớn "Học tiếp"

    private func hero(_ l: FrenchLesson) -> some View {
        let h: CGFloat = wide ? 380 : 400
        let doneN = nav.doneCount(l), total = max(1, l.steps.count)
        let started = doneN > 0
        let left = Int((Double(l.minutes) * Double(total - doneN) / Double(total)).rounded())
        return ZStack(alignment: .bottomLeading) {
            FrenchStyle.gradient(FrenchStyle.seed(l))
            // "Ảnh bìa": số bài lớn mờ và câu tiếng Pháp của bài.
            Text(l.badge)
                .font(.system(size: h * 0.62, weight: .black))
                .foregroundColor(.white.opacity(0.16))
                .lineLimit(1).minimumScaleFactor(0.4)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                .padding(.trailing, 14).padding(.top, h * 0.12)
            Text("« \(l.shortFr) »")
                .font(.system(size: wide ? 40 : 30, weight: .heavy))
                .foregroundColor(.white.opacity(0.24))
                .lineLimit(2)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .padding(.horizontal, 22).padding(.top, 60)
            LinearGradient(colors: [.clear, .black.opacity(0.45), .black.opacity(0.94)], startPoint: .top, endPoint: .bottom)
            FrenchFlag(height: 16)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .padding(20)
            VStack(alignment: .leading, spacing: 9) {
                Text(started ? "HỌC TIẾP" : (nav.finished(l) ? "ÔN LẠI" : "BẮT ĐẦU"))
                    .font(.system(size: 12, weight: .heavy)).kerning(1.5).foregroundColor(NetflixStyle.red)
                Text(l.titleVi).font(.system(size: wide ? 36 : 28, weight: .heavy)).lineLimit(2)
                    .minimumScaleFactor(0.8)
                    .shadow(color: .black.opacity(0.5), radius: 6)
                Group {
                    if started {
                        Text("\(l.shortFr)  ·  Bước \(doneN)/\(total)  ·  còn khoảng \(left) phút")
                    } else {
                        Text("\(l.shortFr)  ·  \(total) bước  ·  khoảng \(l.minutes) phút")
                    }
                }
                .font(.system(size: wide ? 15 : 13.5, weight: .medium)).foregroundColor(Color(white: 0.85)).lineLimit(1)
                if started { progressBar(Double(doneN) / Double(total)).frame(width: 220) }
                HStack(spacing: 10) {
                    Button { nav.open("#/lessons/\(l.id)/\(nav.nextStep(l))") } label: {
                        Label(started ? "Học tiếp" : "Bắt đầu", systemImage: "play.fill")
                            .font(.system(size: 16, weight: .bold)).foregroundColor(.black)
                            .padding(.horizontal, 22).frame(height: 44)
                            .background(RoundedRectangle(cornerRadius: 6).fill(Color.white))
                    }
                    Button { nav.open("#/lessons/\(l.id)") } label: {
                        Label("Tổng quan", systemImage: "info.circle")
                            .font(.system(size: 16, weight: .bold))
                            .padding(.horizontal, 20).frame(height: 44)
                            .background(RoundedRectangle(cornerRadius: 6).fill(Color.white.opacity(0.22)))
                    }
                }
                .buttonStyle(.plain)
                .padding(.top, 4)
            }
            .padding(20)
        }
        .foregroundColor(.white)
        .environment(\.colorScheme, .dark)
        .frame(height: h)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.white.opacity(0.12), lineWidth: 1))
        .shadow(color: FP.shadow, radius: 18, y: 8)
        .padding(.horizontal, 16)
    }

    private func progressBar(_ p: Double) -> some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Rectangle().fill(Color.white.opacity(0.28))
                Rectangle().fill(NetflixStyle.red).frame(width: g.size.width * min(1, max(0, p)))
            }
        }
        .frame(height: 3)
    }

    // MARK: Hàng cuộn ngang

    private func section<C: View>(_ title: String, more: String?, book: Int? = nil, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(title).font(.system(size: 19, weight: .bold))
                if let more {
                    Button { nav.open(more, book: book) } label: {
                        Text("Xem hết ›").font(.system(size: 13.5, weight: .semibold)).foregroundColor(FP.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 10) { content() }
                    .padding(.horizontal, 16)
            }
        }
    }

    private func continueCard(_ l: FrenchLesson) -> some View {
        let w: CGFloat = wide ? 250 : 168
        let d = nav.doneCount(l), t = max(1, l.steps.count)
        return Button { nav.open("#/lessons/\(l.id)/\(nav.nextStep(l))") } label: {
            VStack(alignment: .leading, spacing: 7) {
                ZStack(alignment: .bottomLeading) {
                    FrenchStyle.gradient(FrenchStyle.seed(l))
                    Text(l.badge).font(.system(size: w * 0.5, weight: .black)).foregroundColor(.white.opacity(0.2))
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                        .padding(.trailing, 6).offset(y: w * 0.06)
                    LinearGradient(colors: [.clear, .black.opacity(0.7)], startPoint: .center, endPoint: .bottom)
                    FrenchFlag(height: 11).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).padding(8)
                    Image(systemName: "play.fill").font(.system(size: 17, weight: .bold))
                        .frame(width: 40, height: 40)
                        .background(Circle().fill(Color.black.opacity(0.45)))
                        .overlay(Circle().strokeBorder(Color.white, lineWidth: 1.5))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    VStack(alignment: .leading, spacing: 5) {
                        Text("Taxi \(l.book)! · Bước \(d)/\(t)").font(.system(size: 11, weight: .semibold)).padding(.horizontal, 8)
                        progressBar(Double(d) / Double(t))
                    }
                }
                .foregroundColor(.white)
                .frame(width: w, height: w * 9 / 16)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                Text(l.titleVi).font(.system(size: 13, weight: .semibold)).foregroundColor(FP.fg2)
                    .lineLimit(1).frame(width: w, alignment: .leading)
            }
        }
        .buttonStyle(.plain)
    }

    private func poster(_ l: FrenchLesson) -> some View {
        let w: CGFloat = wide ? 150 : 118
        let d = nav.doneCount(l), t = max(1, l.steps.count)
        return Button { nav.open("#/lessons/\(l.id)") } label: {
            ZStack(alignment: .topLeading) {
                FrenchStyle.gradient(FrenchStyle.seed(l))
                LinearGradient(colors: [.clear, .black.opacity(0.75)], startPoint: .center, endPoint: .bottom)
                VStack(alignment: .leading, spacing: 0) {
                    Text(l.number == nil ? "BÀI MẪU" : "LEÇON").font(.system(size: 11, weight: .heavy)).opacity(0.8)
                    Text(l.badge).font(.system(size: w * 0.48, weight: .black)).lineLimit(1).minimumScaleFactor(0.5)
                    Spacer(minLength: 0)
                    Text(l.shortVi).font(.system(size: 14, weight: .bold)).lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(l.shortFr).font(.system(size: 11, weight: .medium)).foregroundColor(Color(white: 0.8))
                        .lineLimit(1).padding(.top, 3)
                }
                .padding(10).padding(.bottom, 4)
                if nav.finished(l) {
                    Image(systemName: "checkmark.circle.fill").font(.system(size: 19))
                        .symbolRenderingMode(.palette).foregroundStyle(.white, Color(hex: 0x2EBD59))
                        .frame(maxWidth: .infinity, alignment: .trailing).padding(8)
                } else if d > 0 {
                    progressBar(Double(d) / Double(t)).frame(maxHeight: .infinity, alignment: .bottom)
                }
            }
            .foregroundColor(.white)
            .frame(width: w, height: w * 1.45)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color.white.opacity(0.1), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(l.titleVi)
    }

    private func grammarCard(_ t: FrenchTopic, _ i: Int) -> some View {
        let w: CGFloat = wide ? 250 : 168
        return Button { nav.open("#/grammar/\(t.id)") } label: {
            VStack(alignment: .leading, spacing: 7) {
                ZStack(alignment: .topLeading) {
                    LinearGradient(colors: [Color(hex: FrenchStyle.pairs[(i * 3 + 1) % FrenchStyle.pairs.count].0), Color(white: 0.04)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing)
                    Text("§").font(.system(size: w * 0.45, weight: .black)).foregroundColor(.white.opacity(0.12))
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing).padding(.trailing, 8)
                    Text(t.titleFr).font(.system(size: 15, weight: .heavy)).lineLimit(3).padding(10)
                }
                .foregroundColor(.white)
                .frame(width: w, height: w * 9 / 16)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                Text(t.titleVi).font(.system(size: 13, weight: .semibold)).foregroundColor(FP.fg2)
                    .lineLimit(1).frame(width: w, alignment: .leading)
            }
        }
        .buttonStyle(.plain)
    }

    private func verbCard(_ v: FrenchVerb, _ i: Int) -> some View {
        let w: CGFloat = wide ? 120 : 98
        return Button { nav.open("#/verbs/\(v.id)") } label: {
            VStack(spacing: 4) {
                Text(v.inf).font(.system(size: 19, weight: .heavy)).lineLimit(1).minimumScaleFactor(0.6)
                Text(v.vi).font(.system(size: 11, weight: .medium)).foregroundColor(Color(white: 0.82)).lineLimit(1)
            }
            .foregroundColor(.white)
            .padding(.horizontal, 6)
            .frame(width: w, height: w * 0.78)
            .background(LinearGradient(colors: [Color(hex: FrenchStyle.pairs[i % FrenchStyle.pairs.count].0), Color(white: 0.05)],
                                       startPoint: .topLeading, endPoint: .bottomTrailing))
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    // MARK: Luyện nhanh

    private var practice: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Luyện nhanh").font(.system(size: 19, weight: .bold))
            LazyVGrid(columns: [GridItem(.adaptive(minimum: wide ? 240 : 150), spacing: 10)], spacing: 10) {
                tile("Thẻ từ vựng", "\(FrenchCatalog.vocabCount) từ, lật thẻ", "rectangle.on.rectangle.angled", 0, "#/flashcards")
                if let f = nav.featured, TuLuyen.items[f.id] != nil {
                    tile("Tự luyện chấm điểm", "Taxi \(f.book)! · Leçon \(f.badge), \(TuLuyen.items[f.id]?.count ?? 0) câu", "pencil.and.list.clipboard", 6, "") {
                        nav.practice = PracticeTarget(id: f.id)
                    }
                }
                tile("Bài tập", "\(FrenchCatalog.exerciseCount) câu", "checklist", 1, "#/practice")
                tile("Ôn hôm nay", "Câu đến hạn ôn", "calendar", 2, "#/today")
                tile("Sổ lỗi", "Câu từng làm sai", "exclamationmark.bubble", 3, "#/mistakes")
                tile("Từ của tôi", "Từ bạn tự thêm", "text.badge.plus", 4, "#/words")
                tile("Cài đặt", "Giọng đọc, sao lưu", "gearshape", 8, "#/settings")
            }
        }
        .padding(.horizontal, 16)
    }

    private func tile(_ title: String, _ sub: String, _ icon: String, _ c: Int, _ hash: String,
                      action: (() -> Void)? = nil) -> some View {
        Button { if let action { action() } else { nav.open(hash) } } label: {
            HStack(spacing: 12) {
                Image(systemName: icon).font(.system(size: 16, weight: .semibold))
                    .frame(width: 36, height: 36)
                    .background(RoundedRectangle(cornerRadius: 9).fill(Color(hex: FrenchStyle.pairs[c % FrenchStyle.pairs.count].0)))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.system(size: 15, weight: .bold)).lineLimit(1)
                    Text(sub).font(.system(size: 12, weight: .medium)).foregroundColor(FP.secondary).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 10).fill(FP.panel))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(FP.line, lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: Giọng Piper

    private var showBanner: Bool {
        guard speech.supported else { return false }
        return speech.downloading || speech.errorText != nil || (!speech.installed && !bannerLater)
    }

    private var banner: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "waveform").font(.system(size: 18, weight: .semibold))
                    .foregroundColor(Color(hex: 0x7FA2FF)).frame(width: 26)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Giọng Piper tiếng Pháp").font(.system(size: 15, weight: .semibold))
                    if speech.downloading {
                        Text("Đang tải giọng Siwis… \(Int(speech.progress * 100))%. Giữ app mở đến khi xong.")
                            .font(.system(size: 13.5)).foregroundColor(FP.secondary)
                        ProgressView(value: speech.progress).tint(NetflixStyle.red)
                    } else if let err = speech.errorText {
                        Text(err).font(.system(size: 13.5)).foregroundColor(Color(hex: 0xFF8A80))
                    } else {
                        Text("Nút Nghe đang dùng giọng của máy. Tải giọng Siwis (khoảng \(speech.catalog.sizeMB) MB, một lần) để nghe bằng Piper, không cần mạng.")
                            .font(.system(size: 13.5)).foregroundColor(FP.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 0)
            }
            if !speech.downloading {
                HStack(spacing: 10) {
                    Spacer(minLength: 0)
                    Button(speech.errorText == nil ? "Để sau" : "Đóng") {
                        speech.errorText = nil
                        bannerLater = true
                        UserDefaults.standard.set(true, forKey: "french.bannerLater")
                    }
                    .buttonStyle(.bordered).tint(FP.fg)
                    Button(speech.errorText == nil ? "Tải giọng" : "Thử lại") { speech.download() }
                        .buttonStyle(.borderedProminent).tint(NetflixStyle.red)
                }
                .font(.system(size: 14.5, weight: .medium))
            }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(FP.panel))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(FP.line, lineWidth: 1))
    }
}
