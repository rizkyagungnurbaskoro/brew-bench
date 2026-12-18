import XCTest
import SwiftData
@testable import BrewBench

/// Account deletion, feedback, recovery and user-facing error wording (Phase 8A), against a
/// scripted transport. Wire shapes follow docs/contracts/beta-account-api.md of the BeanLog repository.
@MainActor
final class BetaAccountTests: XCTestCase {
    private let server = "https://beanlog.test"

    private func login(account: String, workspace: String) -> Data {
        let f = ISO8601DateFormatter()
        let json = #"{"account":{"public_id":"\#(account)","email":"\#(account)@example.test","display_name":"Uji"},"workspace":{"public_id":"\#(workspace)","name":"Uji"},"session":{"public_id":"s-\#(account)"},"access_expires_at":"\#(f.string(from: Date().addingTimeInterval(900)))","refresh_expires_at":"\#(f.string(from: Date().addingTimeInterval(86400)))","token_type":"Bearer","access_token":"blat_\#(account)","refresh_token":"blrt_\#(account)"}"#
        return Data(json.utf8)
    }

    private struct Rig {
        let connection: BeanLogConnection
        let transport: StubTransport
        let credentials: FlakyCredentialStore
        let registry: WorkspaceRegistry
        let base: URL
    }

    private var nextAccount = "acc-a"
    private var deleteAnswer: (Int, Data) = (204, Data())

