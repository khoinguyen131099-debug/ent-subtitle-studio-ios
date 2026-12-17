import SwiftUI

/// Mục 8 có hai giao diện: tối kiểu Netflix (mặc định) và sáng. Người dùng: "Bổ sung nút chuyển giao diện
/// và thêm giao diện sáng (light) cho cả tab 8. tiếng pháp". Chọn ở nút mặt trời/mặt trăng, app nhớ lựa chọn.
@MainActor
final class FrenchLook: ObservableObject {
    static let shared = FrenchLook()
    @Published var light: Bool {
        didSet {
            UserDefaults.standard.set(light, forKey: "french.light")
            FrenchWeb.shared.applyLook(light: light)
        }
    }
    private init() {
        var v = UserDefaults.standard.bool(forKey: "french.light")
        #if DEBUG
        // Máy ảo chụp thử giao diện sáng: -frlight (không lưu lại).
        let a = ProcessInfo.processInfo.arguments
        if a.contains("-frlight") { v = true } else if a.contains("-frdark") { v = false }
        #endif
        light = v
    }
    func toggle() { withAnimation(.easeInOut(duration: 0.25)) { light.toggle() } }
}

/// Màu các trang gốc của mục 8 theo giao diện đang chọn. Ảnh bìa, thẻ màu giữ chữ trắng ở cả hai giao diện.
@MainActor
enum FP {
    static var light: Bool { FrenchLook.shared.light }
    static var bg: Color { light ? Color(hex: 0xF3F3F5) : .black }
    static var fg: Color { light ? Color(white: 0.07) : .white }
    static var fg2: Color { light ? Color(white: 0.2) : Color(white: 0.9) }
    static var secondary: Color { light ? Color(white: 0.42) : NetflixStyle.secondary }
    static var panel: Color { light ? .white : Color(white: 0.11) }
    static var line: Color { light ? Color.black.opacity(0.1) : Color.white.opacity(0.1) }
    /// Chữ trên nền màu fg (nút chính: nền trắng chữ đen ở giao diện tối, ngược lại ở giao diện sáng).
    static var onFg: Color { light ? .white : .black }
    static var shadow: Color { light ? Color.black.opacity(0.18) : .black }
    static var scheme: ColorScheme { light ? .light : .dark }
}

/// Nút chuyển giao diện sáng, tối của mục 8.
struct FrenchLookButton: View {
    @ObservedObject private var look = FrenchLook.shared
    var body: some View {
        Button { look.toggle() } label: {
            Image(systemName: look.light ? "moon.fill" : "sun.max.fill").font(.system(size: 18, weight: .semibold))
                .frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(look.light ? "Chuyển giao diện tối" : "Chuyển giao diện sáng")
    }
}

/// Giao diện tối kiểu Netflix cho mọi trang học trong mục 8 (Leçon, Học, Ngữ pháp, Động từ, Cài đặt…).
/// Chèn vào trang khi mở, không sửa tệp gốc của french-a1 trong FrenchA1/.
enum FrenchTheme {
    /// Chạy rất sớm: nền đen ngay từ đầu để không lóe trắng khi mở trang.
    /// Giao diện sáng thì không chèn gì: trang dùng giao diện sáng gốc của french-a1.
    static func early(light: Bool) -> String {
        """
        window.__entLight = \(light ? "true" : "false");
        (function(){var s=document.createElement('style');s.id='ent-nf-early';
        s.textContent='html,body{background:#000!important;color:#fff}';if(window.__entLight)s.media='not all';
        document.documentElement.appendChild(s);})();
        """
    }

    /// Chạy khi trang đã dựng xong: thêm bảng màu tối vào cuối <head> để đè lên app.css.
    static var late: String {
        let json = (try? JSONSerialization.data(withJSONObject: [css], options: [])).flatMap { String(data: $0, encoding: .utf8) } ?? "[\"\"]"
        return """
        (function(){if(document.getElementById('ent-nf'))return;var s=document.createElement('style');s.id='ent-nf';
        s.textContent=\(json)[0];(document.head||document.documentElement).appendChild(s);
        var m=document.querySelector('meta[name=theme-color]');var old=m?m.getAttribute('content'):null;
        window.__entTheme=function(light){window.__entLight=!!light;
          ['ent-nf','ent-nf-early'].forEach(function(id){var e=document.getElementById(id);if(e)e.media=light?'not all':'all';});
          if(m)m.setAttribute('content',light?(old||'#ffffff'):'#000000');};
        window.__entTheme(window.__entLight);})();
        """
    }

