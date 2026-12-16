import Foundation

// MARK: - Account

/// One Muse (Meta) account managed by the app.
/// The Meta password is NEVER stored. Only the session cookies are persisted
/// (in the iOS Keychain, via AccountStore), so the account stays logged in.
struct Account: Identifiable, Codable, Equatable {
    var id: UUID
    /// Display name shown on the card (defaults to the email prefix).
    var name: String
    /// Meta account email, e.g. 343823865@qq.com
    var email: String
    /// Proxy for this account, e.g. "socks5://user:pass@1.2.3.4:1080".
    /// Empty means "use system network". v1: applied to the native login
    /// requests only (WKWebView has no public per-store proxy API before iOS 17).
    var proxy: String
    /// IANA timezone id, e.g. "Asia/Shanghai". Empty means "follow system".
    /// v1: stored per account; page injection is a later step.
    var timezone: String
    var createdAt: Date
    /// Last time the stored cookies were verified against muse.ai.
    var lastVerifiedAt: Date?
    /// Login state, derived from the last verification / webview observation.
    var loginState: LoginState

    init(id: UUID = UUID(), name: String, email: String, proxy: String = "",
         timezone: String = "", createdAt: Date = Date(),
         lastVerifiedAt: Date? = nil, loginState: LoginState = .unknown) {
        self.id = id
        self.name = name
        self.email = email
        self.proxy = proxy
        self.timezone = timezone
        self.createdAt = createdAt
        self.lastVerifiedAt = lastVerifiedAt
        self.loginState = loginState
    }
}

enum LoginState: String, Codable {
    /// Never verified, or cookies were just imported and not yet checked.
    case unknown
    /// POST /api/auth/check returned ok=true.
    case loggedIn
    /// The webview was redirected to a login page, or /api/auth/check failed.
    case loggedOut
    /// The last login attempt hit a Meta checkpoint / "verify it's you" page.
    case needsVerification
}

// MARK: - Stored cookie

/// A persisted session cookie. Stored in the Keychain, one blob per account.
struct StoredCookie: Codable, Equatable {
    var name: String
    var value: String
    var domain: String
    var path: String
    var expiresDate: Date?
    var isSecure: Bool
    var isHTTPOnly: Bool

    init(cookie: HTTPCookie) {
        self.name = cookie.name
        self.value = cookie.value
        self.domain = cookie.domain
        self.path = cookie.path
        self.expiresDate = cookie.expiresDate
        self.isSecure = cookie.isSecure
        self.isHTTPOnly = cookie.isHTTPOnly
    }

    /// Explicit memberwise init (the custom init above suppresses the
    /// synthesized one; the cookie parsers need this form).
    init(name: String, value: String, domain: String, path: String,
         expiresDate: Date? = nil, isSecure: Bool = false,
         isHTTPOnly: Bool = false) {
        self.name = name
        self.value = value
        self.domain = domain
        self.path = path
        self.expiresDate = expiresDate
        self.isSecure = isSecure
        self.isHTTPOnly = isHTTPOnly
    }

    func toHTTPCookie() -> HTTPCookie? {
        var props: [HTTPCookiePropertyKey: Any] = [
            .name: name,
            .value: value,
            .domain: domain,
            .path: path,
        ]
        if let exp = expiresDate { props[.expires] = exp }
        if isSecure { props[.secure] = true }
        // Note: HTTPCookiePropertyKey does not expose an httpOnly key for
        // construction; HttpOnly is a response-side flag. The session works
        // without re-marking it, the value is kept for display/debug only.
        return HTTPCookie(properties: props)
    }
}

// MARK: - Login outcomes

enum LoginOutcome {
    /// Cookies obtained and verified against muse.ai.
    case success(cookies: [StoredCookie])
    /// Meta asked for a two-factor / approval code. `form` carries the
    /// state needed to resubmit the code.
    case needsTwoFactor(form: LoginFormState)
    /// Meta showed a checkpoint ("verify it's you") page.
    case needsVerification(checkpointURL: URL?)
    /// The credentials were rejected.
    case wrongPassword
    /// Anything else (network error, unparseable login page, ...).
    case failed(message: String)
}

/// Opaque handle for continuing a login that asked for a second factor.
/// The service keeps the in-flight session and form fields (including the
/// password, in memory only, for this one attempt) under `sessionID` and
/// wipes it as soon as the attempt finishes. The UI only ever sees this
/// handle, never the password.
struct LoginFormState {
    var actionURL: URL
    var codeFieldName: String
    var sessionID: UUID
}

// MARK: - Proxy test

enum ProxyTestResult {
    case ok(status: Int)
    case failed(message: String)
}
