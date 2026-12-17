// Mục 8. Tiếng Pháp: chia Leçon theo hai quyển giáo trình, Taxi 1! (gói a1 của french-a1) và Taxi 2!
// (gói a2 soạn riêng trong thư mục Taxi2). Trang danh sách Leçon của trang học vẫn là của french-a1;
// đoạn mã dưới đây chỉ chèn hai tiêu đề "Taxi 1!", "Taxi 2!" và xếp thẻ Leçon vào đúng quyển.
import Foundation

enum TaxiBooks {
    /// Ghi rõ quyển sau mỗi "Leçon N" (người dùng: "phân loại rõ lecon nào của taxi nào"):
    /// "Leçon 5: …" thành "Leçon 5 (Taxi 1!): …", "Leçon 13 đến 16" thành "Leçon 13 đến 16 (Taxi 2!)".
    /// Chỗ đã ghi "(Taxi …" thì để nguyên. Số đứng ngay sau chữ Leçon nên app vẫn lấy đúng số bài.
    private static let core = #"(Leçons? (?>\d+(?:\s*(?:đến|à|và|–|-|,)\s*\d+)*))"#
    /// "(Leçon 7)" thành "(Leçon 7, Taxi 2!)" cho khỏi hai lớp ngoặc.
    private static let innerRegex = try! NSRegularExpression(pattern: #"\("# + core + #"\)"#)
    private static let leconRegex = try! NSRegularExpression(pattern: core + #"(?!\s*(?:\(|,\s*)Taxi)"#)

    static func mark(_ text: String, book: Int) -> String {
        guard text.contains("Leçon") else { return text }
        let a = innerRegex.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text),
                                                    withTemplate: "($1, Taxi \(book)!)")
        return leconRegex.stringByReplacingMatches(in: a, range: NSRange(a.startIndex..., in: a),
                                                   withTemplate: "$1 (Taxi \(book)!)")
    }

    /// Tệp nội dung của trang học: content/a1 là Taxi 1!, content/a2 là Taxi 2!.
    static func markContent(_ data: Data, path rel: String) -> Data {
        let book = rel.hasPrefix("content/a1/") ? 1 : rel.hasPrefix("content/a2/") ? 2 : 0
        guard book > 0, rel.hasSuffix(".json"), let s = String(data: data, encoding: .utf8) else { return data }
        return Data(mark(s, book: book).utf8)
    }

    static let webScript = #"""
    (function () {
      if (window.__entBooks) return; window.__entBooks = true;
      var css = document.createElement('style');
      css.textContent = '.ent-book{grid-column:1/-1;display:flex;align-items:baseline;gap:10px;margin:14px 0 2px;}' +
        '.ent-book:first-child{margin-top:4px;}' +
        '.ent-book{scroll-margin-top:calc(70px + env(safe-area-inset-top, 0px));}' +
        '.ent-book b{font-size:1.35rem;font-weight:900;letter-spacing:.2px;color:inherit;}' +
        '.ent-book span{color:inherit;opacity:.6;font-size:.92rem;}';
      (document.head || document.documentElement).appendChild(css);
      var busy = false, doneTok = null, curTok = null;
      function head(name, n, key) {
        var d = document.createElement('div');
        d.className = 'ent-book'; d.setAttribute('data-book', key);
        var b = document.createElement('b'); b.textContent = name;
        var s = document.createElement('span'); s.textContent = n + ' Leçon';
        d.appendChild(b); d.appendChild(s);
        return d;
      }
      // Nút "Xem hết" của Taxi 1!/Taxi 2! ở trang đầu đặt window.__entJump = '1' hoặc '2':
      // khi danh sách Leçon đã có tiêu đề quyển đó thì cuộn tới đúng tiêu đề.
      function jump() {
        var k = window.__entJump; if (!k) return;
        if (!/^#\/lessons\/?$/.test(location.hash)) return;
        var e = document.querySelector('.ent-book[data-book="' + k + '"]');
        if (!e) return;
        window.__entJump = null; doneTok = curTok;
        var go = function () { e.scrollIntoView({ block: 'start' }); };
        go(); setTimeout(go, 120); setTimeout(go, 400);
      }
      window.__entDoJump = function (k, tok) {
        if (tok && tok === doneTok) return;
        curTok = tok || null; window.__entJump = k; fix(); jump();
      };
      function fix() {
        var g = document.querySelector('[data-testid="lesson-list"]');
        if (!g) return;
        var tiles = Array.prototype.filter.call(g.children, function (c) { return c.matches && c.matches('a.tile'); });
        if (!tiles.length) return;
        var two = tiles.filter(function (t) { return /\/a2\./.test(t.getAttribute('href') || ''); });
        var one = tiles.filter(function (t) { return two.indexOf(t) < 0; });
        var want = [];
        if (one.length) want.push(head('Taxi 1!', one.length, '1'));
        want = want.concat(one);
        if (two.length) want.push(head('Taxi 2!', two.length, '2'));
        want = want.concat(two);
        var cur = Array.prototype.slice.call(g.children);
        var same = cur.length === want.length && cur.every(function (c, i) {
          var w = want[i];
          return c === w || (c.className === 'ent-book' && w.className === 'ent-book' &&
            c.getAttribute('data-book') === w.getAttribute('data-book') && c.textContent === w.textContent);
        });
        if (same) { jump(); return; }
        busy = true;
        g.replaceChildren.apply(g, want);
        setTimeout(function () { busy = false; }, 0);
        jump();
      }
      new MutationObserver(function () { if (!busy) fix(); })
        .observe(document.documentElement, { childList: true, subtree: true });
      window.addEventListener('hashchange', function () { setTimeout(fix, 30); });
      fix();
    })();
    """#
}
