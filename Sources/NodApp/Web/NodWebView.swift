import NodKit
import SentrySwift
import SwiftUI
import WebKit

/// Hides Nod's own navigation (the tab bar replaces it): `.sidebar` also holds the mobile top bar; `.desktop-toolbar` is desktop only.
private let hideChromeCSS = """
.sidebar, .desktop-toolbar, .mobile-top-bar { display: none !important; }
.app-shell { flex-direction: column !important; }
"""

/// Nod's bundle calls AbortSignal.any (Safari 17.4) and URL.parse (Safari 18) unguarded; older iOS needs them filled in.
private func polyfillJS(origin: String) -> String {
    let encoder = JSONEncoder()
    encoder.outputFormatting = .withoutEscapingSlashes
    let literal = (try? encoder.encode(origin)).flatMap { String(data: $0, encoding: .utf8) } ?? "\"\""
    return """
    (function () {
      if (location.origin !== \(literal)) return;
      if (!AbortSignal.any) {
        AbortSignal.any = function (iterable) {
          var inputs = Array.from(iterable);
          var c = new AbortController();
          for (var i = 0; i < inputs.length; i++) {
            if (inputs[i].aborted) { c.abort(inputs[i].reason); return c.signal; }
          }
          var onAbort = function () {
            for (var j = 0; j < inputs.length; j++) {
              if (inputs[j].aborted) { c.abort(inputs[j].reason); break; }
            }
            inputs.forEach(function (s) { s.removeEventListener('abort', onAbort); });
          };
          inputs.forEach(function (s) { s.addEventListener('abort', onAbort); });
          return c.signal;
        };
      }
      if (!URL.parse) {
        URL.parse = function (url, base) { try { return new URL(url, base); } catch (e) { return null; } };
      }
    })();
    """
}

/// Embedded Nod page. The access cookie (HttpOnly) is fetched with the token and put into the persistent WKWebView store.
struct NodWebView: UIViewRepresentable {
    let config: ServerConfig
    let path: String

    func makeCoordinator() -> Coordinator { Coordinator(config: config, path: path) }