    private func rig(file: StaticString = #filePath, line: UInt = #line) throws -> Rig {
        let suite = "BetaAccountTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("bb-beta-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: base) }
        let transport = StubTransport { [unowned self] req in
            switch (req.httpMethod ?? "", req.url!.path) {
            case ("POST", "/api/v1/auth/login"): return (200, self.login(account: self.nextAccount, workspace: "ws-" + self.nextAccount))
            case ("POST", "/api/v1/auth/logout"): return (204, Data())
            case ("DELETE", "/api/v1/account"): return self.deleteAnswer
            case ("POST", "/api/v1/feedback"): return (201, Data(#"{"id":"0123456789abcdef","screenshot_allowed":true}"#.utf8))
            case ("POST", "/api/v1/auth/recovery/redeem"): return (204, Data())
            default: return (503, Data())     // sync is not under test: keep it transiently failing
            }
        }
        let credentials = FlakyCredentialStore()
        let registry = WorkspaceRegistry(defaults: defaults)
        let connection = BeanLogConnection(registry: registry, credentials: credentials, transport: transport, storeBase: base, restore: false)
        return Rig(connection: connection, transport: transport, credentials: credentials, registry: registry, base: base)
    }

    private func storeDirs(_ base: URL) -> [String] {
        let root = base.appendingPathComponent("BeanLog/v1", isDirectory: true)
        return ((try? FileManager.default.contentsOfDirectory(atPath: root.path)) ?? []).sorted()
    }

    private func keyFor(_ account: String) -> WorkspaceKey { WorkspaceKey(server: server, accountID: account, workspaceID: "ws-" + account) }

    // MARK: Deletion

    func testDeleteAccountRemovesServerAndEveryLocalTrace() async throws {
        let r = try rig()
        try await r.connection.signIn(server: server, email: "acc-a@example.test", password: "correct horse battery")
        let key = try XCTUnwrap(r.connection.workspace?.key)
        XCTAssertEqual(storeDirs(r.base), [key.directoryName])
        BrewSessionStore.save(PersistedBrew(recipeID: "x", savedVersionID: nil, highlight: nil, workspace: key.directoryName, savedAt: Date(),
                                            state: BrewSessionState(started: true, running: true, startedAt: Date(), accumulated: 0)))

        try await r.connection.deleteAccount(password: "correct horse battery")

        let del = try XCTUnwrap(r.transport.requests.last { $0.httpMethod == "DELETE" })
        XCTAssertEqual(del.url?.path, "/api/v1/account")
        XCTAssertEqual(del.value(forHTTPHeaderField: "Authorization"), "Bearer blat_acc-a")
        XCTAssertEqual(try JSONSerialization.jsonObject(with: XCTUnwrap(del.httpBody)) as? [String: String], ["password": "correct horse battery"])
        XCTAssertNil(r.connection.workspace)
        XCTAssertFalse(r.connection.isConnected)
        XCTAssertNil(r.credentials.load(key), "tokens are gone")
        XCTAssertTrue(r.registry.known.isEmpty)
        XCTAssertNil(r.registry.active)
        XCTAssertEqual(storeDirs(r.base), [], "the workspace store and its outbox are gone")
        XCTAssertNil(BrewSessionStore.load(workspace: key.directoryName), "an unfinished timer is gone too")
    }

    func testWrongPasswordDeletesNothingAndSaysSoInOurOwnWords() async throws {
        let r = try rig()
        try await r.connection.signIn(server: server, email: "acc-a@example.test", password: "correct horse battery")
        let key = try XCTUnwrap(r.connection.workspace?.key)
        deleteAnswer = (422, Data(#"{"detail":"Validation failed: secret internals","code":"validation_error","errors":[{"in":"body","field":"password","code":"password_incorrect","message":"raw"}]}"#.utf8))
        do {
            try await r.connection.deleteAccount(password: "nope")
            XCTFail("must throw")
        } catch {
            XCTAssertEqual((error as? LocalizedError)?.errorDescription, L10n.BeanLog.passwordWrong)
        }
        XCTAssertEqual(r.connection.workspace?.key, key)
        XCTAssertNotNil(r.credentials.load(key))
        XCTAssertEqual(storeDirs(r.base), [key.directoryName])
        XCTAssertEqual(r.registry.known.count, 1)
    }

    func testOfflineDeletionDeletesNothing() async throws {
        let r = try rig()
        try await r.connection.signIn(server: server, email: "acc-a@example.test", password: "correct horse battery")
        let key = try XCTUnwrap(r.connection.workspace?.key)
        r.transport.handler = { _ in throw BLError.network("The Internet connection appears to be offline.") }
        do {
            try await r.connection.deleteAccount(password: "correct horse battery")
            XCTFail("must throw")
        } catch {
            let text = (error as? LocalizedError)?.errorDescription ?? ""
            XCTAssertEqual(text, L10n.BeanLog.networkDown)
            XCTAssertFalse(text.contains("Internet connection appears"), "no raw system text")
        }
        XCTAssertNotNil(r.connection.workspace)
        XCTAssertNotNil(r.credentials.load(key))
        XCTAssertEqual(storeDirs(r.base), [key.directoryName])
    }

    func testDeletingOneAccountLeavesAnotherAccountsStoreAlone() async throws {
        let r = try rig()
        try await r.connection.signIn(server: server, email: "acc-a@example.test", password: "correct horse battery")
        let a = try XCTUnwrap(r.connection.workspace?.key)
        nextAccount = "acc-b"
        try await r.connection.signIn(server: server, email: "acc-b@example.test", password: "correct horse battery")   // account switch
        let b = try XCTUnwrap(r.connection.workspace?.key)
        XCTAssertNotEqual(a, b)
        XCTAssertEqual(storeDirs(r.base), [a.directoryName, b.directoryName].sorted())

        try await r.connection.deleteAccount(password: "correct horse battery")

        XCTAssertEqual(storeDirs(r.base), [a.directoryName], "account A's store (and its unsent operations) is untouched")
        XCTAssertEqual(r.registry.known.map(\.key), [a])
    }

    // MARK: Feedback and recovery

    func testFeedbackSendsOnlyTheContractFields() async throws {
        let r = try rig()
        try await r.connection.signIn(server: server, email: "acc-a@example.test", password: "correct horse battery")
        let api = try XCTUnwrap(r.connection.workspace?.api as? BLAPI)
        let receipt = try await api.submitFeedback(kind: "idea", message: "Tambah timer bloom", appVersion: "1.0+1", platform: "iOS 17.4")
        XCTAssertEqual(receipt.id, "0123456789abcdef")
        let req = try XCTUnwrap(r.transport.requests.last { $0.url?.path == "/api/v1/feedback" })
        let body = try XCTUnwrap(try JSONSerialization.jsonObject(with: XCTUnwrap(req.httpBody)) as? [String: String])
        XCTAssertEqual(Set(body.keys), ["kind", "message", "app", "app_version", "platform"])
        XCTAssertEqual(body["app"], "ios")
        XCTAssertEqual(body["kind"], "idea")
    }

    func testRecoveryRedeemWireShapeAndErrors() async throws {
        let r = try rig()
        try await r.connection.redeemRecovery(server: server, token: " blrc_abc \n", newPassword: "a brand new long password")
        let req = try XCTUnwrap(r.transport.requests.last)
        XCTAssertEqual(req.url?.path, "/api/v1/auth/recovery/redeem")
        XCTAssertEqual(req.value(forHTTPHeaderField: "X-BeanLog-CSRF"), "1", "public endpoint needs the CSRF header")
        XCTAssertNil(req.value(forHTTPHeaderField: "Authorization"))
        XCTAssertEqual(try JSONSerialization.jsonObject(with: XCTUnwrap(req.httpBody)) as? [String: String],
                       ["token": "blrc_abc", "new_password": "a brand new long password"])

        r.transport.handler = { _ in (403, Data(#"{"detail":"Recovery code is not valid.","code":"recovery_invalid"}"#.utf8)) }
        do { try await r.connection.redeemRecovery(server: server, token: "blrc_x", newPassword: "a brand new long password"); XCTFail() }
        catch { XCTAssertEqual((error as? LocalizedError)?.errorDescription, L10n.BeanLog.recoveryInvalid) }

        r.transport.handler = { _ in (422, Data(#"{"detail":"x","code":"validation_error","errors":[{"in":"body","field":"new_password","code":"password_too_short","message":"m"}]}"#.utf8)) }
        do { try await r.connection.redeemRecovery(server: server, token: "blrc_x", newPassword: "short"); XCTFail() }
        catch { XCTAssertEqual((error as? LocalizedError)?.errorDescription, L10n.BeanLog.passwordTooShort) }
    }

    /// A Keychain that refuses to store the session at sign-in (BB-T3: seen on a simulator build without entitlements).
    private struct RefusingCredentialStore: BLCredentialStoring {
        let status: OSStatus
        func load(_ key: WorkspaceKey) -> BLTokens? { nil }
        func save(_ tokens: BLTokens, for key: WorkspaceKey) throws { throw BLKeychainStore.KeychainError.status(status) }
        func delete(_ key: WorkspaceKey) {}
    }

    /// Drives `BeanLogConnection.signIn` (the path behind the form) with a refusing Keychain: the text the form shows is
    /// our own, and the phone stays signed out: no workspace, no registry entry, no stored tokens, and the new server
    /// session is ended again.
    func testKeychainFailureAtSignInShowsOurWordingAndLeavesSignedOut() async throws {
        let cases: [(OSStatus, String)] = [
            (-34018, L10n.BeanLog.keychainFailed),     // errSecMissingEntitlement (the simulator build without signing)
            (-25293, L10n.BeanLog.keychainFailed),     // errSecAuthFailed
            (-25308, L10n.BeanLog.keychainLocked),     // errSecInteractionNotAllowed: locked, so "unlock" is the right advice
        ]
        for (status, expected) in cases {
            let defaults = UserDefaults(suiteName: "BetaAccountTests-kc-\(UUID().uuidString)")!
            let base = FileManager.default.temporaryDirectory.appendingPathComponent("bb-beta-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
            addTeardownBlock { try? FileManager.default.removeItem(at: base) }
            let transport = StubTransport { [unowned self] req in
                switch (req.httpMethod ?? "", req.url!.path) {
                case ("POST", "/api/v1/auth/login"): return (200, self.login(account: "acc-kc", workspace: "ws-acc-kc"))
                case ("POST", "/api/v1/auth/logout"): return (204, Data())
                default: return (503, Data())
                }
            }
            let registry = WorkspaceRegistry(defaults: defaults)
            let connection = BeanLogConnection(registry: registry, credentials: RefusingCredentialStore(status: status),
                                               transport: transport, storeBase: base, restore: false)
            do {
                try await connection.signIn(server: server, email: "acc-kc@example.test", password: "correct horse battery")
                XCTFail("sign-in must fail when the Keychain refuses the session (status \(status))")
            } catch {
                let shown = L10n.BeanLog.shown(error)
                XCTAssertEqual(shown, expected, "status \(status)")
                XCTAssertFalse(shown.contains("operation couldn"), shown)
                XCTAssertFalse(shown.contains("BLKeychainStore"), shown)
                XCTAssertFalse(shown.contains(String(status)), "no raw status code shown")
                if status != -25308 { XCTAssertFalse(shown.contains("Buka kunci"), "unlocking would not help: \(shown)") }
            }
            XCTAssertNil(connection.workspace, "still signed out (status \(status))")
            XCTAssertNil(registry.active)
            XCTAssertTrue(registry.known.isEmpty, "no saved account was created")
            XCTAssertTrue(transport.requests.contains { $0.url?.path == "/api/v1/auth/logout" && $0.httpMethod == "POST" },
                          "the server session that was just opened is ended again")
        }
    }

    // MARK: Export errors and late writes (final contract)

    func testExportBusyAndTooLargeHaveActionableLocalizedMessages() async throws {
        let r = try rig()
        try await r.connection.signIn(server: server, email: "acc-a@example.test", password: "correct horse battery")
        let api = try XCTUnwrap(r.connection.workspace?.api as? BLAPI)

        r.transport.handler = { _ in (503, Data(#"{"detail":"Too many exports running","code":"export_busy"}"#.utf8)) }
        do { _ = try await api.exportAccount(); XCTFail() }
        catch {
            XCTAssertEqual((error as? LocalizedError)?.errorDescription, L10n.BeanLog.exportBusy)
            XCTAssertNotEqual(error as? BLError, BLError.unavailable(retryAfter: nil), "export_busy is not 'offline'")
        }
        r.transport.handler = { _ in (413, Data(#"{"detail":"Export too large","code":"export_too_large"}"#.utf8)) }
        do { _ = try await api.exportAccount(); XCTFail() }
        catch { XCTAssertEqual((error as? LocalizedError)?.errorDescription, L10n.BeanLog.exportTooLarge) }
        r.transport.handler = { _ in (429, Data(#"{"detail":"x","code":"too_many_attempts"}"#.utf8)) }
        do { _ = try await api.exportAccount(); XCTFail() }
        catch { XCTAssertEqual((error as? LocalizedError)?.errorDescription, L10n.BeanLog.throttled) }
        // Other 503s still mean "unreachable / busy" for sync.
        XCTAssertEqual(BLError.unavailable(retryAfter: 3).errorDescription, L10n.BeanLog.offline)
    }

    func testSessionInvalidDuringDeletionEndsTheSessionAndKeepsLocalData() async throws {
        let r = try rig()
        try await r.connection.signIn(server: server, email: "acc-a@example.test", password: "correct horse battery")
        let key = try XCTUnwrap(r.connection.workspace?.key)
        deleteAnswer = (401, Data(#"{"detail":"Session is not valid.","code":"session_invalid"}"#.utf8))
        do { try await r.connection.deleteAccount(password: "correct horse battery"); XCTFail() }
        catch { XCTAssertEqual((error as? LocalizedError)?.errorDescription, L10n.BeanLog.sessionEnded) }
        // Nothing was confirmed deleted, so the phone's store and its queue stay.
        XCTAssertEqual(storeDirs(r.base), [key.directoryName])
        XCTAssertEqual(r.registry.known.count, 1)
    }

    // MARK: Wording

    func testUserFacingErrorsNeverShowServerDetailOrCodes() {
        let samples: [BLError] = [
            .http(status: 500, code: "internal_error", detail: "Traceback (most recent call last): sqlite3.OperationalError"),
            .http(status: 400, code: "weird_code_xyz", detail: "SELECT * FROM users"),
            .http(status: 403, code: "invite_invalid", detail: "Invite abc123 not found"),
            .network("The operation couldn't be completed. (NSURLErrorDomain error -1009.)"),
            .invalidOperations(indices: [0], code: "validation_error", detail: "operations[0].payload.dose_mg: too small"),
        ]
        for e in samples {
            let text = e.errorDescription ?? ""
            XCTAssertFalse(text.isEmpty)
            for leak in ["Traceback", "sqlite", "SELECT", "weird_code", "abc123", "NSURLError", "operations[0]", "internal_error", "validation_error"] {
                XCTAssertFalse(text.contains(leak), "\(e) leaked \(leak): \(text)")
            }
        }
        XCTAssertEqual(BLError.http(status: 403, code: "invite_invalid", detail: nil).errorDescription, L10n.BeanLog.inviteInvalid)
        XCTAssertEqual(BLError.http(status: 503, code: nil, detail: nil).errorDescription, L10n.BeanLog.serverTrouble)
    }

    func testPrivacyURLMustBeHTTPS() {
        final class B: Bundle, @unchecked Sendable {
            var value: String?
            override func object(forInfoDictionaryKey key: String) -> Any? { key == "BLPrivacyURL" ? value : nil }
        }
        let b = B()
        b.value = "https://example.test/privacy"; XCTAssertEqual(BetaConfig.privacyURL(b)?.absoluteString, "https://example.test/privacy")
        b.value = "http://example.test/privacy"; XCTAssertNil(BetaConfig.privacyURL(b))
        b.value = ""; XCTAssertNil(BetaConfig.privacyURL(b))
        b.value = "$(BEANLOG_PRIVACY_URL)"; XCTAssertNil(BetaConfig.privacyURL(b))
        b.value = "javascript:alert(1)"; XCTAssertNil(BetaConfig.privacyURL(b))
    }
}
