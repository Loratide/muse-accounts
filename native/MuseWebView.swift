import Foundation
import SwiftUI
import WebKit

/// Owns one WKWebView (+ its data store) per account.
///
/// Session isolation on iOS 15/16 (no per-identifier persistent stores):
///  - Each account gets its own NON-PERSISTENT WKWebsiteDataStore, kept
///    alive in memory while the app runs.
///  - Session cookies are persisted in the Keychain (AccountStore) and
///    re-injected into the store before the webview loads muse.ai.
///  - A WKHTTPCookieStoreObserver harvests cookie changes back into the
///    Keychain, so rotations survive app restarts.
///  - Only one account's webview is visible at a time; switching accounts
///    swaps the webview, it never logs anything out.
///
/// On iOS 17+ the same code uses a persistent WKWebsiteDataStore named by
/// the account's UUID (the official profiles API); the Keychain copy is
/// kept as a backup either way.
///
/// Honest limit: a non-persistent store loses localStorage / IndexedDB on
/// app restart. muse.ai auth is cookie-based (hatch_sess etc.), so the
/// re-injected cookies restore the session; page-local state starts fresh.
final class MuseWebViewStore: ObservableObject {

    static let shared = MuseWebViewStore()

    private struct Entry {
        var store: WKWebsiteDataStore
        var webView: WKWebView
        var watcher: CookieWatcher
        var delegate: MuseNavigationDelegate
        var prepared: Bool
    }

    private var entries: [UUID: Entry] = [:]

    private init() {}

    /// Returns the account's webview, creating + preparing it on first use.
    /// `onLoginStateChange` is called when the webview lands on a login
    /// page (session expired).
    func webView(for account: Account,
                 onLoginStateChange: @escaping (UUID, LoginState) -> Void,
                 completion: @escaping (WKWebView) -> Void) {
        if let entry = entries[account.id], entry.prepared {
            completion(entry.webView)
            return
        }
        if let entry = entries[account.id] {
            // Created but not prepared yet (injection in flight) — wait.
            prepare(entry: entry, account: account) {
                completion(entry.webView)
            }
            return
        }
        let store: WKWebsiteDataStore
        if #available(iOS 17, *) {
            store = WKWebsiteDataStore(forIdentifier: account.id)
        } else {
            store = WKWebsiteDataStore.nonPersistent()
        }
        let config = WKWebViewConfiguration()
        config.websiteDataStore = store
        config.defaultWebpagePreferences.allowsContentJavaScript = true
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.allowsBackForwardNavigationGestures = true
        let watcher = CookieWatcher(accountID: account.id)
        store.httpCookieStore.add(watcher)
        let delegate = MuseNavigationDelegate(
            accountID: account.id, onLoginStateChange: onLoginStateChange)
        webView.navigationDelegate = delegate
        webView.uiDelegate = delegate
        // Entry holds the delegate strongly: WKWebView keeps delegates
        // weakly, and dropping the entry releases everything.
        let entry = Entry(store: store, webView: webView, watcher: watcher,
                          delegate: delegate, prepared: false)
        entries[account.id] = entry
        prepare(entry: entry, account: account) {
            completion(entry.webView)
        }
    }

    /// Injects the stored cookies, then loads muse.ai.
    private func prepare(entry: Entry, account: Account,
                         completion: @escaping () -> Void) {
        let stored = AccountStore.shared.cookies(for: account.id)
        let group = DispatchGroup()
        for item in stored {
            guard let cookie = item.toHTTPCookie() else { continue }
            group.enter()
            entry.store.httpCookieStore.setCookie(cookie) { group.leave() }
        }
        group.notify(queue: .main) {
            var updated = entry
            updated.prepared = true
            self.entries[account.id] = updated
            if entry.webView.url == nil {
                entry.webView.load(URLRequest(url: URL(string: "https://muse.ai/")!))
            }
            completion()
        }
    }

    /// Drops an account's webview (used on account removal / logout).
    func dropWebView(for accountID: UUID) {
        entries.removeValue(forKey: accountID)
    }

    /// Reloads the account's page (used by the refresh button).
    func reload(accountID: UUID) {
        entries[accountID]?.webView.reload()
    }
}

/// Watches a store's cookie jar and persists changes to the Keychain
/// (debounced, so the 600s rotation does not write on every event).
private final class CookieWatcher: NSObject, WKHTTPCookieStoreObserver {
    private let accountID: UUID
    private var pendingWork: DispatchWorkItem?

    init(accountID: UUID) {
        self.accountID = accountID
    }

    func cookiesDidChange(in cookieStore: WKHTTPCookieStore) {
        pendingWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self = self else { return }
            cookieStore.getAllCookies { cookies in
                let stored = cookies
                    .filter { cookie in
                        let d = cookie.domain.lowercased()
                        return d.contains("muse.ai") || d.contains("meta.com")
                    }
                    .map { StoredCookie(cookie: $0) }
                if !stored.isEmpty {
                    AccountStore.shared.saveCookies(stored, for: self.accountID)
                }
            }
        }
        pendingWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 2, execute: work)
    }
}

/// Navigation + UI delegate: keeps popups in the same webview and reports
/// when the session has expired (redirect to a Meta login page).
private final class MuseNavigationDelegate: NSObject, WKNavigationDelegate, WKUIDelegate {
    private let accountID: UUID
    private let onLoginStateChange: (UUID, LoginState) -> Void

    init(accountID: UUID, onLoginStateChange: @escaping (UUID, LoginState) -> Void) {
        self.accountID = accountID
        self.onLoginStateChange = onLoginStateChange
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard let url = webView.url else { return }
        if isLoginURL(url) {
            onLoginStateChange(accountID, .loggedOut)
        }
    }

    func webView(_ webView: WKWebView,
                 decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        decisionHandler(.allow)
    }

    // Links with target=_blank: open in the same webview.
    func webView(_ webView: WKWebView,
                 createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction,
                 windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let url = navigationAction.request.url {
            webView.load(URLRequest(url: url))
        }
        return nil
    }

    private func isLoginURL(_ url: URL) -> Bool {
        let host = url.host?.lowercased() ?? ""
        let path = url.path.lowercased()
        if host.contains("facebook.com") && path.contains("login") { return true }
        if host.contains("auth.meta.com") && path.contains("login") { return true }
        if host == "muse.ai" && (path.contains("login") || path.contains("auth")) { return true }
        return false
    }
}

// MARK: - SwiftUI wrapper

/// A UIView that hosts a prepared WKWebView as a subview, filling its bounds.
/// The webview itself is owned by MuseWebViewStore, so switching away and
/// back keeps the session alive. ChatView resolves the prepared webview
/// first and only mounts this container afterwards.
struct PreparedWebViewContainer: UIViewRepresentable {
    var webView: WKWebView

    func makeUIView(context: Context) -> UIView {
        let container = UIView()
        container.backgroundColor = .systemBackground
        return container
    }

    func updateUIView(_ container: UIView, context: Context) {
        if container.subviews.contains(where: { $0 === webView }) { return }
        webView.removeFromSuperview()
        webView.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(webView)
        NSLayoutConstraint.activate([
            webView.topAnchor.constraint(equalTo: container.topAnchor),
            webView.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            webView.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            webView.trailingAnchor.constraint(equalTo: container.trailingAnchor),
        ])
    }
}
