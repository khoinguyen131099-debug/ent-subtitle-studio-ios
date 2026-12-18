// Học theo chủ đề (#28) và màn chuỗi ngày học, nhắc học (#5).
import SwiftUI

struct FrenchTopicsView: View {
    var startTopic: String? = nil
    @State private var open: FTopic? = nil
    @Environment(\.horizontalSizeClass) private var hSize

    var body: some View {
        FrenchToolFrame(title: "Học theo chủ đề", subtitle: "Từ vựng và mẫu câu của Taxi 1! và Taxi 2!") {
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: hSize == .regular ? 220 : 155), spacing: 12)], spacing: 12) {
                    ForEach(Array(FrenchData.topics.enumerated()), id: \.element.id) { i, t in
                        Button { open = t } label: {
                            VStack(alignment: .leading, spacing: 8) {
                                Image(systemName: t.icon).font(.system(size: 24, weight: .bold))
                                Spacer(minLength: 0)
                                Text(t.name).font(.system(size: 16, weight: .heavy)).lineLimit(2).multilineTextAlignment(.leading)
                                Text("\(t.words.count) từ · \(t.sentences.count) câu").font(.system(size: 12, weight: .medium)).opacity(0.85)
                            }
                            .foregroundColor(.white)
                            .padding(14)
                            .frame(maxWidth: .infinity, minHeight: 130, alignment: .leading)
                            .background(FrenchStyle.gradient(i * 3 + 1))
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(16)
            }
        }
        .fullScreenCover(item: $open) { t in FrenchTopicDetail(topic: t) }
        .onAppear {
            if let s = startTopic, open == nil { open = FrenchData.topics.first { $0.id == s } }
        }
    }
}

struct FrenchTopicDetail: View {
    let topic: FTopic
    @State private var tab = 0
    @State private var book = 0
    @State private var cards = false
    @State private var lookup: LookupItem? = nil

    private var words: [FWord] {
        topic.words.compactMap { FrenchData.wordById[$0] }.filter { book == 0 || $0.book == book }
    }
    private var sentences: [FTopic.Sentence] { topic.sentences.filter { book == 0 || $0.book == book } }

    var body: some View {
        FrenchToolFrame(title: topic.name, subtitle: "\(words.count) từ · \(sentences.count) câu") {
            VStack(spacing: 10) {
                Picker("", selection: $tab) {
                    Text("Từ vựng").tag(0); Text("Mẫu câu").tag(1)
                }
                .pickerStyle(.segmented)
                Picker("Quyển", selection: $book) {
                    Text("Cả hai").tag(0); Text("Taxi 1!").tag(1); Text("Taxi 2!").tag(2)
                }
                .pickerStyle(.segmented)
            }
            .padding(.horizontal, 16)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 8) {
                    if tab == 0 {
                        Button { cards = true } label: {
                            Label("Ôn thẻ chủ đề này", systemImage: "rectangle.on.rectangle.angled").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(FrenchButtonStyle())
                        .padding(.bottom, 4)
                        ForEach(words) { w in wordRow(w) }
                    } else {
                        Text("Câu lấy từ các đoạn thoại và ví dụ trong sách. Chạm vào từ để tra.")
                            .font(.system(size: 13)).foregroundColor(FP.secondary)
                        ForEach(Array(sentences.enumerated()), id: \.offset) { _, s in sentenceRow(s) }
                    }
                }
                .padding(16)
            }
        }
        .fullScreenCover(isPresented: $cards) { FrenchCardsView(topic: topic) }
        .sheet(item: $lookup) { FrenchLookupSheet(item: $0) }
    }

    private func wordRow(_ w: FWord) -> some View {
        HStack(spacing: 10) {
            Button { lookup = LookupItem(word: w.fr) } label: {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(w.withArticle).font(.system(size: 17, weight: .bold))
                        if let g = w.gender {
                            Text(g == "f" ? "f" : "m").font(.system(size: 11, weight: .heavy)).foregroundColor(.white)
                                .frame(width: 18, height: 18)
                                .background(Circle().fill(Color(hex: g == "f" ? 0xC2185B : 0x1F5FBF)))
                        }
                    }
                    Text(w.vi).font(.system(size: 14)).foregroundColor(FP.fg2).lineLimit(2)
                    Text(w.bookTag).font(.system(size: 11, weight: .semibold)).foregroundColor(FP.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            SayButton(text: w.withArticle, size: 32)
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 10).fill(FP.panel))
    }

    private func sentenceRow(_ s: FTopic.Sentence) -> some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                LookupText(text: s.fr, size: 16)
                Text(s.vi).font(.system(size: 14)).foregroundColor(FP.fg2)
                Text(s.tag).font(.system(size: 11, weight: .semibold)).foregroundColor(FP.secondary)
            }
            Spacer(minLength: 0)
            SayButton(text: s.fr, size: 32)
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 10).fill(FP.panel))
    }
}

