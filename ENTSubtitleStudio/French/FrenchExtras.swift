// Gắn các phần luyện thêm vào mục 8: hàng "Luyện thêm" trên trang đầu, nút tốc độ 0,75 và
// chạm từ để tra trên trang bài học (chèn lúc chạy, không sửa FrenchA1/).
import SwiftUI

@MainActor
enum FrenchExtras {
    @ViewBuilder static func view(_ t: FrenchToolTarget) -> some View {
        switch t.tool {
        case .cards: FrenchCardsView()
        case .listen: FrenchListenView(mode: .repeatLine)
        case .dictee: FrenchListenView(mode: .dictee)
        case .speak: FrenchListenView(mode: .speak)
        case .verbs: FrenchVerbDrill()
        case .topics: FrenchTopicsView(startTopic: t.topic)
        case .remind: FrenchRemindView()
        }
    }

    static var webRate: Double {
        let r = UserDefaults.standard.double(forKey: "french.web.rate")
        return r == 0 ? 1 : r
    }

    static var webLookup: Bool {
        UserDefaults.standard.object(forKey: "french.web.lookup") as? Bool ?? true
    }

    /// Chạy trước trang: tốc độ phát và bật/tắt tra từ đã chọn.
    static var earlyScript: String {
        "window.__entRate = \(webRate); window.__entLookup = \(webLookup ? "true" : "false");"
    }

    /// Mọi audio trong trang phát theo window.__entRate (giữ cao độ). Chạm vào chữ tiếng Pháp để tra.
    static let webScript = """
    (function () {
      if (window.__entExtras) return; window.__entExtras = true;
      var bridge = window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.piperFR;
      var play = HTMLMediaElement.prototype.play;
      HTMLMediaElement.prototype.play = function () {
        try { this.preservesPitch = true; this.webkitPreservesPitch = true; this.playbackRate = window.__entRate || 1; window.__entLast = this; } catch (e) {}
        return play.apply(this, arguments);
      };
      window.__entSetRate = function (r) {
        window.__entRate = r;
        try { if (window.__entLast) window.__entLast.playbackRate = r; } catch (e) {}
        document.querySelectorAll('audio,video').forEach(function (a) { try { a.playbackRate = r; } catch (e) {} });
      };
      window.__entSetLookup = function (on) { window.__entLookup = !!on; };

      var VI = /[ăạảãằắẳẵặầấẩẫậđẹẻẽềếểễệỉĩịọỏõồốổỗộơờớởỡợụủũưừứửữựỳỷỹỵ]/i;
      var LETTER = /[A-Za-zÀ-ÖØ-öø-ÿœŒæÆ'’\\-]/;
      function interactive(el) {
        for (var n = el, d = 0; n && n !== document.body && d < 8; n = n.parentElement, d++) {
          var tag = n.tagName;
          if (/^(A|BUTTON|INPUT|TEXTAREA|SELECT|LABEL|SUMMARY|OPTION)$/.test(tag)) return true;
          if (n.isContentEditable) return true;
          var role = n.getAttribute && n.getAttribute('role');
          if (role === 'button' || role === 'link' || role === 'tab' || role === 'checkbox') return true;
          if (n.hasAttribute && (n.hasAttribute('onclick') || n.hasAttribute('data-say') || n.hasAttribute('data-audio'))) return true;
          try { if (getComputedStyle(n).cursor === 'pointer') return true; } catch (e) {}
        }
        return false;
      }
      document.addEventListener('click', function (e) {
        if (!window.__entLookup || !bridge) return;
        var sel = window.getSelection && window.getSelection();
        if (sel && !sel.isCollapsed) return;
        if (!e.target || interactive(e.target)) return;
        var r = document.caretRangeFromPoint ? document.caretRangeFromPoint(e.clientX, e.clientY) : null;
        if (!r || !r.startContainer || r.startContainer.nodeType !== 3) return;
        var t = r.startContainer.textContent, i = r.startOffset;
        if (i >= t.length || !LETTER.test(t.charAt(i))) { if (i > 0 && LETTER.test(t.charAt(i - 1))) i--; else return; }
        var a = i, b = i;
        while (a > 0 && LETTER.test(t.charAt(a - 1))) a--;
        while (b < t.length && LETTER.test(t.charAt(b))) b++;
        var word = t.slice(a, b).replace(/^[-'’]+|[-'’]+$/g, '');
        if (word.length < 2 || word.length > 30) return;
        var host = r.startContainer.parentElement;
        var sentence = (host && host.textContent || t).trim();
        if (VI.test(word)) return;
        if (sentence.length > 220) sentence = t.trim().slice(0, 220);
        bridge.postMessage({ cmd: 'lookup', word: word, sentence: sentence });
      }, false);
    })();
    """

