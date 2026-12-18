// Bảng "Nhân vật" của mục Sách: người nói trong chương đang đọc, chọn nam/nữ, chọn giọng và nghe thử.
import SwiftUI

/// Một lựa chọn giọng trong menu: giọng Piper + người đọc.
struct CastVoiceOption: Hashable {
    let title: String
    let voice: String
    let speaker: Int

    static func all(_ voices: [PiperVoice]) -> [CastVoiceOption] {
        var out: [CastVoiceOption] = []
        for v in voices {
            let short = shortName(v.name)
            if v.speakers.count > 1 {
                for (k, sp) in v.speakers.enumerated() { out.append(CastVoiceOption(title: "\(short) · \(sp)", voice: v.name, speaker: k)) }
            } else {
                out.append(CastVoiceOption(title: short, voice: v.name, speaker: 0))
            }
        }
        return out
    }

    static func shortName(_ n: String) -> String {
        n.replacingOccurrences(of: "vi_VN-", with: "").replacingOccurrences(of: "-medium", with: "")
            .replacingOccurrences(of: "-low", with: "").replacingOccurrences(of: "-x_low", with: "")
    }

    static func describe(_ v: CastVoice?, _ voices: [PiperVoice]) -> String {
        guard let v else { return "Giọng dẫn chuyện" }
        var t = v.voice.isEmpty ? "Giọng dẫn chuyện" : shortName(v.voice)
        if !v.voice.isEmpty, let pv = voices.first(where: { $0.name == v.voice }), pv.speakers.count > 1,
           pv.speakers.indices.contains(v.speaker) {
            t += " · " + pv.speakers[v.speaker]
        }
        if v.pitch != 0 { t += v.pitch > 0 ? ", cao \(v.pitch)" : ", trầm \(-v.pitch)" }
        return t
    }
}

