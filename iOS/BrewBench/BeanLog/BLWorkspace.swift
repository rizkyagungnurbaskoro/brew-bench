import Foundation
import CryptoKit
import SwiftData

/// A BeanLog server origin (`scheme://host[:port]`). Tokens are bound to exactly one origin
/// and are never attached to a request for any other.
struct BLServer: Hashable, Codable {
    let origin: String

    enum AddressError: LocalizedError, Equatable {
        case invalid, insecure, hasPath
        var errorDescription: String? {
            switch self {
            case .invalid: return L10n.BeanLog.serverInvalid
            case .insecure: return L10n.BeanLog.serverInsecure
            case .hasPath: return L10n.BeanLog.serverHasPath
            }
        }
    }

    /// Connected mode requires HTTPS. Plain HTTP is accepted only for a loopback host
    /// (`127.0.0.1`, `::1`, `localhost`) and only in a DEBUG build: the documented, isolated
    /// simulator development transport. Release builds never weaken transport security.
    static func parse(_ raw: String, allowLoopbackHTTP: Bool = BLServer.developmentTransport) throws -> BLServer {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard var comps = URLComponents(string: text), let scheme = comps.scheme?.lowercased(),
              var host = comps.host?.lowercased(), !host.isEmpty, comps.user == nil, comps.password == nil,
              comps.query == nil, comps.fragment == nil else { throw AddressError.invalid }
        let path = comps.path
        guard path.isEmpty || path == "/" else { throw AddressError.hasPath }
        switch scheme {
        case "https": break
        case "http":
            guard allowLoopbackHTTP, isLoopback(host) else { throw AddressError.insecure }
        default: throw AddressError.invalid
        }
        // One spelling per server: no trailing dot, no default port (one store per account).
        while host.hasSuffix(".") { host.removeLast() }
        guard !host.isEmpty else { throw AddressError.invalid }
        if (scheme == "https" && comps.port == 443) || (scheme == "http" && comps.port == 80) { comps.port = nil }
        comps.scheme = scheme
        comps.host = host
        comps.path = ""
        guard let origin = comps.string else { throw AddressError.invalid }
        return BLServer(origin: origin)
    }

    static func isLoopback(_ host: String) -> Bool {
        ["127.0.0.1", "localhost", "::1", "[::1]"].contains(host)
    }

    #if DEBUG
    static let developmentTransport = true
    #else
    static let developmentTransport = false
    #endif

    var url: URL { URL(string: origin)! }

    /// `path` is percent-encoded as needed; the result is always on this origin.
    func url(_ path: String, query: [URLQueryItem] = []) -> URL {
        var c = URLComponents(string: origin) ?? URLComponents()
        c.path = path.hasPrefix("/") ? path : "/" + path
        if !query.isEmpty { c.queryItems = query }
        return c.url ?? url
    }

    /// True when `url` points at exactly this origin (scheme, host and port).
    func owns(_ url: URL) -> Bool {
        guard let c = URLComponents(url: url, resolvingAgainstBaseURL: false), let mine = URLComponents(string: origin) else { return false }
        return c.scheme?.lowercased() == mine.scheme && c.host?.lowercased() == mine.host && c.port == mine.port
    }
}

/// Who owns a local workspace store: one server, one account, one workspace. Records of
/// different keys never share a store, a cursor, an outbox or a credential.
struct WorkspaceKey: Hashable, Codable {
    let server: String
    let accountID: String
    let workspaceID: String

    /// Stable, opaque directory name (no email or URL on disk paths).
    var directoryName: String {
        let digest = SHA256.hash(data: Data("\(server)\n\(accountID)\n\(workspaceID)".utf8))
        return digest.map { String(format: "%02x", $0) }.joined().prefix(32).description
    }
}

/// Non-secret description of a known workspace (shown in Account, used to reopen it).
struct WorkspaceRecord: Codable, Hashable {
    let key: WorkspaceKey
    var email: String
    var displayName: String?
    var workspaceName: String
    var lastSignedInAt: Date
}