    func makeUIView(context: Context) -> WKWebView {
        let content = WKUserContentController()
        var origin = "\(config.baseURL.scheme ?? "https")://\(config.baseURL.host ?? "")"
        if let port = config.baseURL.port { origin += ":\(port)" }
        content.addUserScript(WKUserScript(source: polyfillJS(origin: origin), injectionTime: .atDocumentStart, forMainFrameOnly: false))
        let js = "var s=document.createElement('style');s.textContent=`\(hideChromeCSS)`;document.documentElement.appendChild(s);"
        content.addUserScript(WKUserScript(source: js, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        if path != "/vault" {
            let guardJS = "(function(){var bad=function(u){try{var p=new URL(u,location.href);return p.origin===location.origin&&(p.pathname==='/vault'||p.pathname.indexOf('/vault/')===0)}catch(e){return false}};['pushState','replaceState'].forEach(function(k){var o=history[k];history[k]=function(s,t,u){if(u!=null&&bad(u))return;return o.apply(this,arguments)}})})();"
            content.addUserScript(WKUserScript(source: guardJS, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        }
        let web = WKWebViewConfiguration()
        web.userContentController = content
        web.websiteDataStore = .default()
        let view = WKWebView(frame: .zero, configuration: web)
        view.navigationDelegate = context.coordinator
        view.uiDelegate = context.coordinator
        let refresh = UIRefreshControl()
        refresh.addTarget(context.coordinator, action: #selector(Coordinator.reload), for: .valueChanged)
        view.scrollView.refreshControl = refresh
        context.coordinator.webView = view
        context.coordinator.start()
        return view
    }

    func updateUIView(_ view: WKWebView, context: Context) {}

    static func dismantleUIView(_ view: WKWebView, coordinator: Coordinator) { coordinator.teardown() }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate {
        let config: ServerConfig
        let path: String
        weak var webView: WKWebView?
        private let auth = WebAuth()
        private var isVault: Bool { path == "/vault" }
        /// No redirects: the token is in the body and must only go to the configured server.
        private static let transport = URLSessionTransport()

        init(config: ServerConfig, path: String) {
            self.config = config
            self.path = path
        }

        private static func escape(_ s: String) -> String {
            [("&", "&amp;"), ("<", "&lt;"), (">", "&gt;"), ("\"", "&quot;"), ("'", "&#39;")]
                .reduce(s) { $0.replacingOccurrences(of: $1.0, with: $1.1) }
        }

        private var transaction: Span?
        private var pageSpan: Span?
        private var generation = 0
        private var currentNavigation: WKNavigation?

        private func finishTrace(_ status: SentrySpanStatus) {
            CrashReporter.finish(pageSpan, status)
            CrashReporter.finish(transaction, status)
            pageSpan = nil
            transaction = nil
            currentNavigation = nil
        }

        private func beginTrace() -> Span? {
            finishTrace(.cancelled)
            generation += 1
            let trace = CrashReporter.begin("web.load", operation: "ui.load")
            trace?.setTag(value: path, key: "page")
            transaction = trace
            return trace
        }

        private func track(_ navigation: WKNavigation?) {
            currentNavigation = navigation
            if navigation == nil { finishTrace(.internalError) }
        }

        func teardown() {
            generation += 1
            finishTrace(.cancelled)
        }

        func start() {
            let trace = beginTrace()
            let mine = generation
            Task {
                do {
                    try await CrashReporter.child(trace, "POST /api/access", operation: "http.client") { try await storeAccessCookie() }
                    guard mine == generation else { return }
                    pageSpan = trace?.startChild(operation: "browser", description: "page.load")
                    track(webView?.load(URLRequest(url: config.baseURL.appendingPathComponent(path))))
                } catch {
                    guard mine == generation else { return }
                    finishTrace(.internalError)
                    let text = AppModel.describe(error)
                    webView?.loadHTMLString("<meta name=viewport content='width=device-width'><body style='font:17px -apple-system;padding:24px;color:gray'>\(Self.escape(text))", baseURL: nil)
                }
            }
        }

        private func storeAccessCookie() async throws {
            let request = try NodClient(config: config).accessRequest()
            let http: HTTPURLResponse
            do { (_, http) = try await Self.transport.send(request) } catch { throw NodError.unreachable(error.localizedDescription) }
            guard let url = http.url, isNod(url) else { throw NodError.unreachable("Antwort ungültig") }
            guard (200..<300).contains(http.statusCode) else { throw http.statusCode == 401 ? NodError.unauthorized : NodError.http(status: http.statusCode, reason: "Zugang abgelehnt") }
            let fields = http.allHeaderFields.reduce(into: [String: String]()) { if let k = $1.key as? String, let v = $1.value as? String { $0[k] = v } }
            let store = WKWebsiteDataStore.default().httpCookieStore
            for cookie in HTTPCookie.cookies(withResponseHeaderFields: fields, for: url) { await store.setCookie(cookie) }
        }

        @objc func reload() {
            if let url = webView?.url, url.scheme != "data", url.absoluteString != "about:blank" {
                let trace = beginTrace()
                pageSpan = trace?.startChild(operation: "browser", description: "page.load")
                track(webView?.reload())
            } else { start() }
        }

        private func isNod(_ url: URL) -> Bool {
            guard let base = config.baseURL.host else { return false }
            return url.scheme?.lowercased() == config.baseURL.scheme?.lowercased()
                && url.host?.lowercased() == base.lowercased() && url.port == config.baseURL.port
        }

        private func isVaultPath(_ url: URL) -> Bool { url.path == "/vault" || url.path.hasPrefix("/vault/") }

        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
            guard let url = action.request.url else { return .allow }
            let scheme = url.scheme?.lowercased() ?? ""
            if isNod(url) {
                // The Face ID gate lives in VaultGate; other pages (and their frames) must not reach the vault around it.
                return isVaultPath(url) && !isVault ? .cancel : .allow
            }
            if ["about", "blob", "data"].contains(scheme) { return .allow }
            // Foreign frames (embeds) stay in place over https only; our scripts are main-frame only.
            guard action.targetFrame?.isMainFrame ?? true else { return scheme == "https" ? .allow : .cancel }
            if ["mailto", "tel"].contains(scheme) {
                if action.navigationType == .linkActivated { Task { await UIApplication.shared.open(url) } }
                return .cancel
            }
            auth.open(url) { [weak self] in self?.reload() }
            return .cancel
        }

        // target=_blank / window.open
        func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                     for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
            guard let url = action.request.url else { return nil }
            if isNod(url) {
                if !isVaultPath(url) || isVault { webView.load(action.request) }
            } else {
                auth.open(url) { [weak self] in self?.reload() }
            }
            return nil
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            webView.scrollView.refreshControl?.endRefreshing()
            if navigation === currentNavigation { finishTrace(.ok) }
        }
        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            webView.scrollView.refreshControl?.endRefreshing()
            if navigation === currentNavigation { finishTrace(.internalError) }
        }
        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            webView.scrollView.refreshControl?.endRefreshing()
            if navigation === currentNavigation { finishTrace(.internalError) }
        }
        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { finishTrace(.internalError) }
    }
}

struct NodWebScreen: View {
    @EnvironmentObject private var model: AppModel
    let path: String
    let title: String

    var body: some View {
        Group {
            if let config = model.config {
                NodWebView(config: config, path: path).id(config.baseURL)
            } else {
                PlaceholderText("Nicht verbunden.")
            }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }
}
