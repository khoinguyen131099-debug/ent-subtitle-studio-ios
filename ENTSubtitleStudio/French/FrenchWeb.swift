// Mục 8. Tiếng Pháp: chạy nguyên app học french-a1 (bài Leçon, từ vựng, động từ, ngữ pháp, bài tập,
// sổ lỗi, tìm kiếm, sao lưu) bên trong app, không cần mạng. Các tệp của app học nằm trong thư mục
// FrenchA1 đi kèm app và được phục vụ qua địa chỉ riêng francais://app/ để tiến độ (IndexedDB) giữ
// nguyên giữa các lần mở. Nút "Nghe" của trang học đọc bằng giọng Piper tiếng Pháp khi đã tải giọng.
import SwiftUI
import WebKit
import UniformTypeIdentifiers

// MARK: - Phục vụ tệp của app học

@MainActor
final class FrenchSchemeHandler: NSObject, WKURLSchemeHandler {
    static let scheme = "francais"
    static let home = URL(string: "francais://app/index.html")!

    let root: URL?
    /// Taxi 2! soạn riêng (thư mục Taxi2 đi kèm app): tệp có ở đây thì dùng thay tệp cùng đường dẫn của
    /// FrenchA1. Nhờ vậy content/manifest.json thêm các gói a2 mà không sửa nội dung của french-a1.
    let overlay: URL?

    override init() {
        root = Bundle.main.url(forResource: "FrenchA1", withExtension: nil)?.standardizedFileURL
        overlay = Bundle.main.url(forResource: "Taxi2", withExtension: nil)?.standardizedFileURL
        super.init()
    }

    /// Tệp trong thư mục dir ứng với đường dẫn rel, chỉ khi nằm trong dir và có thật.
    private static func file(_ rel: String, in dir: URL?) -> URL? {
        guard let dir else { return nil }
        let f = dir.appendingPathComponent(rel).standardizedFileURL
        guard f.path.hasPrefix(dir.path + "/"), FileManager.default.fileExists(atPath: f.path) else { return nil }
        return f
    }

    func webView(_ webView: WKWebView, start task: WKURLSchemeTask) {
        guard let url = task.request.url else {
            task.didFailWithError(URLError(.badURL))
            return
        }
        guard let root else {
            respond(task, url: url, status: 404, type: "text/plain", body: Data("Thiếu thư mục FrenchA1".utf8))
            return
        }
        var path = url.path
        if path.isEmpty || path.hasSuffix("/") { path += "index.html" }
        let rel = String(path.drop(while: { $0 == "/" }))
        // Chỉ cho đọc tệp nằm trong thư mục Taxi2 (ưu tiên) hoặc FrenchA1.
        guard let file = Self.file(rel, in: overlay) ?? Self.file(rel, in: root),
              let raw = try? Data(contentsOf: file, options: .mappedIfSafe) else {
            respond(task, url: url, status: 404, type: "text/plain", body: Data("Không có tệp".utf8))
            return
        }
        let data = TaxiBooks.markContent(raw, path: rel)
        let type = Self.mime(file.pathExtension)
        if let range = task.request.value(forHTTPHeaderField: "Range"),
           let r = Self.parseRange(range, size: data.count) {
            let slice = data.subdata(in: r.lowerBound..<(r.upperBound + 1))
            respond(task, url: url, status: 206, type: type, body: slice,
                    extra: ["Content-Range": "bytes \(r.lowerBound)-\(r.upperBound)/\(data.count)"])
        } else {
            respond(task, url: url, status: 200, type: type, body: data)
        }
    }

    func webView(_ webView: WKWebView, stop task: WKURLSchemeTask) {}

