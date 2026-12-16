import Foundation

/// Native Meta login, without any web page.
///
/// How it works (best effort — Meta can change this flow at any time):
///  1. GET https://muse.ai/ and follow the server redirect to Meta's login
///     page (the same page 叠号's webview shows).
///  2. Parse the login <form> from the returned HTML (action URL + hidden
///     fields), then POST email + password (+ hidden fields) to it.
///  3. Follow the result: success = muse.ai session cookies + a passing
///     POST /api/auth/check; checkpoint = "verify it's you" page;
///     two-factor = a code form (the code is asked from the user and the
///     attempt is resumed); wrong password = rejected credentials.
///  4. Cookies for .muse.ai / .meta.com are returned as [StoredCookie].
///
/// The password lives only in memory for the duration of one attempt and is
/// wiped as soon as the attempt ends. It is never written to disk, to the
/// Keychain, or to any log. Only session cookies are persisted.
///
/// Known limits (honest, see DESIGN.md):
///  - The account MUST have a Meta password set. Accounts created with
///    "Continue with Google" have none until one is set in Accounts Center.
///  - If Meta shows a JS-driven challenge, a CAPTCHA, or a checkpoint that
///    can only be completed in a browser, this engine reports
///    .needsVerification and the user falls back to cookie paste.
///  - The engine never opens a webview for login, so the iOS 15/16
///    WKWebView problem (login button never enabling) cannot occur here.
final class MetaLoginService {

    static let shared = MetaLoginService()

    /// In-flight login attempt, kept only while a two-factor challenge is
    /// outstanding. `fields` includes the password (memory only); the entry
    /// is removed as soon as the attempt ends.
    private struct PendingAttempt {
        var session: URLSession
        var storage: HTTPCookieStorage
        var actionURL: URL
        var fields: [String: String]
        var referer: URL?
        var codeFieldName: String
    }

    private var pending: [UUID: PendingAttempt] = [:]
    /// Serial queue guarding `pending`. (An NSLock here trips Swift 6
    /// concurrency warnings when used from async functions; a serial
    /// queue is Sendable and warning-free.)
    private let stateQueue = DispatchQueue(label: "com.museaccounts.login-state")

    private func withState<T>(_ body: () -> T) -> T {
        stateQueue.sync(execute: body)
    }

    private init() {}

    // MARK: - Public API

    /// Runs a full native login attempt.
    func login(email: String, password: String, proxyText: String) async -> LoginOutcome {
        let sessionConfig = Self.sessionConfig(proxyText: proxyText)
        let storage = HTTPCookieStorage()
        sessionConfig.httpCookieStorage = storage
        sessionConfig.httpCookieAcceptPolicy = .always
        let session = URLSession(configuration: sessionConfig)
        return await runLogin(email: email, password: password,
                              session: session, storage: storage)
    }

    /// Submits a two-factor / approval code for a pending attempt.
    func submitTwoFactor(sessionID: UUID, code: String) async -> LoginOutcome {
        guard let attempt = withState({ pending[sessionID] }) else {
            return .failed(message: "登录会话已过期，请重新登录")
        }
        var fields = attempt.fields
        fields[attempt.codeFieldName] = code
        let page = await postForm(session: attempt.session,
                                  url: attempt.actionURL,
                                  fields: fields,
                                  referer: attempt.referer)
        return await finishPost(page: page, session: attempt.session,
                                storage: attempt.storage, sessionID: sessionID,
                                fields: fields, referer: attempt.referer)
    }

    /// Cancels (and wipes) a pending two-factor attempt.
    func cancelAttempt(sessionID: UUID) {
        withState { pending.removeValue(forKey: sessionID) }
    }

    /// Verifies a set of imported cookies against muse.ai.
    /// Returns true when POST /api/auth/check answers ok=true.
    func verify(cookies: [StoredCookie], proxyText: String) async -> Bool {
        let config = Self.sessionConfig(proxyText: proxyText)
        let storage = HTTPCookieStorage()
        config.httpCookieStorage = storage
        config.httpCookieAcceptPolicy = .always
        let session = URLSession(configuration: config)
        for stored in cookies {
            if let cookie = stored.toHTTPCookie() {
                storage.setCookie(cookie)
            }
        }
        return await checkAuth(session: session)
    }

