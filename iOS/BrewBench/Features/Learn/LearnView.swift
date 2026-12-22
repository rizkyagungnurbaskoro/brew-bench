import SwiftUI

@MainActor
struct LearnView: View {
    @EnvironmentObject private var engineStore: EngineStore
    @State private var section: Section = .basics

    enum Section: Hashable { case basics, principles, ratio, tech }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: NBSpace.section) {
                    NBHeader(kicker: "Referensi", title: "Belajar")
                    NBSegment(options: [(value: Section.basics, title: "Dasar"), (value: Section.principles, title: "Prinsip"),
                                        (value: Section.ratio, title: "Rasio"), (value: Section.tech, title: "Teknik")], selection: $section)
                    if let learn = engineStore.learn {
                        switch section {
                        case .basics: BasicsSection()
                        case .principles: PrinciplesSection(learn: learn)
                        case .ratio: RatioSection(learn: learn)
                        case .tech: TechSection(learn: learn)
                        }
                    } else {
                        Text("Konten belajar gagal dimuat.").font(.nbBody).foregroundStyle(NB.muted)
                    }
                }
                .nbPage()
            }
            .nbScreen()
            .toolbar(.hidden, for: .navigationBar)
        }
    }
}

/// Penjelasan singkat untuk pemula, plus pintu masuk mode belajar espresso (sengaja di bawah, V60 tetap utama).
@MainActor
private struct BasicsSection: View {
    @EnvironmentObject private var router: Router

    var body: some View {
        VStack(alignment: .leading, spacing: NBSpace.section) {
            Text("Lima hal yang menjelaskan hampir semua rasa di cangkir. Baca sekali, lalu pakai saran di jurnal.")
                .font(.nbBody).foregroundStyle(NB.muted)
            ForEach(ExplainerTopic.allCases) { ExplainerCard(topic: $0) }
            NBCard(fill: BrewMethod.espresso.color) {
                NBSectionHeader(title: "Belajar espresso", systemName: "graduationcap.fill", fill: NB.surface, compact: true)
                Text("Mode terpandu: atur dosis dan target, jalankan timer shot, catat hasil, dan dapat saran giling berikutnya.")
                    .font(.nbBody).foregroundStyle(NB.ink).fixedSize(horizontal: false, vertical: true)
                Button { router.espressoLab = ActiveBrew(recipeID: "espModern") } label: {
                    Label("Dial in espresso", systemImage: "play.fill")
                }
                .buttonStyle(NBButtonStyle(fill: NB.surface))
            }
        }
    }
}

@MainActor
private struct PrinciplesSection: View {
    let learn: LearnContent
    @State private var kind = "v60"

    var body: some View {
        VStack(alignment: .leading, spacing: NBSpace.section) {
            NBSegment(options: [(value: "v60", title: "V60 dan Switch"), (value: "esp", title: "Espresso")], selection: $kind,
                      accent: kind == "v60" ? BrewMethod.v60.color : BrewMethod.espresso.color)
            NBCard(fill: NB.blue) {
                NBSectionHeader(title: "Satu aturan", systemName: "exclamationmark", fill: NB.yellow, compact: true)
                Text("Ubah satu hal per seduhan. Kalau dua diubah sekaligus, lo nggak tahu mana yang bekerja.")
                    .font(.nbBody).foregroundStyle(NB.ink)
            }
            NBSectionHeader(title: "Tuas yang bisa lo putar", systemName: "slider.horizontal.3", fill: NB.orange).padding(.top, NBSpace.xs)
            ForEach(learn.knobs[kind] ?? [], id: \.self) { k in
                NBCard {
                    NBSectionHeader(title: k.k, systemName: "arrow.up.arrow.down", fill: NB.surface2, compact: true)
                    if k.a.count >= 2 { direction(k.a, NB.yellow) }
                    if k.b.count >= 2 { direction(k.b, NB.blue) }
                    Text(k.tip).font(.nbSmall).foregroundStyle(NB.muted)
                }
            }
            NBSectionHeader(title: "Diagnosa rasa", systemName: "stethoscope", fill: NB.pink).padding(.top, NBSpace.xs)
            ForEach(learn.diag[kind] ?? [], id: \.self) { d in
                NBCard {
                    NBSectionHeader(title: d.label, systemName: "drop.fill", fill: NB.pink, compact: true)
                    Text(d.diag).font(.nbBody).foregroundStyle(NB.ink)
                    NBLabel("Kemungkinan penyebab")
                    ForEach(d.causes, id: \.self) { Label($0, systemImage: "questionmark.circle").font(.nbSmall).foregroundStyle(NB.muted) }
                    NBLabel("Coba ini")
                    ForEach(d.fixes, id: \.self) { Label($0, systemImage: "checkmark.circle").font(.nbSmall).foregroundStyle(NB.ink) }
                }
            }
            NBSectionHeader(title: "Kebiasaan yang bikin beda", systemName: "checkmark.seal.fill", fill: NB.green).padding(.top, NBSpace.xs)
            NBCard(fill: NB.green) {
                ForEach(learn.habits[kind] ?? [], id: \.self) { Label($0, systemImage: "checkmark").font(.nbBody).foregroundStyle(NB.ink) }
            }
            ClickCalculator()
        }
    }