    /// Kiểm tra dữ liệu phần Luyện thêm (chạy cùng -frenchtest).
    static func selfTest() -> [String] {
        var out: [String] = []
        let timed = FrenchData.tracks.reduce(0) { $0 + $1.timed }
        let lines = FrenchData.tracks.reduce(0) { $0 + $1.lines.count }
        let audioOK = FrenchData.tracks.allSatisfy { t in t.audios.indices.allSatisfy { FileManager.default.fileExists(atPath: t.audioURL($0)?.path ?? "") } }
        out.append("PHAP luyện thêm: \(FrenchData.words.count) từ, \(FrenchData.verbs.count) động từ, \(FrenchData.tracks.count) đoạn nghe (\(timed)/\(lines) câu có mốc giờ, audio đủ: \(audioOK)), \(FrenchData.topics.count) chủ đề")
        let probes = ["carte", "l'hôtel", "allons", "étais", "Boulangerie", "droite", "xyzt"]
        out.append("PHAP tra từ: " + probes.map { w in
            let h = FrenchData.lookup(w, sentence: w == "droite" ? "Vous allez tout droit et à droite" : "")
            return "\(w)→\(h?.word?.fr ?? h?.verb?.inf ?? "không")"
        }.joined(separator: ", "))
        let d = WordDiff.compare(target: "Je m'appelle Léa, et vous ?", given: "je mapelle lea et")
        out.append("PHAP chấm chép: \(Int(d.score * 100))% " + d.marks.map { "\($0.text):\($0.mark)" }.joined(separator: " "))
        out.append("PHAP thẻ ôn hôm nay: \(FrenchCards.shared.session().count) thẻ; chuỗi ngày \(FrenchStudy.shared.streak)")
        return out
    }

    static func setWebRate(_ r: Double) {
        UserDefaults.standard.set(r, forKey: "french.web.rate")
        FrenchWeb.shared.reloadScripts()
        Task { _ = await FrenchWeb.shared.evaluate("window.__entSetRate && window.__entSetRate(\(r)); 0") }
    }

    static func setWebLookup(_ on: Bool) {
        UserDefaults.standard.set(on, forKey: "french.web.lookup")
        FrenchWeb.shared.reloadScripts()
        Task { _ = await FrenchWeb.shared.evaluate("window.__entSetLookup && window.__entSetLookup(\(on)); 0") }
    }
}

