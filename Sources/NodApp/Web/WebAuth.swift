import AuthenticationServices
import SafariServices
import UIKit

/// Where a link leaves the Nod page: OAuth starts go to ASWebAuthenticationSession, everything else to Safari.
@MainActor
final class WebAuth: NSObject, ASWebAuthenticationPresentationContextProviding {
    private var session: ASWebAuthenticationSession?

    static func isOAuthStart(_ url: URL) -> Bool {
        let host = url.host?.lowercased() ?? ""
        if ["accounts.google.com", "login.microsoftonline.com", "login.live.com", "appleid.apple.com"].contains(host) { return true }
        if host == "github.com", url.path.hasPrefix("/login/oauth") { return true }
        return url.path.lowercased().contains("/oauth")
    }

    /// Never called with a Nod URL, so the Nod token and cookie stay out of third-party pages.
    func open(_ url: URL, onFinish: @escaping @MainActor () -> Void) {
        guard ["http", "https"].contains(url.scheme?.lowercased() ?? "") else {
            UIApplication.shared.open(url)
            return
        }
        if Self.isOAuthStart(url) {
            // No callback scheme: the server's callback page loads in the sheet and the user closes it; then the page reloads.
            let session = ASWebAuthenticationSession(url: url, callbackURLScheme: nil) { _, _ in
                Task { @MainActor in onFinish() }
            }
            session.presentationContextProvider = self
            self.session = session
            session.start()
        } else {
            Self.top()?.present(SFSafariViewController(url: url), animated: true)
        }
    }

    nonisolated func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        MainActor.assumeIsolated { Self.window() ?? ASPresentationAnchor() }
    }

    private static func window() -> UIWindow? {
        UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows).first(where: \.isKeyWindow)
    }

    private static func top() -> UIViewController? {
        var vc = window()?.rootViewController
        while let next = vc?.presentedViewController { vc = next }
        return vc
    }
}
