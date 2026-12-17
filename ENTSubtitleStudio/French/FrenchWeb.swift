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

    override init() {
        root = Bundle.main.url(forResource: "FrenchA1", withExtension: nil)?.standardizedFileURL
        super.init()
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
        let file = root.appendingPathComponent(String(path.drop(while: { $0 == "/" }))).standardizedFileURL
        // Chỉ cho đọc tệp nằm trong thư mục FrenchA1.
        guard file.path.hasPrefix(root.path + "/"),
              let data = try? Data(contentsOf: file, options: .mappedIfSafe) else {
            respond(task, url: url, status: 404, type: "text/plain", body: Data("Không có tệp".utf8))
            return
        }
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

    func reload() {
        webView.load(URLRequest(url: FrenchSchemeHandler.home))
    }

    /// Chạy một đoạn JS trong trang học và trả kết quả (dùng cho tự kiểm tra).
    func evaluate(_ js: String) async -> Any? {
        await withCheckedContinuation { cont in
            webView.evaluateJavaScript(js) { result, error in
                cont.resume(returning: error.map { "LỖI: \($0.localizedDescription)" } ?? result)
            }
        }
    }

    private func installScripts() {
        let uc = webView.configuration.userContentController
        uc.removeAllUserScripts()
        uc.addUserScript(WKUserScript(source: Self.shim(installed: FrenchSpeech.shared.installed),
                                      injectionTime: .atDocumentStart, forMainFrameOnly: true))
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
                bridge.postMessage({ cmd: 'speak', text: String(u.text || ''), rate: Number(u.rate) || 1 });
                return;
              }
              bridge.postMessage({ cmd: 'stop' });
              if (!real || !RealU) return;
              var r = new RealU(u.text);
              r.lang = u.lang || 'fr-FR';
              if (u.voice && !isPiper(u.voice)) r.voice = u.voice;
              r.rate = u.rate; r.pitch = u.pitch; r.volume = u.volume;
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
          window.addEventListener('hashchange', function () { bridge.postMessage({ cmd: 'stop' }); });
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
    @ObservedObject private var speech = FrenchSpeech.shared
    @State private var bannerLater = false

    private var showBanner: Bool {
        guard speech.supported else { return false }
        return speech.downloading || speech.errorText != nil || (!speech.installed && !bannerLater)
    }

    var body: some View {
        VStack(spacing: 0) {
            if showBanner {
                banner
                    .padding(.horizontal, 12)
                    .padding(.bottom, 8)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
            FrenchWebContainer()
                .ignoresSafeArea(.container, edges: .bottom)
        }
        .animation(.easeInOut(duration: 0.25), value: showBanner)
        .onAppear { speech.refresh() }
    }

    private var banner: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "waveform")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundColor(Color(hex: 0x254A9E))
                    .frame(width: 26)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Giọng Piper tiếng Pháp").font(.system(size: 15, weight: .semibold))
                    if speech.downloading {
                        Text("Đang tải giọng Siwis… \(Int(speech.progress * 100))%. Giữ app mở đến khi xong.")
                            .font(.system(size: 13.5)).foregroundColor(Theme.muted)
                        ProgressView(value: speech.progress).tint(Color(hex: 0x254A9E))
                    } else if let err = speech.errorText {
                        Text(err).font(.system(size: 13.5)).foregroundColor(.red)
                    } else {
                        Text("Nút Nghe đang dùng giọng của máy. Tải giọng Siwis (khoảng \(speech.catalog.sizeMB) MB, một lần) để nghe bằng Piper, không cần mạng.")
                            .font(.system(size: 13.5)).foregroundColor(Theme.muted)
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
                    }
                    .buttonStyle(.bordered)
                    Button(speech.errorText == nil ? "Tải giọng" : "Thử lại") { speech.download() }
                        .buttonStyle(.borderedProminent)
                        .tint(Color(hex: 0x254A9E))
                }
                .font(.system(size: 14.5, weight: .medium))
            }
        }
        .padding(14)
        .glass(RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
}