struct BookCastSheet: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var player = BookPlayer.shared
    @ObservedObject private var tsettings = TranslateSettings.shared
    @State private var voices: [PiperVoice] = []
    @State private var plan: CastAI.Plan? = nil
    @State private var askAI = false
    @State private var aiRunning = false
    @State private var alertText: String? = nil
    @State private var renaming: CastCharacter? = nil
    @State private var newName = ""
    @State private var showAll = false
    @State private var scan: CastAI.ScanPlan? = nil
    @State private var askScan = false
    @State private var scanTok = 0
    @State private var storyText = ""
    @State private var storyPlan: CastAI.StoryPlan? = nil
    @State private var askStory = false
    @State private var drafting = false

    private var chapter: Int { player.book?.chapterIndex(of: player.current) ?? 0 }
    private var range: Range<Int> { player.book?.chapterRange(chapter) ?? 0..<0 }

    var body: some View {
        NavigationStack {
            Form {
                if let c = player.cast {
                    content(c)
                } else {
                    Section {
                        HStack(spacing: 10) {
                            ProgressView()
                            Text("Đang tìm lời thoại và người nói trong sách… (chỉ làm một lần cho mỗi sách)")
                                .foregroundColor(Theme.muted)
                        }
                    }
                }
            }
            .navigationTitle(chapterTitle).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Xong") { dismiss() } } }
            .onAppear {
                voices = PiperVoiceStore.list()
                scanTok = player.scanPlan()?.tokens ?? 0
                storyText = player.cast?.story ?? ""
            }
            .onDisappear { player.setStory(storyText) }
            .alert("Nhờ AI soạn mô tả truyện", isPresented: $askStory) {
                Button("Gửi") { draftStory() }
                Button("Hủy", role: .cancel) {}
            } message: {
                Text("Gửi tên sách, mục lục, đầu sách và vài đoạn giữa sách tới \(tsettings.provider.title), model \(tsettings.model), bằng khóa API của bạn. Ước tính khoảng \((storyPlan?.tokens ?? 0).formatted()) token." + (storyText.isEmpty ? "" : " Mô tả AI soạn sẽ thay chữ đang có trong ô."))
            }
            .alert("Nhờ AI xác định người nói", isPresented: $askAI) {
                Button("Gửi") { runAI() }
                Button("Hủy", role: .cancel) {}
            } message: {
                Text(aiMessage)
            }
            .alert("Nhờ AI đọc cả sách", isPresented: $askScan) {
                Button("Gửi") { runScan() }
                Button("Hủy", role: .cancel) {}
            } message: {
                Text(scanMessage)
            }
            .alert("Nhân vật", isPresented: Binding(get: { alertText != nil }, set: { if !$0 { alertText = nil } })) {
                Button("Đóng", role: .cancel) {}
            } message: { Text(alertText ?? "") }
            .alert("Đổi tên nhân vật", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
                TextField("Tên", text: $newName)
                Button("Lưu") {
                    if let r = renaming {
                        let n = newName.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !n.isEmpty { player.editCast { c in if let k = c.characters.firstIndex(where: { $0.id == r.id }) { c.characters[k].name = String(n.prefix(40)) } } }
                    }
                    renaming = nil
                }
                Button("Hủy", role: .cancel) { renaming = nil }
            }
        }
    }

    private var chapterTitle: String {
        guard let b = player.book, b.chapters.indices.contains(chapter) else { return "Nhân vật" }
        return "Nhân vật · " + b.chapters[chapter].title
    }

    @ViewBuilder
    private func content(_ c: BookCast) -> some View {
        let list = c.cast(in: range)
        Section {
            Toggle("Đọc lời thoại bằng giọng nhân vật", isOn: Binding(
                get: { c.enabled }, set: { v in player.editCast { $0.enabled = v } }))
            if c.enabled {
                Toggle("Chỉ dùng 2 giọng: một nam, một nữ", isOn: Binding(
                    get: { c.onlyTwo }, set: { v in player.editCast { $0.twoVoices = v } }))
                Toggle("Tô màu lời thoại khi đọc", isOn: $player.colorTalk)
            }
        } footer: {
            Text((c.onlyTwo
                 ? "Máy tự đoán mỗi lời thoại là nam hay nữ. Thoại nam đọc bằng giọng nam, thoại nữ bằng giọng nữ ở dưới, cho cả sách. Đoán sai thì sửa Nam/Nữ của nhân vật, hoặc nhấn giữ câu thoại trong sách. Thoại chưa rõ nam hay nữ đọc bằng giọng dẫn chuyện."
                 : "Lời dẫn chuyện vẫn đọc bằng giọng của sách. Giọng chọn cho một nhân vật giữ cho cả sách.")
                + " Tô màu: thoại nam màu xanh, thoại nữ màu hồng; nhấn giữ câu để sửa người nói.")
        }

        Section {
            TextEditor(text: $storyText)
                .frame(minHeight: 120)
                .overlay(alignment: .topLeading) {
                    if storyText.isEmpty {
                        Text("Ví dụ: Truyện kể ngôi thứ nhất, \"tôi\" là Minh (nam, 17 tuổi). Lan (nữ) là bạn cùng lớp, gọi Minh là \"cậu\". Mẹ Minh hay gọi Minh là \"con\"…")
                            .foregroundColor(Theme.muted).padding(.top, 8).padding(.leading, 5).allowsHitTesting(false)
                    }
                }
            Button {
                storyPlan = player.storyPlan()
                if storyPlan != nil { askStory = true }
            } label: {
                HStack {
                    if drafting { ProgressView() }
                    Label(drafting ? "AI đang đọc sách…" : "Nhờ AI soạn mô tả", systemImage: "sparkles")
                }
            }
            .disabled(drafting)
            if !storyText.isEmpty {
                Button("Lưu mô tả") { player.setStory(storyText) }
                    .disabled(storyText == (c.story ?? ""))
            }
        } header: { Text("Mô tả truyện cho AI") } footer: {
            Text("Viết tên truyện, bối cảnh, nhân vật (nam hay nữ, quan hệ, cách gọi khác, cách xưng hô). Mô tả gửi kèm mỗi lần nhờ AI xác định người nói hoặc đọc cả sách, giúp AI nhận ra đúng người. Nhờ AI soạn thì bạn đọc, sửa rồi bấm Lưu mô tả. Tối đa \(BookCast.maxStory) ký tự.")
        }

        Section {
            if let p = player.castScan {
                HStack(spacing: 10) {
                    ProgressView()
                    Text("AI đang đọc cả sách để lập danh sách nhân vật… \(p.done)/\(p.total)")
                }
            } else if c.scanned == true {
                Label("AI đã đọc cả sách: \(c.characters.filter { $0.fromScan == true }.count) nhân vật dùng chung cho mọi chương.",
                      systemImage: "books.vertical.fill")
                    .foregroundColor(Theme.primary)
            }
            Button {
                player.setStory(storyText)
                scan = player.scanPlan()
                if let p = scan, !p.batches.isEmpty { askScan = true } else { alertText = "Sách này không thấy lời thoại nào." }
            } label: {
                Label(c.scanned == true ? "Cho AI đọc lại cả sách" : "Nhờ AI đọc cả sách trước", systemImage: "books.vertical")
            }
            .disabled(player.castScan != nil)
        } header: { Text("Danh sách nhân vật cả sách") } footer: {
            Text("AI đọc một lần các đoạn có lời thoại của cả sách, tìm mọi nhân vật, nam hay nữ, và các cách gọi khác của cùng một người (\"Lan\", \"cô Lan\", \"con bé\"). Sau đó mỗi lần AI xác định người nói của một chương, nó dựa vào danh sách chung này nên tên và giọng thống nhất từ đầu đến cuối. \(scanTokens)")
        }

        Section {
            if player.castAIBusy.contains(chapter) || aiRunning {
                HStack(spacing: 10) { ProgressView(); Text("AI đang xác định người nói cho chương này…") }
            } else if c.aiChapters.contains(chapter) {
                Label("AI đã xác định người nói cho chương này.", systemImage: "checkmark.circle.fill")
                    .foregroundColor(Theme.primary)
            } else if list.talk > 0 {
                Text("\(list.talk) lời thoại trong chương này đang theo máy đoán, có thể sai.").foregroundColor(Theme.muted)
            }
            if list.talk > 0 {
                Button {
                    player.setStory(storyText)
                    plan = player.aiPlan(chapter: chapter)
                    if let p = plan, p.lines > 0 { askAI = true } else { alertText = "Chương này không có lời thoại nào cần gửi." }
                } label: {
                    Label(c.aiChapters.contains(chapter) ? "Hỏi lại AI cho chương này" : "Nhờ AI xác định cả chương này",
                          systemImage: "sparkles")
                }
                .disabled(aiRunning || player.castAIBusy.contains(chapter))
            }
            Toggle("Tự nhờ AI cho mỗi chương", isOn: $player.castAIAuto)
            if let e = player.castAIError {
                Text(e).font(.footnote).foregroundColor(.red)
            }
        } header: { Text("AI xác định người nói") } footer: {
            Text(aiFooter(c))
        }

        if c.onlyTwo { defaults(c) }

        Section {
            if player.analyzing {
                HStack(spacing: 10) { ProgressView(); Text("Đang phân tích…").foregroundColor(Theme.muted) }
            }
            if list.new.isEmpty && list.seen.isEmpty {
                Text(list.talk == 0 ? "Chương này không thấy lời thoại." : "Chưa rõ tên người nói trong chương này.")
                    .foregroundColor(Theme.muted)
            }
            ForEach(list.new) { ch in row(ch, isNew: true, c) }
            ForEach(list.seen) { ch in row(ch, isNew: false, c) }
        } header: {
            Text("Nhân vật trong chương (\(list.talk) lời thoại)")
        } footer: {
            Text("Nhân vật mới xuất hiện ở chương này đứng đầu. Nhấn giữ một câu thoại trong sách để chọn lại người nói.")
        }

        if !c.onlyTwo { defaults(c) }

        Section {
            Button { player.reanalyze(chapter: chapter) } label: {
                Label("Máy đoán lại chương này", systemImage: "arrow.clockwise")
            }
            .disabled(player.analyzing)
        } footer: {
            Text("Máy đoán không cần mạng nhưng hay sai. Đoán lại giữ giọng đã chọn và những câu bạn đã tự chọn người nói.")
        }

        if c.characters.count > list.new.count + list.seen.count {
            Section {
                DisclosureGroup("Mọi nhân vật trong sách (\(c.characters.count))", isExpanded: $showAll) {
                    ForEach(c.characters.sorted { $0.lines > $1.lines }) { ch in row(ch, isNew: false, c) }
                }
            }
        }
    }

    @ViewBuilder
    private func defaults(_ c: BookCast) -> some View {
        Section {
            defaultRow("Nhân vật nam", c.maleVoice, sample: "Tôi đã nói với cô rồi, ngày mai chúng ta sẽ đi sớm.") { v in
                player.editCast { $0.maleVoice = v }
            }
            defaultRow("Nhân vật nữ", c.femaleVoice, sample: "Anh đừng lo, em sẽ tự lo được mà.") { v in
                player.editCast { $0.femaleVoice = v }
            }
            if Set(voices.map(\.name)).count < 2 {
                Text("Máy mới có một giọng Piper nên vai nam đang đọc bằng chính giọng đó, hạ thấp xuống. Nhập thêm một giọng nam ở bước 3 để nghe tự nhiên hơn.")
                    .font(.footnote).foregroundColor(Theme.muted)
            }
        } header: { Text(c.onlyTwo ? "Giọng cho cả sách" : "Giọng mặc định") } footer: {
            Text(c.onlyTwo ? "Mọi thoại nam dùng giọng nam, mọi thoại nữ dùng giọng nữ ở đây." : "Nhân vật chưa chọn giọng riêng đọc bằng giọng nam hoặc nữ ở đây. Lời thoại chưa rõ nam hay nữ đọc bằng giọng dẫn chuyện.")
        }
    }

    private func aiFooter(_ c: BookCast) -> String {
        let t = player.aiPlan(chapter: chapter)?.tokens ?? 0
        var out = "AI đọc cả chương rồi chọn người nói cho từng lời thoại, dùng \(tsettings.provider.title) (model \(tsettings.model)) và khóa API ở bước 2."
        if t > 0 { out += " Chương này khoảng \(t.formatted()) token." }
        out += " Kết quả lưu theo sách, không gửi lại. Bật tự nhờ AI thì app hỏi AI cho chương đang nghe và chương sau; không có mạng hoặc chưa có khóa thì dùng cách máy đoán."
        if !CastAI.hasKey { out += " Hiện chưa có khóa API cho \(tsettings.provider.title)." }
        return out
    }

    private var scanTokens: String {
        scanTok > 0 ? "Sách này khoảng \(scanTok.formatted()) token." : ""
    }

    private var scanMessage: String {
        guard let p = scan else { return "" }
        return "Gửi các đoạn có lời thoại của cả sách (\(p.batches.count) phần) tới \(tsettings.provider.title), model \(tsettings.model), bằng khóa API của bạn. Ước tính khoảng \(p.tokens.formatted()) token. Nhân vật và giọng bạn đã chọn được giữ nguyên."
    }

    private func draftStory() {
        guard let p = storyPlan else { return }
        drafting = true
        Task {
            do {
                storyText = try await CastAI.draftStory(p)
                player.setStory(storyText)
            } catch let f as ProviderFailure {
                alertText = f.message
            } catch {
                alertText = error.localizedDescription
            }
            drafting = false
        }
    }

    private func runScan() {
        player.setStory(storyText)
        scan = player.scanPlan()
        guard let p = scan else { return }
        Task {
            do {
                try await player.runScan(p)
                let n = player.cast?.characters.filter { $0.fromScan == true }.count ?? 0
                alertText = "AI tìm thấy \(n) nhân vật. Nhờ AI xác định người nói cho từng chương để áp dụng."
            } catch let f as ProviderFailure {
                alertText = f.message
            } catch {
                alertText = error.localizedDescription
            }
        }
    }

    private var aiMessage: String {
        guard let p = plan else { return "" }
        return "Gửi cả chương với \(p.lines) lời thoại tới \(tsettings.provider.title), model \(tsettings.model), bằng khóa API của bạn. Ước tính khoảng \(p.tokens.formatted()) token."
    }

    private func runAI() {
        player.setStory(storyText)
        if let p = plan { plan = player.aiPlan(chapter: p.chapter) }
        guard let p = plan else { return }
        aiRunning = true
        Task {
            do {
                let n = try await player.runAI(p)
                alertText = "AI đã xác định \(n) lời thoại."
            } catch let f as ProviderFailure {
                alertText = f.message
            } catch {
                alertText = error.localizedDescription
            }
            aiRunning = false
        }
    }

    private func row(_ ch: CastCharacter, isNew: Bool, _ c: BookCast) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text(ch.name).font(.system(size: 16, weight: .semibold)).lineLimit(1)
                if isNew {
                    Text("Mới").font(.system(size: 11, weight: .bold)).foregroundColor(Theme.selectedTabText)
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Capsule().fill(Theme.selectedTab))
                }
                Spacer()
                Text("\(ch.lines) câu").font(.footnote).foregroundColor(Theme.muted)
                Button {
                    let line = c.firstLine(of: ch.id, in: range) ?? c.firstLine(of: ch.id, in: 0..<player.sentences.count)
                    player.sampleVoice(c.voice(for: CastSegment(text: "", talk: true, who: ch.id)),
                                       text: line ?? "Xin chào, tôi là \(ch.name).")
                } label: { Image(systemName: "play.circle.fill").font(.system(size: 24)) }
                .buttonStyle(.borderless)
                .accessibilityLabel("Nghe thử giọng \(ch.name)")
            }
            if let a = ch.aliases, !a.isEmpty {
                Text("Còn gọi: " + a.prefix(6).joined(separator: ", "))
                    .font(.footnote).foregroundColor(Theme.muted).lineLimit(2)
            }
            HStack(spacing: 8) {
                Picker("Giới tính", selection: Binding(get: { ch.gender }, set: { g in
                    player.editCast { c in
                        if let k = c.characters.firstIndex(where: { $0.id == ch.id }) {
                            c.characters[k].gender = g
                            c.characters[k].genderSet = true
                        }
                    }
                })) {
                    ForEach(CastGender.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 200)
                Spacer()
                if c.onlyTwo {
                    Text(ch.gender == .male ? "Giọng nam chung" : ch.gender == .female ? "Giọng nữ chung" : "Giọng dẫn chuyện")
                        .font(.footnote).foregroundColor(Theme.muted)
                } else {
                voiceMenu(current: ch.voice, inherit: true) { v in
                    player.editCast { c in
                        if let k = c.characters.firstIndex(where: { $0.id == ch.id }) { c.characters[k].voice = v }
                    }
                }
                }
            }
            if !c.onlyTwo, let v = ch.voice {
                pitchStepper(v) { nv in
                    player.editCast { c in
                        if let k = c.characters.firstIndex(where: { $0.id == ch.id }) { c.characters[k].voice = nv }
                    }
                }
            }
        }
        .padding(.vertical, 2)
        .contextMenu {
            Button { newName = ch.name; renaming = ch } label: { Label("Đổi tên", systemImage: "pencil") }
            Menu {
                ForEach(c.characters.filter { $0.id != ch.id }.sorted { $0.name < $1.name }) { other in
                    Button(other.name) { merge(ch.id, into: other.id) }
                }
            } label: { Label("Gộp vào nhân vật khác", systemImage: "arrow.triangle.merge") }
        }
    }

    private func merge(_ from: String, into to: String) {
        player.editCast { c in
            for (i, segs) in c.segments {
                var s = segs
                var changed = false
                for k in s.indices where s[k].who == from { s[k].who = to; changed = true }
                if changed { c.segments[i] = s }
            }
            c.characters.removeAll { $0.id == from }
        }
    }

    private func defaultRow(_ title: String, _ v: CastVoice, sample: String, set: @escaping (CastVoice) -> Void) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title).font(.system(size: 16, weight: .semibold))
                Spacer()
                Button { player.sampleVoice(v, text: sample) } label: {
                    Image(systemName: "play.circle.fill").font(.system(size: 24))
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Nghe thử giọng \(title.lowercased())")
            }
            HStack {
                Spacer()
                voiceMenu(current: v, inherit: false) { nv in set(nv ?? .narrator) }
            }
            pitchStepper(v, set: set)
        }
        .padding(.vertical, 2)
    }

    private func pitchStepper(_ v: CastVoice, set: @escaping (CastVoice) -> Void) -> some View {
        Stepper(value: Binding(get: { v.pitch }, set: { p in var nv = v; nv.pitch = p; set(nv) }), in: -8...6) {
            Text(v.pitch == 0 ? "Độ cao: giữ nguyên" : v.pitch > 0 ? "Độ cao: cao hơn \(v.pitch)" : "Độ cao: trầm hơn \(-v.pitch)")
                .font(.footnote).foregroundColor(Theme.muted)
        }
    }

    /// Menu chọn giọng. inherit: có mục "Theo giọng mặc định" (bỏ giọng riêng).
    private func voiceMenu(current: CastVoice?, inherit: Bool, set: @escaping (CastVoice?) -> Void) -> some View {
        Menu {
            if inherit {
                Button("Theo giọng mặc định nam/nữ") { set(nil) }
            }
            Button("Giọng dẫn chuyện") { set(.narrator) }
            ForEach(CastVoiceOption.all(voices), id: \.self) { o in
                Button(o.title) { set(CastVoice(voice: o.voice, speaker: o.speaker, pitch: 0)) }
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "waveform")
                Text(current == nil && inherit ? "Giọng mặc định" : CastVoiceOption.describe(current, voices)).lineLimit(1)
                Image(systemName: "chevron.up.chevron.down").font(.system(size: 11))
            }
            .font(.footnote)
        }
    }
}

