import Foundation

/// Proxy string parsing + URLSession configuration.
///
/// Accepted formats (same as 叠号's add-account sheet):
///   http://user:pass@host:port
///   https://host:port
///   socks5://user:pass@host:port
///   host:port            (treated as http)
/// Empty string = no proxy (system network).
///
/// v1 note: this config is applied to the native login URLSession.
/// WKWebView has no public per-store proxy API before iOS 17, so the
/// webview itself always uses the system network in v1 on iOS 15/16.
struct ProxyConfig {

    enum Kind {
        case http
        case socks5
    }

    var kind: Kind
    var host: String
    var port: Int
    var username: String?
    var password: String?

    /// Returns nil for empty input (no proxy). Returns a config with an
    /// error string when the text cannot be parsed.
    static func parse(_ text: String) -> (config: ProxyConfig?, error: String?) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return (nil, nil) }
        var rest = trimmed
        var kind: Kind = .http
        if rest.lowercased().hasPrefix("http://") {
            kind = .http; rest = String(rest.dropFirst("http://".count))
        } else if rest.lowercased().hasPrefix("https://") {
            kind = .http; rest = String(rest.dropFirst("https://".count))
        } else if rest.lowercased().hasPrefix("socks5://") {
            kind = .socks5; rest = String(rest.dropFirst("socks5://".count))
        } else if rest.lowercased().hasPrefix("socks://") {
            kind = .socks5; rest = String(rest.dropFirst("socks://".count))
        }
        // user:pass@host:port
        var username: String?
        var password: String?
        if let at = rest.firstIndex(of: "@") {
            let creds = String(rest[..<at])
            rest = String(rest[rest.index(after: at)...])
            let parts = creds.split(separator: ":", maxSplits: 1).map(String.init)
            username = parts.first
            if parts.count > 1 { password = parts[1] }
        }
        // host:port (host may be an IPv6 literal in brackets)
        var host = rest
        var port = (kind == .socks5) ? 1080 : 8080
        if host.hasPrefix("[") {
            if let close = host.firstIndex(of: "]") {
                let after = host.index(after: close)
                if after < host.endIndex, host[after] == ":" {
                    port = Int(host[host.index(after: after)...]) ?? port
                }
                host = String(host[host.index(after: host.startIndex)..<close])
            }
        } else if let colon = host.lastIndex(of: ":") {
            let portText = String(host[host.index(after: colon)...])
            if let p = Int(portText) {
                port = p
                host = String(host[..<colon])
            }
        }
        if host.isEmpty { return (nil, "代理地址为空") }
        if port <= 0 || port > 65535 { return (nil, "代理端口无效") }
        return (ProxyConfig(kind: kind, host: host, port: port,
                            username: username, password: password), nil)
    }

    /// Builds a URLSessionConfiguration that routes through this proxy.
    func sessionConfiguration() -> URLSessionConfiguration {
        let config = URLSessionConfiguration.ephemeral
        var dict: [AnyHashable: Any] = [:]
        switch kind {
        case .http:
            dict[kCFNetworkProxiesHTTPEnable as String] = true
            dict[kCFNetworkProxiesHTTPProxy as String] = host
            dict[kCFNetworkProxiesHTTPPort as String] = port
            dict[kCFNetworkProxiesHTTPSEnable as String] = true
            dict[kCFNetworkProxiesHTTPSProxy as String] = host
            dict[kCFNetworkProxiesHTTPSPort as String] = port
        case .socks5:
            dict[kCFNetworkProxiesSOCKSEnable as String] = true
            dict[kCFNetworkProxiesSOCKSProxy as String] = host
            dict[kCFNetworkProxiesSOCKSPort as String] = port
        }
        if let user = username, !user.isEmpty {
            dict[kCFProxyUsernameKey as String] = user
            dict[kCFProxyPasswordKey as String] = password ?? ""
        }
        config.connectionProxyDictionary = dict
        return config
    }

    /// Lightweight reachability check through this proxy (or direct when
    /// there is no proxy): GET https://muse.ai/ with a short timeout.
    /// Returns the HTTP status, or an error message.
    static func test(proxyText: String, timeout: TimeInterval = 10) async -> ProxyTestResult {
        let (config, error) = parse(proxyText)
        if let error = error { return .failed(message: error) }
        let sessionConfig: URLSessionConfiguration
        if let config = config {
            sessionConfig = config.sessionConfiguration()
        } else {
            sessionConfig = .ephemeral
        }
        sessionConfig.timeoutIntervalForRequest = timeout
        sessionConfig.timeoutIntervalForResource = timeout
        let session = URLSession(configuration: sessionConfig)
        guard let url = URL(string: "https://muse.ai/") else {
            return .failed(message: "URL 无效")
        }
        do {
            let (_, response) = try await session.data(from: url)
            let status = (response as? HTTPURLResponse)?.statusCode ?? -1
            return .ok(status: status)
        } catch {
            return .failed(message: shortError(error))
        }
    }

    /// Short, user-facing error text (no URLs, no credentials).
    static func shortError(_ error: Error) -> String {
        let desc = (error as NSError).localizedDescription
        if desc.isEmpty { return "连接失败" }
        return desc
    }
}
