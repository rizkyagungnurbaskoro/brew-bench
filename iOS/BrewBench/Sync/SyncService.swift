import Foundation
import SwiftData
import BrewShared

/// Sinkron offline-first: semua data tersimpan lokal dulu, perubahan ditandai `needsSync`
/// lalu dikirim ke server. Konflik diselesaikan last-write-wins berdasarkan `updatedAt`.
@MainActor
final class SyncService: ObservableObject {
    @Published var status: String = ""
    @Published var isSyncing = false

    private var context: ModelContext?
    private weak var app: AppState?
    private weak var engineStore: EngineStore?
    private var pending: Task<Void, Never>?

    func attach(context: ModelContext, app: AppState, engineStore: EngineStore) {
        self.context = context
        self.app = app
        self.engineStore = engineStore
    }

    /// Tunda sebentar supaya beberapa perubahan beruntun jadi satu sync.
    func scheduleSync() {
        pending?.cancel()
        pending = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            if Task.isCancelled { return }
            await self?.syncIfPossible()
        }
    }

    func syncIfPossible() async {
        guard let app, app.isLoggedIn else { return }
        await sync()
    }

    func refreshEngine() async {
        // BeanLog-connected mode never runs a downloaded engine (bundled engine.js only).
        guard let app, let engineStore, !engineStore.bundledOnly else { return }
        let client = APIClient(baseURL: app.serverURL, token: app.token)
        if let dto: EngineDTO = try? await client.get("engine") {
            engineStore.adopt(script: dto.script)
        }
    }

    func sync() async {
        guard let context, let app, let token = app.token, !isSyncing else { return }
        isSyncing = true
        defer { isSyncing = false }
        let client = APIClient(baseURL: app.serverURL, token: token)

        do {
            let dirtyBeans = try context.fetch(FetchDescriptor<Bean>(predicate: #Predicate<Bean> { $0.needsSync == true }))
            let dirtyBrews = try context.fetch(FetchDescriptor<Brew>(predicate: #Predicate<Brew> { $0.needsSync == true }))
            let dirtyFavs = try context.fetch(FetchDescriptor<FavoriteRecipe>(predicate: #Predicate<FavoriteRecipe> { $0.needsSync == true }))

            let sentBeans = dirtyBeans.map { ($0.id, $0.updatedAt) }
            let sentBrews = dirtyBrews.map { ($0.id, $0.updatedAt) }
            let sentFavs = dirtyFavs.map { ($0.recipeID, $0.updatedAt) }

            let request = SyncRequest(since: app.lastSync,
                                      beans: dirtyBeans.map { $0.toDTO() },
                                      brews: dirtyBrews.map { $0.toDTO() },
                                      favorites: dirtyFavs.map { $0.toDTO() })
            let response: SyncResponse = try await client.post("sync", body: request)

            try merge(response, sentBeans: sentBeans, sentBrews: sentBrews, sentFavs: sentFavs, in: context)
            app.lastSync = response.serverTime
            status = "Tersinkron \(Date().formatted(date: .omitted, time: .shortened))"
        } catch let error as APIError {
            if case .unauthorized = error { app.clearSession() }
            status = error.localizedDescription
        } catch {
            status = "Sync gagal: \(error.localizedDescription)"
        }
    }

    /// Terapkan balasan server ke database lokal.
    func merge(_ response: SyncResponse, sentBeans: [(UUID, Date)], sentBrews: [(UUID, Date)], sentFavs: [(String, Date)], in context: ModelContext) throws {
        // Yang barusan dikirim dan belum diubah lagi sudah aman di server.
        for (id, sentAt) in sentBeans {
            if let local = try context.fetch(FetchDescriptor<Bean>(predicate: #Predicate<Bean> { $0.id == id })).first, local.updatedAt == sentAt {
                local.needsSync = false
            }
        }
        for (id, sentAt) in sentBrews {
            if let local = try context.fetch(FetchDescriptor<Brew>(predicate: #Predicate<Brew> { $0.id == id })).first, local.updatedAt == sentAt {
                local.needsSync = false
            }
        }
        for (key, sentAt) in sentFavs {
            if let local = try context.fetch(FetchDescriptor<FavoriteRecipe>(predicate: #Predicate<FavoriteRecipe> { $0.recipeID == key })).first, local.updatedAt == sentAt {
                local.needsSync = false
            }
        }

        for dto in response.beans {
            let id = dto.id
            if let local = try context.fetch(FetchDescriptor<Bean>(predicate: #Predicate<Bean> { $0.id == id })).first {
                if dto.updatedAt > local.updatedAt { local.apply(dto) }
            } else {
                context.insert(Bean(dto: dto))
            }
        }
        for dto in response.brews {
            let id = dto.id
            if let local = try context.fetch(FetchDescriptor<Brew>(predicate: #Predicate<Brew> { $0.id == id })).first {
                if dto.updatedAt > local.updatedAt { local.apply(dto) }
            } else {
                context.insert(Brew(dto: dto))
            }
        }
        for dto in response.favorites {
            let key = dto.recipeID
            if let local = try context.fetch(FetchDescriptor<FavoriteRecipe>(predicate: #Predicate<FavoriteRecipe> { $0.recipeID == key })).first {
                if dto.updatedAt > local.updatedAt {
                    local.isFavorite = dto.isFavorite
                    local.updatedAt = dto.updatedAt
                    local.needsSync = false
                }
            } else {
                let fav = FavoriteRecipe(recipeID: key, isFavorite: dto.isFavorite)
                fav.updatedAt = dto.updatedAt
                fav.needsSync = false
                context.insert(fav)
            }
        }
        try context.save()
    }

    // MARK: Akun

    func authenticate(register: Bool, email: String, password: String) async -> String? {
        guard let app else { return "App belum siap" }
        let client = APIClient(baseURL: app.serverURL, token: nil)
        do {
            let res: AuthResponse = try await client.post(register ? "auth/register" : "auth/login",
                                                          body: AuthRequest(email: email, password: password))
            app.setSession(token: res.token, email: res.user.email)
            // Login baru: tandai semua data lokal supaya naik ke server, lalu tarik semuanya.
            markEverythingDirty()
            app.lastSync = nil
            await sync()
            await refreshEngine()
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    func logout() async {
        guard let app else { return }
        let client = APIClient(baseURL: app.serverURL, token: app.token)
        try? await client.send("POST", "auth/logout")
        app.clearSession()
        status = ""
    }

    func deleteAccount() async -> String? {
        guard let app else { return "App belum siap" }
        let client = APIClient(baseURL: app.serverURL, token: app.token)
        do {
            try await client.send("DELETE", "me")
            app.clearSession()
            status = ""
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    private func markEverythingDirty() {
        guard let context else { return }
        for b in (try? context.fetch(FetchDescriptor<Bean>())) ?? [] { b.needsSync = true }
        for b in (try? context.fetch(FetchDescriptor<Brew>())) ?? [] { b.needsSync = true }
        for f in (try? context.fetch(FetchDescriptor<FavoriteRecipe>())) ?? [] { f.needsSync = true }
        try? context.save()
    }
}
