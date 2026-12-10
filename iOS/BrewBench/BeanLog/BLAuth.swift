import Foundation

enum BLError: LocalizedError, Equatable {
    case network(String)
    case invalidCredentials
    case throttled(retryAfter: Int?)
    case sessionEnded(String)
    case cursorExpired
    case cursorInvalid
    case contractUnsupported
    case foreignOrigin
    case tooLarge
    case unavailable(retryAfter: Int?)
    case http(status: Int, code: String?, detail: String?)
    case decoding

    var errorDescription: String? {
        switch self {
        case .network(let d): return L10n.BeanLog.network(d)
        case .invalidCredentials: return L10n.BeanLog.invalidCredentials
        case .throttled: return L10n.BeanLog.throttled
        case .sessionEnded: return L10n.BeanLog.sessionEnded
        case .cursorExpired, .cursorInvalid, .decoding: return L10n.BeanLog.unexpected
        case .contractUnsupported: return L10n.BeanLog.contractUnsupported
        case .foreignOrigin: return L10n.BeanLog.foreignOrigin
        case .tooLarge: return L10n.BeanLog.tooLarge
        case .unavailable: return L10n.BeanLog.offline
        case .http(let status, _, let detail): return detail ?? "BeanLog membalas \(status)"
        }
    }

    /// Transient: keep everything queued and try again later.
    var isTransient: Bool {
        switch self {
        case .network, .unavailable, .throttled: return true
        case .http(let status, _, _): return status >= 500
        default: return false
        }
    }
}

// MARK: - Transport

protocol BLHTTPTransport: AnyObject {
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse)
}

/// URLSession without cookies or caches. Redirects are never followed, so an
/// `Authorization` header can never be forwarded to another host.
final class BLURLSessionTransport: NSObject, BLHTTPTransport, URLSessionTaskDelegate {
    private lazy var session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.httpCookieStorage = nil
        c.httpShouldSetCookies = false
        c.urlCache = nil
        c.requestCachePolicy = .reloadIgnoringLocalCacheData
        c.timeoutIntervalForRequest = 30
        c.waitsForConnectivity = false
        return URLSession(configuration: c, delegate: self, delegateQueue: nil)
    }()

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (data, response): (Data, URLResponse)
        do { (data, response) = try await session.data(for: request) } catch { throw BLError.network(error.localizedDescription) }
        guard let http = response as? HTTPURLResponse else { throw BLError.decoding }
        return (data, http)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

enum BLHTTP {
    static func request(_ method: String, _ url: URL, body: Data?, bearer: String?) -> URLRequest {
        var r = URLRequest(url: url)
        r.httpMethod = method
        r.setValue("application/json", forHTTPHeaderField: "Accept")
        // BeanLog requires its CSRF header on unsafe requests without a bearer (login,
        // refresh); with a bearer it is ignored. Sending it always is harmless.
        r.setValue("1", forHTTPHeaderField: "X-BeanLog-CSRF")
        if let body {
            r.httpBody = body
            r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        if let bearer { r.setValue("Bearer \(bearer)", forHTTPHeaderField: "Authorization") }
        return r
    }

    static func errorBody(_ data: Data) -> BLErrorBody? { try? JSONDecoder().decode(BLErrorBody.self, from: data) }

    static func retryAfter(_ r: HTTPURLResponse) -> Int? { (r.value(forHTTPHeaderField: "Retry-After")).flatMap(Int.init) }

    /// Maps a non-2xx answer to an error.
    static func failure(_ data: Data, _ r: HTTPURLResponse) -> BLError {
        let body = errorBody(data)
        switch r.statusCode {
        case 410: return .cursorExpired
        case 413: return .tooLarge
        case 429: return .throttled(retryAfter: retryAfter(r))
        case 503: return .unavailable(retryAfter: retryAfter(r))
        case 400 where body?.code == "cursor_invalid": return .cursorInvalid
        default: return .http(status: r.statusCode, code: body?.code, detail: body?.detail)
        }
    }
}

// MARK: - Sign-in (no session yet)

enum BLAuthAPI {
    static func login(server: BLServer, email: String, password: String, deviceLabel: String,
                      transport: BLHTTPTransport) async throws -> BLTokenResult {
        let body = try BLJSON.encode(BLLoginRequest(email: email, password: password, deviceLabel: deviceLabel))
        let (data, r) = try await transport.send(BLHTTP.request("POST", server.url("/api/v1/auth/login"), body: body, bearer: nil))
        switch r.statusCode {
        case 200: break
        case 401: throw BLError.invalidCredentials
        case 429: throw BLError.throttled(retryAfter: BLHTTP.retryAfter(r))
        default: throw BLHTTP.failure(data, r)
        }
        guard let result = try? BLJSON.decoder.decode(BLTokenResult.self, from: data),
              result.tokenType == "Bearer", result.accessToken != nil, result.refreshToken != nil else { throw BLError.decoding }
        return result
    }