    private func respond(_ task: WKURLSchemeTask, url: URL, status: Int, type: String, body: Data, extra: [String: String] = [:]) {
        var headers = [
            "Content-Type": type,
            "Content-Length": String(body.count),
            "Accept-Ranges": "bytes",
            "Cache-Control": "no-cache",
        ]
        for (k, v) in extra { headers[k] = v }
        let resp = HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: headers)!
        task.didReceive(resp)
        task.didReceive(body)
        task.didFinish()
    }

    /// "bytes=a-b", "bytes=a-", "bytes=-n" → khoảng byte (gồm hai đầu); nil nếu không hiểu.
    static func parseRange(_ header: String, size: Int) -> ClosedRange<Int>? {
        let h = header.trimmingCharacters(in: .whitespaces)
        guard size > 0, h.hasPrefix("bytes="), !h.contains(",") else { return nil }
        let parts = h.dropFirst(6).split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 2 else { return nil }
        let a = String(parts[0]), b = String(parts[1])
        var start: Int, end: Int
        if a.isEmpty {
            guard let n = Int(b), n > 0 else { return nil }
            start = max(0, size - n); end = size - 1
        } else {
            guard let s = Int(a) else { return nil }
            start = s
            end = b.isEmpty ? size - 1 : min(Int(b) ?? size - 1, size - 1)
        }
        guard start < size, start <= end else { return nil }
        return start...end
    }

    static func mime(_ ext: String) -> String {
        switch ext.lowercased() {
        case "html", "htm": return "text/html; charset=utf-8"
        case "js", "mjs": return "text/javascript; charset=utf-8"
        case "css": return "text/css; charset=utf-8"
        case "json": return "application/json; charset=utf-8"
        case "webmanifest": return "application/manifest+json"
        case "svg": return "image/svg+xml"
        case "png": return "image/png"
        case "ico": return "image/x-icon"
        case "mp3": return "audio/mpeg"
        case "m4a": return "audio/mp4"
        case "txt", "srt", "md": return "text/plain; charset=utf-8"
        default: return "application/octet-stream"
        }
    }
}

// MARK: - Trình xem trang học

@MainActor
final class FrenchWeb: NSObject, ObservableObject, WKScriptMessageHandler, WKNavigationDelegate, WKUIDelegate, WKDownloadDelegate {
    static let shared = FrenchWeb()

    let webView: WKWebView
    @Published private(set) var loaded = false
    private let handler = FrenchSchemeHandler()
    private var downloads: [ObjectIdentifier: URL] = [:]

    private override init() {
        let cfg = WKWebViewConfiguration()
        cfg.setURLSchemeHandler(handler, forURLScheme: FrenchSchemeHandler.scheme)
        cfg.allowsInlineMediaPlayback = true
        cfg.mediaTypesRequiringUserActionForPlayback = []
        cfg.websiteDataStore = .default()
        cfg.userContentController = WKUserContentController()
        webView = WKWebView(frame: .zero, configuration: cfg)
        super.init()
        cfg.userContentController.add(self, name: "piperFR")
        installScripts()
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = false
        webView.overrideUserInterfaceStyle = FrenchLook.shared.light ? .light : .dark
        webView.isOpaque = false
        webView.backgroundColor = .clear
        webView.scrollView.backgroundColor = .clear
        #if DEBUG
        if #available(iOS 16.4, *) { webView.isInspectable = true }
        #endif
        FrenchSpeech.shared.onInstalledChange = { [weak self] ok in
            guard let self else { return }
            self.installScripts()
            self.webView.evaluateJavaScript("window.__piperFRSet && window.__piperFRSet(\(ok))", completionHandler: nil)
        }
        var start = FrenchSchemeHandler.home
        #if DEBUG
        // Máy ảo chụp thử: mở thẳng một trang, ví dụ -frpage lessons
        let args = ProcessInfo.processInfo.arguments
        if let i = args.firstIndex(of: "-frpage"), i + 1 < args.count,
           let u = URL(string: FrenchSchemeHandler.home.absoluteString + "#/" + args[i + 1]) {
            start = u
        }
        #endif
        webView.load(URLRequest(url: start))
    }

