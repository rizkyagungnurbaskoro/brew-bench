import SwiftUI
import SwiftData

import BrewShared
@MainActor
struct AccountView: View {
    @EnvironmentObject private var app: AppState
    @EnvironmentObject private var sync: SyncService
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context

    @State private var email = ""
    @State private var password = ""
    @State private var register = false
    @State private var busy = false
    @State private var error: String?
    @State private var confirmDelete = false
    @State private var exportURL: URL?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    Text("Akun").font(.nbTitle).foregroundStyle(NB.ink)
                    Spacer()
                    Button("Tutup") { dismiss() }.buttonStyle(.nb)
                }

                NBCard {
                    NBLabel("Nama di sapaan")
                    TextField("Nama lo", text: $app.displayName)
                        .padding(12).nbBox(NB.surface2, radius: 12, shadow: 2).padding(.trailing, 2)
                }

                NBCard(fill: NB.blue) {
                    NBLabel("Alamat server")
                    TextField("http://192.168.1.10:8080", text: $app.serverURL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                        .padding(12).nbBox(NB.surface, radius: 12, shadow: 2).padding(.trailing, 2)
                    Text("Data tetap tersimpan di HP walau server mati. Server hanya dipakai untuk sinkron antar perangkat.")
                        .font(.nbSmall).foregroundStyle(NB.ink)
                }

                if app.isLoggedIn { loggedIn } else { loggedOut }

                if let error {
                    Text(error).font(.nbBody).foregroundStyle(NB.ink)
                        .padding(12).frame(maxWidth: .infinity, alignment: .leading)
                        .nbBox(NB.pink, radius: 12, shadow: 2).padding(.trailing, 2)
                }

                NBCard {
                    Text("Data lo").font(.nbH3).foregroundStyle(NB.ink)
                    if let exportURL {
                        ShareLink(item: exportURL) { Text("Bagikan file cadangan") }
                            .buttonStyle(.nb)
                    } else {
                        Button("Siapkan cadangan JSON") { exportURL = makeExport() }
                            .buttonStyle(.nb)
                    }
                    Text("Berisi bean, jurnal, dan favorit. Simpan di iCloud Drive atau kirim ke diri sendiri.")
                        .font(.nbSmall).foregroundStyle(NB.muted)
                }
            }
            .padding(20)
        }
        .background(NB.yellow.ignoresSafeArea())
    }

    private var loggedOut: some View {
        NBCard {
            Text(register ? "Buat akun" : "Masuk").font(.nbH3).foregroundStyle(NB.ink)
            TextField("Email", text: $email)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .keyboardType(.emailAddress)
                .textContentType(.username)
                .padding(12).nbBox(NB.surface2, radius: 12, shadow: 2).padding(.trailing, 2)
            SecureField("Password, minimal 8 karakter", text: $password)
                .textContentType(register ? .newPassword : .password)
                .padding(12).nbBox(NB.surface2, radius: 12, shadow: 2).padding(.trailing, 2)
            Button { submit() } label: {
                Text(busy ? "Tunggu..." : (register ? "Daftar" : "Masuk")).frame(maxWidth: .infinity)
            }
            .buttonStyle(NBButtonStyle(fill: NB.lime, radius: 14, minHeight: 52))
            .disabled(busy || email.isEmpty || password.count < 8)
            Button(register ? "Sudah punya akun? Masuk" : "Belum punya akun? Daftar") { register.toggle(); error = nil }
                .font(.system(size: 14, weight: .bold)).foregroundStyle(NB.ink)
        }
    }

    private var loggedIn: some View {
        NBCard(fill: NB.green) {
            Text("Tersambung").font(.nbH3).foregroundStyle(NB.ink)
            Text(app.userEmail ?? "").font(.nbMono(13, weight: .regular)).foregroundStyle(NB.ink)
            Text(syncLine).font(.nbSmall).foregroundStyle(NB.ink)
            HStack(spacing: 10) {
                Button(sync.isSyncing ? "Sinkron..." : "Sinkron sekarang") { Task { await sync.sync() } }
                    .buttonStyle(NBButtonStyle(fill: NB.surface, radius: 12, minHeight: 44))
                    .disabled(sync.isSyncing)
                Button("Keluar") { Task { await sync.logout() } }
                    .buttonStyle(NBButtonStyle(fill: NB.surface, radius: 12, minHeight: 44))
            }
            if confirmDelete {
                Text("Akun dan semua data di server dihapus permanen. Data di HP ini tetap ada.")
                    .font(.nbSmall).foregroundStyle(NB.ink)
                HStack(spacing: 10) {
                    Button("Ya, hapus akun") { deleteAccount() }
                        .buttonStyle(NBButtonStyle(fill: NB.pink, radius: 12, minHeight: 44))
                    Button("Batal") { confirmDelete = false }
                        .buttonStyle(NBButtonStyle(fill: NB.surface, radius: 12, minHeight: 44))
                }
            } else {
                Button("Hapus akun") { confirmDelete = true }
                    .font(.system(size: 14, weight: .bold)).foregroundStyle(NB.ink)
            }
        }
    }

    private var syncLine: String {
        if !sync.status.isEmpty { return sync.status }
        if let d = app.lastSync { return "Sinkron terakhir " + d.formatted(.relative(presentation: .named)) }
        return "Belum pernah sinkron"
    }

    private func submit() {
        busy = true
        error = nil
        Task {
            let result = await sync.authenticate(register: register, email: email.trimmingCharacters(in: .whitespaces), password: password)
            busy = false
            if let result { error = result } else { password = "" }
        }
    }

    private func deleteAccount() {
        Task {
            if let result = await sync.deleteAccount() { error = result }
            confirmDelete = false
        }
    }

    /// Cadangan lokal dari semua data yang belum dihapus.
    private func makeExport() -> URL? {
        let beans = ((try? context.fetch(FetchDescriptor<Bean>())) ?? []).filter { $0.deletedAt == nil }.map { $0.toDTO() }
        let brews = ((try? context.fetch(FetchDescriptor<Brew>())) ?? []).filter { $0.deletedAt == nil }.map { $0.toDTO() }
        let favs = ((try? context.fetch(FetchDescriptor<FavoriteRecipe>())) ?? []).filter { $0.isFavorite }.map { $0.toDTO() }
        struct Backup: Encodable {
            let app = "BrewBench"
            let exportedAt = Date()
            let beans: [BeanDTO]
            let brews: [BrewDTO]
            let favorites: [FavoriteDTO]
        }
        let encoder = BrewJSON.makeEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(Backup(beans: beans, brews: brews, favorites: favs)) else { return nil }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("brewbench-backup.json")
        do { try data.write(to: url, options: .atomic); return url } catch { return nil }
    }
}