/// Menu "Ai nói câu này?" khi nhấn giữ một câu thoại trong sách.
struct CastSpeakerMenu: View {
    @ObservedObject private var player = BookPlayer.shared
    let sentence: Int

    var body: some View {
        if let c = player.cast, player.isTalk(sentence), let b = player.book {
            let k = b.chapterIndex(of: sentence)
            let list = c.cast(in: b.chapterRange(k))
            let current = c.segments[sentence]?.first { $0.talk }
            Section("Ai nói câu này?") {
                ForEach(list.new + list.seen) { ch in
                    Button {
                        player.assignSpeaker(sentence: sentence, who: ch.id, gender: nil)
                    } label: {
                        if current?.who == ch.id { Label(ch.name, systemImage: "checkmark") } else { Text(ch.name) }
                    }
                }
                Button("Nam chưa rõ tên") { player.assignSpeaker(sentence: sentence, who: nil, gender: .male) }
                Button("Nữ chưa rõ tên") { player.assignSpeaker(sentence: sentence, who: nil, gender: .female) }
                Button("Người dẫn chuyện") { player.assignSpeaker(sentence: sentence, who: nil, gender: nil) }
            }
            Menu {
                ForEach(list.new + list.seen) { ch in
                    Button(ch.name) { player.assignSpeakerFrom(sentence: sentence, who: ch.id, gender: nil) }
                }
                Button("Nam chưa rõ tên") { player.assignSpeakerFrom(sentence: sentence, who: nil, gender: .male) }
                Button("Nữ chưa rõ tên") { player.assignSpeakerFrom(sentence: sentence, who: nil, gender: .female) }
                Button("Người dẫn chuyện") { player.assignSpeakerFrom(sentence: sentence, who: nil, gender: nil) }
            } label: {
                Label(current?.who != nil
                      ? "Đổi cả các câu sau của \(c.character(current?.who)?.name ?? "người này")"
                      : "Đổi cả các câu sau giống câu này (trong chương)",
                      systemImage: "arrow.down.to.line")
            }
        }
    }
}