    static func tokens(from r: BLTokenResult, server: BLServer) throws -> BLTokens {
        guard let a = r.accessToken, let rt = r.refreshToken else { throw BLError.decoding }
        return BLTokens(accessToken: a, refreshToken: rt, accessExpiresAt: r.accessExpiresAt,
                        refreshExpiresAt: r.refreshExpiresAt, sessionID: r.session.publicID, server: server.origin)
    }
}

// MARK: - Authenticated session

/// One device session with one BeanLog server for one workspace.
///
/// * Bearer access tokens, refreshed with rotation. Every refresh goes through this actor:
///   concurrent requests whose access token expired share **one** in-flight refresh, so the
///   refresh token is rotated exactly once (no reuse-detection revocation by our own app).
/// * The rotated tokens are written to the Keychain before any request uses them.
/// * `401 access_expired` → refresh once and retry the request once.
///   `401 session_invalid` (revoked, expired, reuse detected) → the session ends: tokens are
///   deleted, nothing local is touched, and the caller keeps every pending operation.
/// * Tokens are only ever attached to URLs of `server`.
actor BLAuthSession {
    let key: WorkspaceKey
    let server: BLServer
    private let transport: BLHTTPTransport
    private let credentials: BLCredentialStoring
    private let now: @Sendable () -> Date
    private var tokens: BLTokens?
    private var refreshing: Task<BLTokens, Error>?
    private(set) var endedReason: String?
    private(set) var refreshCount = 0
    private var onEnded: (@Sendable (String) -> Void)?

    init(key: WorkspaceKey, server: BLServer, tokens: BLTokens, transport: BLHTTPTransport,
         credentials: BLCredentialStoring, now: @escaping @Sendable () -> Date = { Date() }) {
        self.key = key
        self.server = server
        self.tokens = tokens
        self.transport = transport
        self.credentials = credentials
        self.now = now
    }

    func setOnEnded(_ handler: @escaping @Sendable (String) -> Void) { onEnded = handler }

    var isActive: Bool { endedReason == nil && tokens != nil }
    var currentTokens: BLTokens? { tokens }

    /// Sends an authenticated request to this session's server.
    func send(_ method: String, _ path: String, query: [URLQueryItem] = [], body: Data? = nil,
              headers: [String: String] = [:]) async throws -> (Data, HTTPURLResponse) {
        let url = server.url(path, query: query)
        guard server.owns(url) else { throw BLError.foreignOrigin }
        var current = try await validTokens()
        var (data, response) = try await perform(method, url, body: body, headers: headers, access: current.accessToken)
        if response.statusCode == 401 {
            let code = BLHTTP.errorBody(data)?.code
            guard code == "access_expired" else { end(code ?? "session_invalid"); throw BLError.sessionEnded(code ?? "session_invalid") }
            current = try await refresh(rejecting: current.accessToken)
            (data, response) = try await perform(method, url, body: body, headers: headers, access: current.accessToken)
            if response.statusCode == 401 {
                let again = BLHTTP.errorBody(data)?.code ?? "session_invalid"
                end(again)
                throw BLError.sessionEnded(again)
            }
        }
        return (data, response)
    }

    private func perform(_ method: String, _ url: URL, body: Data?, headers: [String: String], access: String) async throws -> (Data, HTTPURLResponse) {
        var req = BLHTTP.request(method, url, body: body, bearer: access)
        for (k, v) in headers { req.setValue(v, forHTTPHeaderField: k) }
        return try await transport.send(req)
    }

    private func validTokens() async throws -> BLTokens {
        guard endedReason == nil, let t = tokens else { throw BLError.sessionEnded(endedReason ?? "signed_out") }
        if t.accessExpiresAt.timeIntervalSince(now()) < 30 { return try await refresh(rejecting: t.accessToken) }
        return t
    }

    /// Serialised rotation. `rejecting` is the access token the caller found expired: when
    /// another caller already rotated past it, the new tokens are returned without a request.
    func refresh(rejecting access: String) async throws -> BLTokens {
        if let t = tokens, t.accessToken != access, t.accessExpiresAt.timeIntervalSince(now()) >= 30 { return t }
        if let running = refreshing { return try await running.value }
        let task = Task { try await self.performRefresh() }
        refreshing = task
        defer { refreshing = nil }
        return try await task.value
    }

    private func performRefresh() async throws -> BLTokens {
        guard endedReason == nil, let old = tokens else { throw BLError.sessionEnded(endedReason ?? "signed_out") }
        refreshCount += 1
        let body = try BLJSON.encode(BLRefreshRequest(refreshToken: old.refreshToken))
        let (data, r) = try await transport.send(BLHTTP.request("POST", server.url("/api/v1/auth/refresh"), body: body, bearer: nil))
        if r.statusCode == 401 {
            let code = BLHTTP.errorBody(data)?.code ?? "session_invalid"
            end(code)
            throw BLError.sessionEnded(code)
        }
        guard r.statusCode == 200 else { throw BLHTTP.failure(data, r) }
        guard let result = try? BLJSON.decoder.decode(BLTokenResult.self, from: data) else { throw BLError.decoding }
        let fresh = try BLAuthAPI.tokens(from: result, server: server)
        tokens = fresh
        try? credentials.save(fresh, for: key)
        return fresh
    }

    private func end(_ reason: String) {
        guard endedReason == nil else { return }
        endedReason = reason
        tokens = nil
        credentials.delete(key)
        onEnded?(reason)
    }

    /// Explicit sign-out: ends this device session on the server (best effort; works with an
    /// expired access token because the refresh token identifies the session).
    func signOut() async {
        if let t = tokens {
            let body = try? BLJSON.encode(BLRefreshRequest(refreshToken: t.refreshToken))
            _ = try? await transport.send(BLHTTP.request("POST", server.url("/api/v1/auth/logout"), body: body, bearer: t.accessToken))
        }
        endedReason = "signed_out"
        tokens = nil
        credentials.delete(key)
    }
}