    static let css = #"""
    :root {
      --bg: #000; --card: #181818; --fg: #fff; --muted: #b3b3b3; --line: #2b2b2b;
      --accent: #e50914; --accent-soft: rgba(229, 9, 20, .18); --accent-fg: #fff;
      --red: #ff4d57; --good: #46d369; --warn: #ffb020; --radius: 10px;
      color-scheme: dark;
    }
    html, body { background: #000 !important; color: var(--fg); }
    body { font-family: -apple-system, "SF Pro Display", "Helvetica Neue", sans-serif; }
    ::selection { background: rgba(229, 9, 20, .45); }

    /* Tiêu đề lớn, đậm như Netflix */
    h1 { font-size: 2rem; font-weight: 800; letter-spacing: -.02em; color: #fff; }
    h2 { font-size: 1.15rem; font-weight: 800; color: #fff; }
    .muted { color: var(--muted); }
    a { color: #fff; }
    .content > a:not(.btn):not(.tile):first-child {
      display: inline-flex; align-items: center; gap: 6px; width: fit-content; text-decoration: none;
      font-weight: 700; font-size: .92rem; color: #e5e5e5; padding: 6px 14px; border-radius: 999px;
      background: rgba(255, 255, 255, .1); border: 1px solid rgba(255, 255, 255, .14);
    }

    /* Thẻ: nền xám than, viền mảnh */
    .card, .vitem {
      background: linear-gradient(180deg, #1d1d1d, #141414); border: 1px solid #262626;
      box-shadow: 0 6px 18px rgba(0, 0, 0, .45);
    }
    .card h2 { letter-spacing: .01em; }

    /* Trang tổng quan một Leçon: thẻ giới thiệu thành băng lớn nền đỏ thẫm */
    .content > a[href="#/lessons"] ~ section.card:first-of-type {
      position: relative; overflow: hidden; border: 0; padding: 22px 18px;
      background: radial-gradient(120% 90% at 100% 0%, rgba(229, 9, 20, .55), transparent 60%),
                  linear-gradient(160deg, #5a0a10 0%, #2a0508 45%, #111 100%);
    }
    .content > a[href="#/lessons"] ~ section.card:first-of-type h2 {
      font-size: .78rem; text-transform: uppercase; letter-spacing: .14em; color: #ff6b73; margin-top: 10px;
    }
    .content > a[href="#/lessons"] + h1 { font-size: 2.3rem; line-height: 1.1; }

    /* Ô bấm (tile) thành áp phích màu, mỗi ô một màu như hàng phim */
    .tile {
      position: relative; overflow: hidden; min-height: 112px; border: 0; border-radius: 10px;
      background: linear-gradient(150deg, #8e1420, #3b0a10 70%, #1a1a1a); color: #fff;
      box-shadow: 0 8px 20px rgba(0, 0, 0, .5); transition: transform .15s ease;
      justify-content: flex-end; padding: 14px 16px;
    }
    .tile:active { transform: scale(.97); }
    .tile:hover { border-color: transparent; }
    .tile strong { font-size: 1.08rem; font-weight: 800; line-height: 1.25; text-shadow: 0 1px 6px rgba(0, 0, 0, .5); }
    .tile .muted { color: rgba(255, 255, 255, .78); }
    .tile::after {
      content: ""; position: absolute; inset: 0; pointer-events: none;
      background: linear-gradient(180deg, rgba(255, 255, 255, .08), transparent 40%, rgba(0, 0, 0, .35));
    }
    .grid > .tile:nth-child(7n+2) { background: linear-gradient(150deg, #0f6b63, #083a36 70%, #141414); }
    .grid > .tile:nth-child(7n+3) { background: linear-gradient(150deg, #5b2a9c, #2b1452 70%, #141414); }
    .grid > .tile:nth-child(7n+4) { background: linear-gradient(150deg, #b0521a, #55260b 70%, #141414); }
    .grid > .tile:nth-child(7n+5) { background: linear-gradient(150deg, #1f4fae, #0e2656 70%, #141414); }
    .grid > .tile:nth-child(7n+6) { background: linear-gradient(150deg, #9c1d5a, #4a0d2b 70%, #141414); }
    .grid > .tile:nth-child(7n+7) { background: linear-gradient(150deg, #2c7a2c, #143c14 70%, #141414); }
    a.tile[href^="#/lessons/"] { min-height: 150px; }
    a.tile[href^="#/lessons/"] strong { font-size: 1.2rem; }

    /* Nút: chính là nút trắng chữ đen (như nút Phát), phụ là xám trong suốt */
    button, .btn {
      color: #fff; background: rgba(109, 109, 110, .55); border: 0; border-radius: 6px; font-weight: 700;
    }
    button:active, .btn:active { filter: brightness(.85); }
    button.primary, .btn.primary { background: #fff; color: #000; border: 0; }
    button.danger { color: #ff6b73; }
    button:focus-visible, .btn:focus-visible, a:focus-visible { outline: 3px solid #fff; }
    .chip { background: transparent; border: 1px solid rgba(255, 255, 255, .45); color: #e5e5e5; }
    .chip.on { background: #fff; border-color: #fff; color: #000; }
    .steps-toggle { background: #1f1f1f; color: #fff; border: 1px solid #333; }
    .audio-btn[data-state="playing"] { background: var(--accent); color: #fff; }
    .audio-btn[data-state="paused"] { border: 1px solid var(--accent); color: #fff; }

    /* Ô nhập */
    input, select, textarea, .answer-input {
      background: #1c1c1c !important; color: #fff !important; border-color: #3a3a3a !important;
    }
    input::placeholder, textarea::placeholder { color: #8c8c8c; }
    .answer-input:focus-visible { border-color: #fff !important; }

    /* Thanh tab: viên thuốc tối, tab đang chọn nền đỏ */
    .nav {
      background: rgba(18, 18, 18, .82); border-color: rgba(255, 255, 255, .1);
      -webkit-backdrop-filter: blur(18px) saturate(1.4); backdrop-filter: blur(18px) saturate(1.4);
      box-shadow: 0 10px 30px rgba(0, 0, 0, .6);
    }
    .nav a { color: #b3b3b3; }
    .nav a[aria-current="page"] { color: #fff; }
    .nav-ind { background: #e50914; box-shadow: 0 4px 14px rgba(229, 9, 20, .45); }
    @media (min-width: 820px) {
      .nav { background: #0b0b0b; border-right: 1px solid #1f1f1f; -webkit-backdrop-filter: none; backdrop-filter: none; box-shadow: none; }
      .nav a[aria-current="page"] { background: rgba(229, 9, 20, .2); box-shadow: inset 3px 0 0 #e50914; }
    }

    /* Nút tìm kiếm, khung tìm */
    .search-btn { background: rgba(24, 24, 24, .85); border-color: #333; color: #fff; }
    .search-btn:hover, .search-btn:focus-visible { border-color: #fff; }
    .search-panel { background: #141414; border-color: #333; box-shadow: 0 12px 40px rgba(0, 0, 0, .7); }
    .sel-search { background: #e50914; border-color: #e50914; }

    /* Thông báo, nhãn */
    .notice { background: rgba(229, 9, 20, .12); border-color: rgba(229, 9, 20, .35); color: #f2f2f2; }
    .notice.warn { background: #2b2110; border-color: #6b4e12; color: #ffd58a; }
    .notice.bad { background: #2b1012; border-color: #7a1d24; color: #ff9aa1; }
    .notice.good { background: #0f2618; border-color: #1f6b3d; color: #8ce0a9; }
    .badge { border-color: #444; }
    .lesson-tag { background: rgba(255, 255, 255, .12); color: #fff; }
    .lesson-say { border-left-color: #e50914; background: rgba(229, 9, 20, .1); }
    .lesson-who { color: #ff6b73; }
    .lesson-bar { background: #3a3a3a; height: 4px; }
    .lesson-bar span { background: #e50914; }
    .lesson-done { color: #46d369; }
    .diff-bad { background: #4a1418; color: #ff8a90; }
    .rc-red{color:#ff8a80}.rc-blue{color:#8ab4ff}.rc-green{color:#7bdc9a}.rc-orange{color:#ffb86b}.rc-purple{color:#d7a8ff}.rc-gray{color:#a1a8b3}
    mark, .search-mark { background: #6b5d00; color: #fff; }
    .hit { background: #4d4300; box-shadow: 0 0 0 3px #4d4300; }
    .vitem-focus { border-color: #e50914; box-shadow: 0 0 0 3px rgba(229, 9, 20, .3); }

    /* Bảng */
    table { border-color: #333; }
    th, td { border-color: #333 !important; }
    th { background: #1f1f1f; color: #fff; }

    /* Trợ lý AI và menu bật lên */
    .ai-sheet { --gm-bg: #141414; --gm-tx: #f1f1f1; --gm-tx2: #a0a0a0; --gm-pill: #262626; --gm-user: #2a2a2a;
      --gm-hv: rgba(255, 255, 255, .08); --gm-ac: #e50914; --gm-ln: rgba(255, 255, 255, .2);
      --gm-blue: #1d2a3a; --gm-blue-ink: #d6efff; --gm-sh: none; }
    .pop-menu, .pop-menu.gm { --pm-bg: #1c1c1c; --pm-tx: #f1f1f1; --pm-tx2: #a0a0a0;
      --pm-hv: rgba(255, 255, 255, .08); --pm-ac: #e50914; --pm-ln: #333; }
    .ai-warn { background: #2b2110; border-color: #6b4e12; color: #ffd58a; }
    """#
}