    private func direction(_ pair: [String], _ fill: Color) -> some View {
        VStack(alignment: .leading, spacing: NBSpace.xxs) {
            Text(pair[0]).font(.nbStrong).foregroundStyle(NB.ink)
            Text(pair[1]).font(.nbSmall).foregroundStyle(NB.ink)
        }
        .nbInset(fill)
    }
}

/// Konversi klik ke putaran sesuai grinder di peralatan.
@MainActor
private struct ClickCalculator: View {
    @EnvironmentObject private var gearStore: GearStore
    @State private var clicks = 108

    private var grinder: Grinder { gearStore.gear.grinder }

    var body: some View {
        NBCard(fill: NB.yellow) {
            HStack(spacing: NBSpace.s) {
                NBArtBadge(kind: .grinder, fill: NB.surface, size: 40)
                Text("Kalkulator klik \(grinder.label)").font(.nbH3).foregroundStyle(NB.ink)
            }
            Text("Satu putaran penuh \(grinder.label) adalah \(grinder.clicksPerRotation) klik. Hitung dari posisi nol, yaitu saat burr baru saja menyentuh.")
                .font(.nbSmall).foregroundStyle(NB.ink)
            HStack(spacing: NBSpace.s) {
                NBRoundButton(systemName: "minus", label: "Kurangi satu klik") { clicks = max(0, clicks - 1) }
                Spacer(minLength: 0)
                VStack(spacing: NBSpace.xxs) {
                    Text("\(clicks)").font(.nbMonoLarge).foregroundStyle(NB.ink)
                    Text(grinder.rotationText(clicks)).font(.nbMonoSmall).foregroundStyle(NB.ink)
                        .multilineTextAlignment(.center)
                }
                Spacer(minLength: 0)
                NBRoundButton(systemName: "plus", label: "Tambah satu klik") { clicks = min(200, clicks + 1) }
            }
        }
    }
}

@MainActor
private struct RatioSection: View {
    @EnvironmentObject private var app: AppState
    @EnvironmentObject private var router: Router
    let learn: LearnContent
    @State private var kind = "v60"

    var body: some View {
        VStack(alignment: .leading, spacing: NBSpace.m) {
            NBSegment(options: [(value: "v60", title: "V60 dan Switch"), (value: "esp", title: "Espresso")], selection: $kind,
                      accent: kind == "v60" ? BrewMethod.v60.color : BrewMethod.espresso.color)
            Text(kind == "v60" ? "Rasio air per gram kopi. Makin besar angkanya, makin ringan cup-nya."
                               : "Rasio hasil espresso per gram kopi. Dosis 18 g dan rasio 1:2 berarti sekitar 36 g di cup.")
                .font(.nbBody).foregroundStyle(NB.muted)
            ForEach(kind == "v60" ? learn.ratioV60 : learn.ratioEsp, id: \.self) { item in
                NBCard {
                    HStack(alignment: .center, spacing: NBSpace.s) {
                        NBMethodBadge(method: kind == "v60" ? .v60 : .espresso, size: 36)
                        Text(fmtRatio(item.r)).font(.nbMonoLarge).foregroundStyle(NB.ink)
                        Text(item.name).font(.nbH3).foregroundStyle(NB.ink)
                        Spacer(minLength: 0)
                    }
                    Text(item.d).font(.nbBody).foregroundStyle(NB.muted)
                    if let use = item.use { NBTag(text: use, fill: NB.lime, systemImage: "target") }
                    if kind == "v60" {
                        Button { app.ratio = clampedV60(item.r) } label: {
                            Label(isCurrent(item.r) ? "Sedang dipakai" : "Pakai rasio ini",
                                  systemImage: isCurrent(item.r) ? "checkmark.circle.fill" : "checkmark.circle")
                        }
                            .buttonStyle(NBButtonStyle(fill: isCurrent(item.r) ? NB.green : NB.surface, radius: NBRadius.md, minHeight: 44))
                    }
                }
            }
        }
    }

    private func clampedV60(_ r: Double) -> Double { min(18, max(13, (r * 2).rounded() / 2)) }
    private func isCurrent(_ r: Double) -> Bool { app.ratio == clampedV60(r) }
}

@MainActor
private struct TechSection: View {
    let learn: LearnContent

    var body: some View {
        VStack(alignment: .leading, spacing: NBSpace.m) {
            Text("Teknik tuang yang dipakai di langkah resep.").font(.nbBody).foregroundStyle(NB.muted)
            ForEach(learn.techOrder, id: \.self) { key in
                if let t = learn.tech[key] {
                    NBCard {
                        NBSectionHeader(title: t.name, systemName: "drop.fill", fill: NB.blue, compact: true)
                        Text(t.how).font(.nbBody).foregroundStyle(NB.muted)
                    }
                }
            }
        }
    }
}