    /// Đổi giao diện sáng, tối: trang đang mở đổi ngay, các trang mở sau cũng theo.
    func applyLook(light: Bool) {
        installScripts()
        webView.overrideUserInterfaceStyle = light ? .light : .dark
        webView.evaluateJavaScript("window.__entTheme && window.__entTheme(\(light)); 0", completionHandler: nil)
    }

    func reload() {
        webView.load(URLRequest(url: FrenchSchemeHandler.home))
    }

    /// Mở một trang của trang học, ví dụ "#/lessons/a1.lesson.10/3".
    func go(_ hash: String) {
        let h = hash.hasPrefix("#") ? hash : "#" + hash
        if loaded {
            let js = "location.hash = " + Self.jsString(h) + "; 0"
            webView.evaluateJavaScript(js, completionHandler: nil)
        } else if let u = URL(string: FrenchSchemeHandler.home.absoluteString + h) {
            webView.load(URLRequest(url: u))
        }
    }

    /// Mở khung tìm kiếm của trang học (nút kính lúp ở đầu trang).
    func openSearch() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
            self?.webView.evaluateJavaScript("(function(){var b=document.querySelector('.search-btn'); if(b) b.click(); return 0})()",
                                             completionHandler: nil)
        }
    }

    static func jsString(_ s: String) -> String {
        guard let d = try? JSONSerialization.data(withJSONObject: [s]), let a = String(data: d, encoding: .utf8) else { return "''" }
        return String(a.dropFirst().dropLast())
    }

    /// Chạy một đoạn JS trong trang học và trả kết quả (dùng cho tự kiểm tra).
    func evaluate(_ js: String) async -> Any? {
        await withCheckedContinuation { cont in
            webView.evaluateJavaScript(js) { result, error in
                cont.resume(returning: error.map { "LỖI: \($0.localizedDescription)" } ?? result)
            }
        }
    }

    func reloadScripts() { installScripts() }

    private func installScripts() {
        let uc = webView.configuration.userContentController
        uc.removeAllUserScripts()
        uc.addUserScript(WKUserScript(source: Self.shim(installed: FrenchSpeech.shared.installed),
                                      injectionTime: .atDocumentStart, forMainFrameOnly: true))
        // Giao diện tối kiểu Netflix cho mọi trang trong mục 8.
        uc.addUserScript(WKUserScript(source: FrenchTheme.early(light: FrenchLook.shared.light), injectionTime: .atDocumentStart, forMainFrameOnly: true))
        uc.addUserScript(WKUserScript(source: FrenchTheme.late, injectionTime: .atDocumentEnd, forMainFrameOnly: true))
        // Nút "Bắt đầu tự luyện" trong trang tổng quan và bước cuối của mỗi Leçon.
        uc.addUserScript(WKUserScript(source: TuLuyen.webScript, injectionTime: .atDocumentEnd, forMainFrameOnly: true))
        // Danh sách Leçon chia theo quyển: Taxi 1! và Taxi 2!.
        uc.addUserScript(WKUserScript(source: TaxiBooks.webScript, injectionTime: .atDocumentEnd, forMainFrameOnly: true))
        // Tốc độ 0,75 cho audio sách và chạm từ để tra (FrenchExtras.swift).
        uc.addUserScript(WKUserScript(source: FrenchExtras.earlyScript, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        uc.addUserScript(WKUserScript(source: FrenchExtras.webScript, injectionTime: .atDocumentEnd, forMainFrameOnly: true))
    }

    /// Thay speechSynthesis của trang: thêm giọng "Piper · Siwis" vào danh sách giọng; chọn giọng này
    /// (hoặc để Tự động) thì app đọc bằng Piper, chọn giọng khác thì đọc bằng giọng của máy như cũ.
    static func shim(installed: Bool) -> String {
        """
        (function () {
          var bridge = window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.piperFR;
          if (!bridge) return;
          var real = window.speechSynthesis || null;
          var RealU = window.SpeechSynthesisUtterance || null;
          var PIPER = { name: 'Piper · Siwis (giọng nữ, chạy trên máy)', lang: 'fr-FR', voiceURI: 'piper:fr_FR-siwis-medium', localService: true, default: false };
          var state = { installed: \(installed ? "true" : "false") };
          var listeners = [];
          function U(text) { this.text = text || ''; this.lang = ''; this.voice = null; this.rate = 1; this.pitch = 1; this.volume = 1; this.onend = null; this.onerror = null; this.onstart = null; }
          U.prototype.addEventListener = function (t, f) { this['on' + t] = f; };
          U.prototype.removeEventListener = function () {};
          window.SpeechSynthesisUtterance = U;
          function isPiper(v) { return !v || v === PIPER || v.voiceURI === PIPER.voiceURI; }
          var shim = {
            getVoices: function () { var v = real ? real.getVoices() : []; return state.installed ? [PIPER].concat(v) : v; },
            speak: function (u) {
              if (state.installed && isPiper(u.voice)) {
                if (real) real.cancel();
                bridge.postMessage({ cmd: 'speak', text: String(u.text || ''), rate: (Number(u.rate) || 1) * (window.__entRate || 1) });
                return;
              }
              bridge.postMessage({ cmd: 'stop' });
              if (!real || !RealU) return;
              var r = new RealU(u.text);
              r.lang = u.lang || 'fr-FR';
              if (u.voice && !isPiper(u.voice)) r.voice = u.voice;
              r.rate = (Number(u.rate) || 1) * (window.__entRate || 1); r.pitch = u.pitch; r.volume = u.volume;
              if (u.onend) r.onend = u.onend;
              if (u.onerror) r.onerror = u.onerror;
              if (u.onstart) r.onstart = u.onstart;
              real.speak(r);
            },
            cancel: function () { bridge.postMessage({ cmd: 'stop' }); if (real) real.cancel(); },
            pause: function () { if (real) real.pause(); },
            resume: function () { if (real) real.resume(); },
            get speaking() { return real ? real.speaking : false; },
            get pending() { return real ? real.pending : false; },
            get paused() { return real ? real.paused : false; },
            addEventListener: function (t, f, o) { listeners.push([t, f]); if (real) real.addEventListener(t, f, o); },
            removeEventListener: function (t, f, o) { listeners = listeners.filter(function (x) { return x[1] !== f; }); if (real) real.removeEventListener(t, f, o); }
          };
          try { Object.defineProperty(window, 'speechSynthesis', { value: shim, configurable: true, writable: true }); } catch (e) { return; }
          window.__piperFRSet = function (ok) {
            state.installed = !!ok;
            listeners.forEach(function (x) { if (x[0] === 'voiceschanged') { try { x[1]({ type: 'voiceschanged' }); } catch (e) {} } });
          };
          window.addEventListener('hashchange', function () { bridge.postMessage({ cmd: 'stop' }); bridge.postMessage({ cmd: 'route', hash: location.hash }); });
        })();
        """
    }

    // MARK: Lời gọi từ trang

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.name == "piperFR", let body = message.body as? [String: Any] else { return }
        switch body["cmd"] as? String {
        case "speak":
            let text = body["text"] as? String ?? ""
            let rate = (body["rate"] as? NSNumber)?.doubleValue ?? 1
            FrenchSpeech.shared.speak(text, rate: rate)
        case "stop":
            FrenchSpeech.shared.stop()
        case "route":
            FrenchNav.shared.routeChanged(body["hash"] as? String ?? "")
        case "lookup":
            let w = body["word"] as? String ?? ""
            let sentence = body["sentence"] as? String ?? ""
            if FrenchData.lookup(w, sentence: sentence) != nil {
                FrenchNav.shared.lookup = LookupItem(word: w, sentence: sentence)
            }
        case "practice":
            if let id = body["lesson"] as? String, TuLuyen.items[id] != nil {
                FrenchSpeech.shared.stop()
                FrenchNav.shared.practice = PracticeTarget(id: id)
            }
        default:
            break
        }
    }

    // MARK: Điều hướng, liên kết ngoài, tệp tải xuống

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        if navigationAction.shouldPerformDownload {
            decisionHandler(.download)
            return
        }
        let scheme = navigationAction.request.url?.scheme?.lowercased() ?? ""
        if ["http", "https", "mailto", "tel"].contains(scheme), let url = navigationAction.request.url {
            // Liên kết ra ngoài (ChatGPT, Gemini…) mở bằng Safari, trang học giữ nguyên.
            UIApplication.shared.open(url)
            decisionHandler(.cancel)
            return
        }
        decisionHandler(.allow)
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationResponse: WKNavigationResponse,
                 decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
        decisionHandler(navigationResponse.canShowMIMEType ? .allow : .download)
    }

    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) {
        download.delegate = self
    }

    func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) {
        download.delegate = self
    }

    func download(_ download: WKDownload, decideDestinationUsing response: URLResponse,
                  suggestedFilename: String, completionHandler: @escaping (URL?) -> Void) {
        let dir = AudioTools.documentsFolder("Tiếng Pháp")
        let name = suggestedFilename.isEmpty ? "french-a1.json" : suggestedFilename
        let dest = dir.appendingPathComponent(name)
        try? FileManager.default.removeItem(at: dest)
        downloads[ObjectIdentifier(download)] = dest
        completionHandler(dest)
    }

    func downloadDidFinish(_ download: WKDownload) {
        guard let url = downloads.removeValue(forKey: ObjectIdentifier(download)) else { return }
        // Tệp đã nằm trong Tệp > ENT Subtitle Studio > Tiếng Pháp; mở bảng chia sẻ để lưu thêm nơi khác.
        let vc = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        Self.present(vc)
    }

    func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
        downloads.removeValue(forKey: ObjectIdentifier(download))
        let a = UIAlertController(title: "Chưa lưu được tệp", message: error.localizedDescription, preferredStyle: .alert)
        a.addAction(UIAlertAction(title: "Đóng", style: .cancel))
        Self.present(a)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        loaded = true
        #if DEBUG
        // Chụp thử trên máy ảo: tạo sẵn tiến độ mẫu để trang đầu có "Học tiếp" và "Đang học dở".
        if ProcessInfo.processInfo.arguments.contains("-frdemo") {
            var demo: [String: [String: [String]]] = [:]
            for (n, k) in [(1, 99), (2, 99), (3, 15), (7, 4), (10, 8)] {
                if let l = FrenchCatalog.lessons.first(where: { $0.number == n }) { demo[l.id] = ["done": Array(l.steps.prefix(k))] }
            }
            if let d = try? JSONSerialization.data(withJSONObject: demo), let json = String(data: d, encoding: .utf8) {
                webView.evaluateJavaScript("localStorage.setItem('french-a1-lessons', \(Self.jsString(json))); 0", completionHandler: nil)
            }
            FrenchNav.shared.lastLesson = "a1.lesson.10"
        }
        #endif
        FrenchNav.shared.refresh()
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        // iOS có thể dừng phần chạy trang khi thiếu bộ nhớ: tải lại, tiến độ vẫn còn trong IndexedDB.
        reload()
    }

    // MARK: Hộp thoại alert, confirm, prompt và cửa sổ mới

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let url = navigationAction.request.url, ["http", "https"].contains(url.scheme?.lowercased() ?? "") {
            UIApplication.shared.open(url)
        }
        return nil
    }

    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping () -> Void) {
        let a = UIAlertController(title: nil, message: message, preferredStyle: .alert)
        a.addAction(UIAlertAction(title: "OK", style: .default) { _ in completionHandler() })
        if !Self.present(a) { completionHandler() }
    }

    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (Bool) -> Void) {
        let a = UIAlertController(title: nil, message: message, preferredStyle: .alert)
        a.addAction(UIAlertAction(title: "Hủy", style: .cancel) { _ in completionHandler(false) })
        a.addAction(UIAlertAction(title: "Đồng ý", style: .default) { _ in completionHandler(true) })
        if !Self.present(a) { completionHandler(false) }
    }

    func webView(_ webView: WKWebView, runJavaScriptTextInputPanelWithPrompt prompt: String, defaultText: String?,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (String?) -> Void) {
        let a = UIAlertController(title: nil, message: prompt, preferredStyle: .alert)
        a.addTextField { $0.text = defaultText }
        a.addAction(UIAlertAction(title: "Hủy", style: .cancel) { _ in completionHandler(nil) })
        a.addAction(UIAlertAction(title: "OK", style: .default) { [weak a] _ in completionHandler(a?.textFields?.first?.text) })
        if !Self.present(a) { completionHandler(nil) }
    }

    @discardableResult
    static func present(_ vc: UIViewController) -> Bool {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let window = scenes.flatMap { $0.windows }.first { $0.isKeyWindow } ?? scenes.first?.windows.first
        guard var top = window?.rootViewController else { return false }
        while let next = top.presentedViewController { top = next }
        if let pop = vc.popoverPresentationController {
            pop.sourceView = top.view
            pop.sourceRect = CGRect(x: top.view.bounds.midX, y: top.view.bounds.midY, width: 1, height: 1)
            pop.permittedArrowDirections = []
        }
        top.present(vc, animated: true)
        return true
    }
}