/// Nút 1× / 0,75× trên thanh trên của trang bài học.
struct FrenchWebRateButton: View {
    @State private var rate = FrenchExtras.webRate
    @ObservedObject private var look = FrenchLook.shared
    var body: some View {
        Button {
            rate = rate < 1 ? 1 : 0.75
            FrenchExtras.setWebRate(rate)
        } label: {
            Text(rate < 1 ? "0,75×" : "1×")
                .font(.system(size: 14, weight: .heavy))
                .foregroundColor(rate < 1 ? NetflixStyle.red : FP.fg)
                .frame(minWidth: 44, minHeight: 38)
                .padding(.horizontal, 4)
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .glass(Capsule(), interactive: true)
        .accessibilityLabel(rate < 1 ? "Tốc độ audio 0,75. Bấm để về tốc độ thường" : "Tốc độ audio thường. Bấm để chậm lại 0,75")
    }
}

/// Bật/tắt chạm từ để tra trên trang bài học.
struct FrenchLookupToggle: View {
    @State private var on = FrenchExtras.webLookup
    @ObservedObject private var look = FrenchLook.shared
    var body: some View {
        Button {
            on.toggle()
            FrenchExtras.setWebLookup(on)
        } label: {
            Image(systemName: on ? "character.book.closed.fill" : "character.book.closed")
                .font(.system(size: 16, weight: .semibold))
                .foregroundColor(on ? NetflixStyle.red : FP.fg)
                .frame(width: 44, height: 38)
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .glass(Capsule(), interactive: true)
        .accessibilityLabel(on ? "Đang bật chạm từ để tra. Bấm để tắt" : "Bật chạm từ để tra")
    }
}

// MARK: - Hàng "Luyện thêm" trên trang đầu

struct FrenchExtrasRow: View {
    let wide: Bool
    @ObservedObject private var nav = FrenchNav.shared
    @ObservedObject private var cards = FrenchCards.shared
    @ObservedObject private var study = FrenchStudy.shared
    @ObservedObject private var look = FrenchLook.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("Luyện thêm").font(.system(size: 19, weight: .bold))
                Spacer()
                Button { nav.tool = FrenchToolTarget(tool: .remind) } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "flame.fill").foregroundColor(study.streak > 0 ? Color(hex: 0xE8590C) : FP.secondary)
                        Text(study.streak > 0 ? "\(study.streak) ngày liền" : "Bắt đầu chuỗi ngày")
                            .font(.system(size: 13, weight: .bold))
                    }
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .background(Capsule().fill(FP.panel))
                    .overlay(Capsule().strokeBorder(FP.line, lineWidth: 1))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Chuỗi ngày học và nhắc học")
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: wide ? 240 : 150), spacing: 10)], spacing: 10) {
                tile(.cards, "Thẻ ôn từ vựng", cards.dueCount > 0 ? "\(cards.dueCount) thẻ đến hạn" : "Từ mới hôm nay", "rectangle.on.rectangle.angled", 0)
                tile(.listen, "Nghe lặp từng câu", "Audio sách, tốc độ 0,75", "repeat", 5)
                tile(.dictee, "Nghe chép", "Chấm từng từ", "pencil.line", 2)
                tile(.speak, "Luyện nói", "Chỉ ra từ đọc sai", "mic.fill", 6)
                tile(.verbs, "Chia động từ nhanh", "\(FrenchData.verbs.count) động từ, 5 thì", "textformat.abc", 3)
                tile(.topics, "Học theo chủ đề", "\(FrenchData.topics.count) chủ đề", "square.grid.2x2.fill", 7)
                tile(.remind, "Nhắc học", study.dailyOn || study.classOn ? "Đang bật" : "Mỗi ngày, trước buổi học", "bell.fill", 4)
            }
        }
        .padding(.horizontal, 16)
        .onAppear { if study.dailyOn || study.classOn { study.reschedule() } }
    }

    private func tile(_ t: FrenchTool, _ title: String, _ sub: String, _ icon: String, _ c: Int) -> some View {
        Button {
            FrenchSpeech.shared.stop()
            nav.tool = FrenchToolTarget(tool: t)
        } label: {
            HStack(spacing: 12) {
                Image(systemName: icon).font(.system(size: 16, weight: .semibold)).foregroundColor(.white)
                    .frame(width: 36, height: 36)
                    .background(RoundedRectangle(cornerRadius: 9).fill(Color(hex: FrenchStyle.pairs[c % FrenchStyle.pairs.count].0)))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.system(size: 15, weight: .bold)).lineLimit(2).minimumScaleFactor(0.85).fixedSize(horizontal: false, vertical: true)
                    Text(sub).font(.system(size: 12, weight: .medium)).foregroundColor(FP.secondary).lineLimit(1).minimumScaleFactor(0.8)
                }
                Spacer(minLength: 0)
            }
            .frame(maxHeight: .infinity, alignment: .leading)
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 10).fill(FP.panel))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(FP.line, lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