/// Where workspace stores live and which one is active. The legacy store (standalone and
/// Vapor data, `default.store`) is never opened, moved or migrated by anything here.
enum WorkspaceDirectory {
    static let schemaVersion = "v1"

    static func root(_ base: URL? = nil) throws -> URL {
        let support = try base ?? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                                            appropriateFor: nil, create: true)
        let dir = support.appendingPathComponent("BeanLog", isDirectory: true).appendingPathComponent(schemaVersion, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    static func directory(for key: WorkspaceKey, base: URL? = nil) throws -> URL {
        let dir = try root(base).appendingPathComponent(key.directoryName, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    static func storeURL(for key: WorkspaceKey, base: URL? = nil) throws -> URL {
        try directory(for: key, base: base).appendingPathComponent("workspace.store")
    }

    /// Opens (or creates) the store of one workspace. The owner file inside the directory is
    /// checked so a store can never be opened under another key.
    static func openContainer(for key: WorkspaceKey, base: URL? = nil, inMemory: Bool = false) throws -> ModelContainer {
        let schema = Schema(WorkspaceSchema.models)
        if inMemory {
            return try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
        }
        let dir = try directory(for: key, base: base)
        let ownerURL = dir.appendingPathComponent("owner.json")
        if let data = try? Data(contentsOf: ownerURL) {
            let owner = try JSONDecoder().decode(WorkspaceKey.self, from: data)
            guard owner == key else { throw WorkspaceError.ownerMismatch }
        } else {
            try JSONEncoder().encode(key).write(to: ownerURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        }
        let config = ModelConfiguration("BeanLogWorkspace", schema: schema, url: dir.appendingPathComponent("workspace.store"))
        return try ModelContainer(for: schema, configurations: config)
    }

    /// Whether the workspace's directory is already on disk (without creating anything).
    static func exists(_ key: WorkspaceKey, base: URL? = nil) -> Bool {
        guard let dir = try? root(base).appendingPathComponent(key.directoryName, isDirectory: true) else { return false }
        return FileManager.default.fileExists(atPath: dir.path)
    }

    static func delete(_ key: WorkspaceKey, base: URL? = nil) throws {
        let dir = try root(base).appendingPathComponent(key.directoryName, isDirectory: true)
        if FileManager.default.fileExists(atPath: dir.path) { try FileManager.default.removeItem(at: dir) }
    }
}

enum WorkspaceError: LocalizedError {
    case ownerMismatch
    var errorDescription: String? { L10n.BeanLog.storeOwnerMismatch }
}

/// Non-secret registry in UserDefaults: known workspaces and the active one. Tokens live in
/// the Keychain only (`BLCredentialStore`).
@MainActor
final class WorkspaceRegistry {
    private let defaults: UserDefaults
    private let knownKey = "beanlog.v1.workspaces"
    private let activeKey = "beanlog.v1.active"

    init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    var known: [WorkspaceRecord] {
        guard let data = defaults.data(forKey: knownKey) else { return [] }
        return (try? JSONDecoder().decode([WorkspaceRecord].self, from: data)) ?? []
    }

    func remember(_ record: WorkspaceRecord) {
        var all = known.filter { $0.key != record.key }
        all.append(record)
        defaults.set(try? JSONEncoder().encode(all), forKey: knownKey)
    }

    func forget(_ key: WorkspaceKey) {
        defaults.set(try? JSONEncoder().encode(known.filter { $0.key != key }), forKey: knownKey)
        if active == key { active = nil }
    }

    var active: WorkspaceKey? {
        get { defaults.data(forKey: activeKey).flatMap { try? JSONDecoder().decode(WorkspaceKey.self, from: $0) } }
        set {
            if let newValue { defaults.set(try? JSONEncoder().encode(newValue), forKey: activeKey) }
            else { defaults.removeObject(forKey: activeKey) }
        }
    }

    func record(_ key: WorkspaceKey) -> WorkspaceRecord? { known.first { $0.key == key } }
}
