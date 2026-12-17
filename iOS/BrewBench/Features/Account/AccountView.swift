import SwiftUI
import SwiftData

import BrewShared
@MainActor
struct AccountView: View {
    @EnvironmentObject private var app: AppState
    @EnvironmentObject private var sync: SyncService
    @EnvironmentObject private var gearStore: GearStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context

    @State private var email = ""
    @State private var password = ""
    @State private var register = false
    @State private var busy = false
    @State private var error: String?
    @State private var confirmDelete = false
    @State private var exportURL: URL?
    @State private var editGear = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: NBSpace.section) {
                HStack {
                    Text("Akun").font(.nbTitle).foregroundStyle(NB.ink)
                    Spacer()
                    Button { dismiss() } label: { Label("Tutup", systemImage: "xmark") }.buttonStyle(.nb)
                        .accessibilityIdentifier("account.close")
                }

                NBCard {
                    NBSectionHeader(title: "Nama di sapaan", systemName: "person.fill", fill: NB.yellow, compact: true)
                    TextField("Nama lo", text: $app.displayName)
                        .nbField(NB.surface2)
                }

                gearCard

                BeanLogAccountCard()

                BetaAccountCard()

                // The old local-server sync is not part of a beta build (fixed BeanLog server only).
                if !BetaConfig.isBeta {
                    NBCard(fill: NB.blue) {
                        NBSectionHeader(title: "Alamat server", systemName: "server.rack", fill: NB.surface, compact: true)
                        TextField("http://192.168.1.10:8080", text: $app.serverURL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .keyboardType(.URL)
                            .nbField(NB.surface)
                        Text("Data tetap tersimpan di HP walau server mati. Server hanya dipakai untuk sinkron antar perangkat.")
                            .font(.nbSmall).foregroundStyle(NB.ink)
                    }

                    if app.isLoggedIn { loggedIn } else { loggedOut }

                    if let error {
                        Label(error, systemImage: "exclamationmark.triangle.fill").font(.nbBody).foregroundStyle(NB.ink)
                            .nbInset(NB.pink)
                    }

                }

                NBCard {
                    NBSectionHeader(title: "Data lo", systemName: "externaldrive.fill", fill: NB.lime, compact: true)
                    if let exportURL {
                        ShareLink(item: exportURL) { Label("Bagikan file cadangan", systemImage: "square.and.arrow.up") }
                            .buttonStyle(.nb)
                    } else {
                        Button { exportURL = makeExport() } label: { Label("Siapkan cadangan JSON", systemImage: "doc.badge.plus") }
                            .buttonStyle(.nb)
                    }
                    Text("Berisi bean, jurnal, dan favorit. Simpan di iCloud Drive atau kirim ke diri sendiri.")
                        .font(.nbSmall).foregroundStyle(NB.muted)
                }
            }
            .nbSheetPage()
        }
        .background(NB.yellow.ignoresSafeArea())
        .nbTypeCap()
        .sheet(isPresented: $editGear) { GearShelfView() }
    }

    private var gearCard: some View {
        let g = gearStore.gear
        return NBCard {
            NBSectionHeader(title: "Peralatan", systemName: "wrench.and.screwdriver.fill", fill: NB.orange, compact: true)
            VStack(alignment: .leading, spacing: NBSpace.s) {
                gearRow(.grinder, "Grinder", "\(g.grinder.name) · \(g.grinder.clicksPerRotation) klik/putaran")
                gearRow(.v60(), "V60", "\(g.v60Size.rawValue) · \(g.v60Material.title)" + (g.hasSwitch ? " · Switch \(g.switchSize.rawValue)" : ""))
                gearRow(.scale, "Timbangan", (g.scaleHasTimer ? "Dengan timer" : "Tanpa timer") + " · \(g.scaleResolution.title)")
                gearRow(.kettle(tempControl: g.kettleTempControl), "Kettle", [g.kettleGooseneck ? "Leher angsa" : "Biasa", g.kettleTempControl ? "atur suhu" : "tanpa atur suhu"].joined(separator: " · "))
                gearRow(.espressoCup, "Espresso", (g.hasEspressoMachine ? (g.espressoMachine.isEmpty ? "Mesin ada" : g.espressoMachine) : "Belum ada mesin") + " · basket \(g.basketSize) g")
            }
            Button { editGear = true } label: { Label("Buka rak alat", systemImage: "wrench.and.screwdriver") }
                .buttonStyle(.nb)
        }
    }

    private func gearRow(_ art: NBArtKind, _ title: String, _ value: String) -> some View {
        HStack(alignment: .center, spacing: NBSpace.s) {
            NBArtBadge(kind: art, fill: NB.surface2, size: 36)
            VStack(alignment: .leading, spacing: NBSpace.xxs) {
                NBLabel(title)
                Text(value).font(.nbSmall).foregroundStyle(NB.ink).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var loggedOut: some View {
        NBCard {
            NBSectionHeader(title: register ? "Buat akun" : "Masuk", systemName: "person.crop.circle.fill", fill: NB.lime, compact: true)
            TextField("Email", text: $email)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .keyboardType(.emailAddress)
                .textContentType(.username)
                .nbField(NB.surface2)
            SecureField("Password, minimal 8 karakter", text: $password)
                .textContentType(register ? .newPassword : .password)
                .nbField(NB.surface2)
            Button { submit() } label: {
                Label(busy ? "Tunggu..." : (register ? "Daftar" : "Masuk"), systemImage: "arrow.right.circle.fill").frame(maxWidth: .infinity)
            }
            .buttonStyle(NBButtonStyle(fill: NB.lime, radius: NBRadius.md, minHeight: 52))
            .disabled(busy || email.isEmpty || password.count < 8)
            Button { register.toggle(); error = nil } label: {
                Label(register ? "Sudah punya akun? Masuk" : "Belum punya akun? Daftar", systemImage: "arrow.left.arrow.right")
            }
            .font(.nbStrong).foregroundStyle(NB.ink).frame(minHeight: 44)
        }
    }

    private var loggedIn: some View {
        NBCard(fill: NB.green) {
            NBSectionHeader(title: "Tersambung", systemName: "checkmark.icloud.fill", fill: NB.surface, compact: true)
            Text(app.userEmail ?? "").font(.nbMonoBody).foregroundStyle(NB.ink)
            Text(syncLine).font(.nbSmall).foregroundStyle(NB.ink)
            FlowLayout(spacing: NBSpace.item) {
                Button { Task { await sync.sync() } } label: { Label(sync.isSyncing ? "Sinkron..." : "Sinkron sekarang", systemImage: "arrow.triangle.2.circlepath") }
                    .buttonStyle(NBButtonStyle(fill: NB.surface, radius: NBRadius.md, minHeight: 44))
                    .disabled(sync.isSyncing)
                Button { Task { await sync.logout() } } label: { Label("Keluar", systemImage: "rectangle.portrait.and.arrow.right") }
                    .buttonStyle(NBButtonStyle(fill: NB.surface, radius: NBRadius.md, minHeight: 44))
            }
            if confirmDelete {
                Text("Akun dan semua data di server dihapus permanen. Data di HP ini tetap ada.")
                    .font(.nbSmall).foregroundStyle(NB.ink)
                FlowLayout(spacing: NBSpace.item) {
                    Button { deleteAccount() } label: { Label("Ya, hapus akun", systemImage: "trash.fill") }
                        .buttonStyle(NBButtonStyle(fill: NB.pink, radius: NBRadius.md, minHeight: 44))
                    Button { confirmDelete = false } label: { Label("Batal", systemImage: "xmark") }
                        .buttonStyle(NBButtonStyle(fill: NB.surface, radius: NBRadius.md, minHeight: 44))
                }
            } else {
                Button { confirmDelete = true } label: { Label("Hapus akun", systemImage: "trash") }
                    .buttonStyle(NBButtonStyle(fill: NB.surface, radius: NBRadius.md, minHeight: 44))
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