// MARK: - Khung SwiftUI

struct FrenchWebContainer: UIViewRepresentable {
    func makeUIView(context: Context) -> UIView {
        let box = UIView()
        box.backgroundColor = .clear
        let web = FrenchWeb.shared.webView
        web.removeFromSuperview()
        web.frame = box.bounds
        web.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        box.addSubview(web)
        return box
    }

    func updateUIView(_ uiView: UIView, context: Context) {}
}

struct FrenchView: View {
    @ObservedObject private var nav = FrenchNav.shared
    @ObservedObject private var look = FrenchLook.shared

    var body: some View {
        ZStack {
            // Trang học luôn được giữ (để tiến độ, âm thanh, chỗ đang xem không mất); trang đầu phủ lên trên.
            VStack(spacing: 0) {
                HStack {
                    Button { nav.goHome() } label: {
                        Label("Trang chủ", systemImage: "chevron.left")
                            .font(.system(size: 15, weight: .semibold))
                            .padding(.horizontal, 14).frame(height: 38)
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .glass(Capsule(), interactive: true)
                    Spacer()
                    FrenchWebRateButton()
                    FrenchLookupToggle()
                    FrenchLookButton().glass(Circle(), interactive: true)
                }
                .padding(.horizontal, 12).padding(.bottom, 6)
                FrenchWebContainer()
                    .ignoresSafeArea(.container, edges: .bottom)
            }
            .opacity(nav.onHome ? 0 : 1)
            .allowsHitTesting(!nav.onHome)
            if nav.onHome {
                FrenchHome().transition(.opacity)
            }
        }
        .fullScreenCover(item: $nav.tool, onDismiss: { FrenchSay.stop(); LinePlayer.shared.stop() }) { t in
            FrenchExtras.view(t)
        }
        .sheet(item: Binding(get: { nav.tool == nil && nav.practice == nil ? nav.lookup : nil },
                             set: { nav.lookup = $0 })) { FrenchLookupSheet(item: $0) }
        .background(FP.bg.ignoresSafeArea())
        .environment(\.colorScheme, FP.scheme)
        .foregroundColor(FP.fg)
        .fullScreenCover(item: $nav.practice, onDismiss: { FrenchNav.shared.practiceChanged() }) { t in
            if let l = FrenchCatalog.lessons.first(where: { $0.id == t.id }) {
                FrenchPracticeView(lesson: l)
            }
        }
    }
}