    // MARK: - Cookie import parsing

    /// Parses pasted cookies in Netscape cookies.txt format or a JSON array
    /// (Chrome "Get cookies.txt LOCALLY" export, or a JSON cookie array).
    /// Keeps only .muse.ai / .meta.com cookies. Returns [] when nothing
    /// usable was found.
    static func parsePastedCookies(_ text: String) -> [StoredCookie] {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return [] }
        if trimmed.hasPrefix("[") {
            return parseJSONCookies(trimmed)
        }
        return parseNetscapeCookies(trimmed)
    }

    private static func parseJSONCookies(_ text: String) -> [StoredCookie] {
        guard let data = text.data(using: .utf8),
              let array = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]]
        else { return [] }
        var out: [StoredCookie] = []
        for obj in array {
            guard let name = obj["name"] as? String,
                  let value = obj["value"] as? String,
                  let domain = obj["domain"] as? String,
                  isUsefulDomain(domain)
            else { continue }
            var exp: Date?
            if let ts = obj["expirationDate"] as? TimeInterval, ts > 0 {
                exp = Date(timeIntervalSince1970: ts)
            }
            out.append(StoredCookie(
                name: name, value: value, domain: domain,
                path: (obj["path"] as? String) ?? "/",
                expiresDate: exp,
                isSecure: (obj["secure"] as? Bool) ?? false,
                isHTTPOnly: (obj["httpOnly"] as? Bool) ?? false))
        }
        return out
    }

    private static func parseNetscapeCookies(_ text: String) -> [StoredCookie] {
        var out: [StoredCookie] = []
        for rawLine in text.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("#") { continue }
            // Netscape format: domain \t flag \t path \t secure \t expires \t name \t value
            let tabParts = line.split(separator: "\t").map(String.init)
            let fields = tabParts.count >= 7
                ? tabParts
                : line.split(separator: " ").map(String.init)
            guard fields.count >= 7 else { continue }
            let domain = fields[0]
            guard isUsefulDomain(domain) else { continue }
            let path = fields[2]
            let secure = fields[3].lowercased() == "true"
            let expires = TimeInterval(fields[4]) ?? 0
            let name = fields[5]
            let value = fields[6...].joined(separator: " ")
            out.append(StoredCookie(
                name: name, value: value, domain: domain, path: path,
                expiresDate: expires > 0 ? Date(timeIntervalSince1970: expires) : nil,
                isSecure: secure, isHTTPOnly: false))
        }
        return out
    }

    private static func isUsefulDomain(_ domain: String) -> Bool {
        let d = domain.lowercased().trimmingCharacters(in: .init(charactersIn: "."))
        return d == "muse.ai" || d.hasSuffix(".muse.ai")
            || d == "meta.com" || d.hasSuffix(".meta.com")
    }

    // MARK: - Login engine

    private static func sessionConfig(proxyText: String) -> URLSessionConfiguration {
        let (proxy, _) = ProxyConfig.parse(proxyText)
        let config: URLSessionConfiguration
        if let proxy = proxy {
            config = proxy.sessionConfiguration()
        } else {
            config = .ephemeral
        }
        config.timeoutIntervalForRequest = 30
        config.timeoutIntervalForResource = 60
        config.httpAdditionalHeaders = [
            "User-Agent": "Mozilla/5.0 (iPhone; CPU iPhone OS 16_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/16.0 Mobile/15E148 Safari/604.1",
            "Accept-Language": "zh-CN,zh;q=0.9,en;q=0.8",
        ]
        return config
    }

    private func runLogin(email: String, password: String,
                          session: URLSession,
                          storage: HTTPCookieStorage) async -> LoginOutcome {
        // Step 1: GET muse.ai, follow the redirect to Meta's login page.
        guard let startURL = URL(string: "https://muse.ai/") else {
            return .failed(message: "URL 无效")
        }
        let page: PageResult
        do {
            page = try await getPage(session: session, url: startURL)
        } catch {
            return .failed(message: ProxyConfig.shortError(error))
        }
        // Step 2: find the login form on the page we landed on.
        guard let form = parseLoginForm(html: page.body, baseURL: page.url) else {
            return .failed(message: "无法解析登录表单，请改用粘贴 Cookie")
        }
        var fields = form.hiddenFields
        fields[form.emailField] = email
        fields[form.passwordField] = password
        // Step 3: POST the credentials.
        let result = await postForm(session: session, url: form.actionURL,
                                    fields: fields, referer: page.url)
        return await finishPost(page: result, session: session,
                                storage: storage, sessionID: nil,
                                fields: fields, referer: page.url)
    }

    /// Inspects the result of a credential POST and maps it to an outcome.
    /// Terminal outcomes wipe any pending attempt (and with it the password).
    private func finishPost(page: PageResult, session: URLSession,
                            storage: HTTPCookieStorage, sessionID: UUID?,
                            fields: [String: String],
                            referer: URL?) async -> LoginOutcome {
        let urlString = page.url.absoluteString
        let lowerBody = page.body.lowercased()

        // Checkpoint ("verify it's you") — must be completed in a browser.
        if urlString.contains("checkpoint") || lowerBody.contains("checkpoint") {
            if let sid = sessionID { cancelAttempt(sessionID: sid) }
            return .needsVerification(checkpointURL: page.url)
        }
        // Two-factor / approval code form — keep the attempt for the code.
        if let codeField = findCodeField(html: page.body) {
            let sid = sessionID ?? UUID()
            withState {
                pending[sid] = PendingAttempt(
                    session: session, storage: storage, actionURL: page.url,
                    fields: fields, referer: referer, codeFieldName: codeField)
            }
            return .needsTwoFactor(form: LoginFormState(
                actionURL: page.url, codeFieldName: codeField, sessionID: sid))
        }
        // Wrong password markers.
        if lowerBody.contains("incorrect password")
            || lowerBody.contains("wrong password")
            || page.body.contains("密码错误")
            || page.body.contains("密码不正确") {
            if let sid = sessionID { cancelAttempt(sessionID: sid) }
            return .wrongPassword
        }
        // Landed back on muse.ai (or any page) — verify the session.
        if await checkAuth(session: session) {
            if let sid = sessionID { cancelAttempt(sessionID: sid) }
            return collectSuccess(session: session, storage: storage)
        }
        if let sid = sessionID { cancelAttempt(sessionID: sid) }
        return .failed(message: "登录未成功（\(page.url.host ?? "")），请改用粘贴 Cookie")
    }

    // MARK: - HTTP helpers

    private struct PageResult {
        var url: URL
        var status: Int
        var body: String
    }

    private func getPage(session: URLSession, url: URL) async throws -> PageResult {
        var request = URLRequest(url: url)
        request.setValue("text/html,application/xhtml+xml", forHTTPHeaderField: "Accept")
        let (data, response) = try await session.data(for: request)
        let http = response as? HTTPURLResponse
        return PageResult(url: response.url ?? url,
                          status: http?.statusCode ?? 0,
                          body: String(data: data, encoding: .utf8) ?? "")
    }

    private func postForm(session: URLSession, url: URL,
                          fields: [String: String],
                          referer: URL?) async -> PageResult {
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded",
                         forHTTPHeaderField: "Content-Type")
        if let referer = referer {
            request.setValue(referer.absoluteString, forHTTPHeaderField: "Referer")
        }
        let body = fields.map { key, value in
            "\(urlEncode(key))=\(urlEncode(value))"
        }.joined(separator: "&")
        request.httpBody = body.data(using: .utf8)
        do {
            let (data, response) = try await session.data(for: request)
            let http = response as? HTTPURLResponse
            return PageResult(url: response.url ?? url,
                              status: http?.statusCode ?? 0,
                              body: String(data: data, encoding: .utf8) ?? "")
        } catch {
            return PageResult(url: url, status: 0, body: "")
        }
    }

    /// POST /api/auth/check — the same probe the official web app uses.
    /// Answers {"ok": true, ...} when the session cookies are valid.
    private func checkAuth(session: URLSession) async -> Bool {
        guard let url = URL(string: "https://muse.ai/api/auth/check") else { return false }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data("{}".utf8)
        do {
            let (data, response) = try await session.data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { return false }
            guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                return false
            }
            return (json["ok"] as? Bool) == true
        } catch {
            return false
        }
    }

    private func collectSuccess(session: URLSession,
                                storage: HTTPCookieStorage) -> LoginOutcome {
        let cookies = (storage.cookies ?? [])
            .filter { cookie in
                let d = cookie.domain.lowercased()
                return d.contains("muse.ai") || d.contains("meta.com")
            }
            .map { StoredCookie(cookie: $0) }
        return .success(cookies: cookies)
    }

    // MARK: - HTML form parsing (no external dependencies)

    private struct LoginForm {
        var actionURL: URL
        var hiddenFields: [String: String]
        var emailField: String
        var passwordField: String
    }

    private func parseLoginForm(html: String, baseURL: URL) -> LoginForm? {
        // Find <form>...</form> blocks; pick the one with a password input.
        guard let formRegex = try? NSRegularExpression(
            pattern: "<form\\b([^>]*)>(.*?)</form>",
            options: [.caseInsensitive, .dotMatchesLineSeparators]),
              let body = html as NSString? else { return nil }
        let matches = formRegex.matches(in: html, range: NSRange(location: 0, length: body.length))
        for match in matches {
            let attrs = body.substring(with: match.range(at: 1))
            let inner = body.substring(with: match.range(at: 2))
            let inputs = parseInputs(inner)
            guard let pass = inputs.first(where: { $0.type.lowercased() == "password" }) else {
                continue
            }
            let email = inputs.first(where: { $0.type.lowercased() == "email" })
                ?? inputs.first(where: { $0.name.lowercased().contains("email") })
                ?? inputs.first(where: { $0.type.lowercased() == "text" })
            guard let emailField = email else { continue }
            var hidden: [String: String] = [:]
            for input in inputs where input.type.lowercased() == "hidden" {
                hidden[input.name] = input.value
            }
            let action = attribute("action", in: attrs) ?? ""
            let actionURL = URL(string: action, relativeTo: baseURL)?.absoluteURL ?? baseURL
            return LoginForm(actionURL: actionURL, hiddenFields: hidden,
                             emailField: emailField.name, passwordField: pass.name)
        }
        return nil
    }

    private func parseInputs(_ html: String) -> [(name: String, value: String, type: String)] {
        guard let regex = try? NSRegularExpression(
            pattern: "<input\\b[^>]*>",
            options: [.caseInsensitive]),
              let ns = html as NSString? else { return [] }
        var out: [(name: String, value: String, type: String)] = []
        for match in regex.matches(in: html, range: NSRange(location: 0, length: ns.length)) {
            let tag = ns.substring(with: match.range)
            guard let name = attribute("name", in: tag), !name.isEmpty else { continue }
            out.append((name: name,
                        value: attribute("value", in: tag) ?? "",
                        type: attribute("type", in: tag) ?? "text"))
        }
        return out
    }

    private func attribute(_ name: String, in tag: String) -> String? {
        let pattern = name + "\\s*=\\s*\"([^\"]*)\"" + "|" + name + "\\s*=\\s*'([^']*)'"
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
              let ns = tag as NSString?,
              let match = regex.firstMatch(in: tag, range: NSRange(location: 0, length: ns.length))
        else { return nil }
        for i in 1...2 {
            let range = match.range(at: i)
            if range.location != NSNotFound {
                return ns.substring(with: range)
            }
        }
        return nil
    }

    /// Finds a two-factor code input in a challenge page, if any.
    private func findCodeField(html: String) -> String? {
        for input in parseInputs(html) {
            let n = input.name.lowercased()
            let looksLikeCode = n.contains("code") || n.contains("otp") || n.contains("2fa")
            let looksLikeChallenge = n.contains("approv") || n.contains("twofactor")
                || n.contains("two_factor") || n.contains("challenge")
                || n.contains("verification") || n.contains("otp") || n.contains("2fa")
            if looksLikeCode && looksLikeChallenge {
                return input.name
            }
        }
        // Fallback: a bare "approvals_code" field name in the markup.
        if html.contains("approvals_code") {
            return "approvals_code"
        }
        return nil
    }

    /// RFC 3986 form encoding (unreserved chars only, everything else %XX).
    private func urlEncode(_ string: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return string.addingPercentEncoding(withAllowedCharacters: allowed) ?? ""
    }
}