// MARK: - Chuỗi ngày học và nhắc học (#5)

struct FrenchRemindView: View {
    @ObservedObject private var study = FrenchStudy.shared
    @ObservedObject private var cards = FrenchCards.shared

    private func timeBinding(_ kp: ReferenceWritableKeyPath<FrenchStudy, Int>) -> Binding<Date> {
        Binding(get: {
            Calendar.current.date(bySettingHour: study[keyPath: kp] / 60, minute: study[keyPath: kp] % 60, second: 0, of: Date()) ?? Date()
        }, set: { d in
            let c = Calendar.current.dateComponents([.hour, .minute], from: d)
            study[keyPath: kp] = (c.hour ?? 0) * 60 + (c.minute ?? 0)
        })
    }

    var body: some View {
        FrenchToolFrame(title: "Chuỗi ngày học, nhắc học", subtitle: "Hôm nay \(study.studiedToday ? "đã học" : "chưa học")") {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack(spacing: 12) {
                        big("\(study.streak)", "ngày liền", "flame.fill", 0xE8590C)
                        big("\(study.best)", "dài nhất", "trophy.fill", 0xD98A00)
                        big("\(cards.dueCount)", "thẻ đến hạn", "rectangle.on.rectangle.angled", 0x2B5FA8)
                    }
                    HStack(spacing: 6) {
                        ForEach(Array(study.week.enumerated()), id: \.offset) { _, d in
                            VStack(spacing: 4) {
                                Circle().fill(d.1 ? Color(hex: 0xE8590C) : FP.panel)
                                    .overlay(Circle().strokeBorder(FP.line, lineWidth: d.1 ? 0 : 1))
                                    .overlay(Image(systemName: "checkmark").font(.system(size: 12, weight: .heavy)).foregroundColor(.white).opacity(d.1 ? 1 : 0))
                                    .frame(width: 30, height: 30)
                                Text(d.0).font(.system(size: 11, weight: .semibold)).foregroundColor(FP.secondary)
                            }
                            .frame(maxWidth: .infinity)
                        }
                    }
                    Text("Mỗi lần ôn thẻ, nghe chép, luyện nói, chia động từ hay làm bài tự luyện đều tính là một ngày học.")
                        .font(.system(size: 13)).foregroundColor(FP.secondary)

                    section("Nhắc học mỗi ngày") {
                        Toggle("Bật nhắc học", isOn: Binding(get: { study.dailyOn }, set: { on in
                            if on { study.enable(.daily) } else { study.dailyOn = false }
                        }))
                        if study.dailyOn {
                            DatePicker("Giờ nhắc", selection: timeBinding(\.dailyMinute), displayedComponents: .hourAndMinute)
                            Text("Ngày nào đã học trước giờ này thì app không nhắc.").font(.system(size: 12)).foregroundColor(FP.secondary)
                        }
                    }
                    section("Nhắc ôn trước buổi học trên lớp") {
                        Toggle("Bật nhắc trước buổi học", isOn: Binding(get: { study.classOn }, set: { on in
                            if on { study.enable(.klass) } else { study.classOn = false }
                        }))
                        Picker("Ngày học", selection: $study.classWeekday) {
                            ForEach(1...7, id: \.self) { Text(FrenchStudy.weekdayNames[$0 - 1].capitalized).tag($0) }
                        }
                        DatePicker("Giờ vào lớp", selection: timeBinding(\.classMinute), displayedComponents: .hourAndMinute)
                        Text("Nhắc lúc 20:00 tối hôm trước và 2 tiếng trước giờ học (\(FrenchStudy.weekdayNames[study.classWeekday - 1]) \(FrenchStudy.timeText(study.classMinute)) thì nhắc lúc \(FrenchStudy.timeText(max(0, study.classMinute - 120)))).")
                            .font(.system(size: 12)).foregroundColor(FP.secondary)
                    }
                    if study.denied {
                        Text("Máy chưa cho app gửi thông báo. Mở Cài đặt > ENT Subtitle Studio > Thông báo để bật.")
                            .font(.system(size: 14, weight: .semibold)).foregroundColor(Color(hex: 0xE53935))
                    }
                }
                .padding(16)
            }
        }
        .tint(NetflixStyle.red)
    }

    private func big(_ n: String, _ label: String, _ icon: String, _ c: UInt32) -> some View {
        VStack(spacing: 4) {
            Image(systemName: icon).font(.system(size: 18, weight: .bold)).foregroundColor(Color(hex: c))
            Text(n).font(.system(size: 26, weight: .heavy))
            Text(label).font(.system(size: 12)).foregroundColor(FP.secondary)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 12)
        .background(RoundedRectangle(cornerRadius: 12).fill(FP.panel))
    }

    private func section<C: View>(_ title: String, @ViewBuilder _ c: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.system(size: 16, weight: .bold))
            c()
        }
        .font(.system(size: 15, weight: .semibold))
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 12).fill(FP.panel))
    }
}
