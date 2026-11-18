import SwiftUI

@MainActor
struct LearnView: View {
    @EnvironmentObject private var engineStore: EngineStore
    @State private var section: Section = .principles

    enum Section: Hashable { case principles, ratio, tech }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    NBHeader(kicker: "Referensi", title: "Belajar")
                    NBSegment(options: [(value: Section.principles, title: "Prinsip"), (value: Section.ratio, title: "Rasio"),
                                        (value: Section.tech, title: "Teknik")], selection: $section)
                    if let learn = engineStore.learn {
                        switch section {
                        case .principles: PrinciplesSection(learn: learn)
                        case .ratio: RatioSection(learn: learn)
                        case .tech: TechSection(learn: learn)
                        }
                    } else {
                        Text("Konten belajar gagal dimuat.").font(.nbBody).foregroundStyle(NB.muted)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
            .nbScreen()
            .toolbar(.hidden, for: .navigationBar)
        }
    }
}

@MainActor
private struct PrinciplesSection: View {
    let learn: LearnContent
    @State private var kind = "v60"

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            NBSegment(options: [(value: "v60", title: "V60 dan Switch"), (value: "esp", title: "Espresso")], selection: $kind)
            NBCard(fill: NB.blue) {
                Text("Satu aturan").font(.nbH3).foregroundStyle(NB.ink)
                Text("Ubah satu hal per seduhan. Kalau dua diubah sekaligus, lo nggak tahu mana yang bekerja.")
                    .font(.nbBody).foregroundStyle(NB.ink)
            }
            Text("Tuas yang bisa lo putar").font(.nbH2).foregroundStyle(NB.ink)
            ForEach(learn.knobs[kind] ?? [], id: \.self) { k in
                NBCard {
                    Text(k.k).font(.nbH3).foregroundStyle(NB.ink)
                    if k.a.count >= 2 { direction(k.a, NB.orange) }
                    if k.b.count >= 2 { direction(k.b, NB.blue) }
                    Text(k.tip).font(.nbSmall).foregroundStyle(NB.muted)
                }
            }
            Text("Diagnosa rasa").font(.nbH2).foregroundStyle(NB.ink)
            ForEach(learn.diag[kind] ?? [], id: \.self) { d in
                NBCard {
                    Text(d.label).font(.nbH3).foregroundStyle(NB.ink)
                    Text(d.diag).font(.nbBody).foregroundStyle(NB.ink)
                    NBLabel("Kemungkinan penyebab")
                    ForEach(d.causes, id: \.self) { Text("• " + $0).font(.nbSmall).foregroundStyle(NB.muted) }
                    NBLabel("Coba ini")
                    ForEach(d.fixes, id: \.self) { Text("• " + $0).font(.nbSmall).foregroundStyle(NB.ink) }
                }
            }
            Text("Kebiasaan yang bikin beda").font(.nbH2).foregroundStyle(NB.ink)
            NBCard(fill: NB.green) {
                ForEach(learn.habits[kind] ?? [], id: \.self) { Text("• " + $0).font(.nbBody).foregroundStyle(NB.ink) }
            }
            ClickCalculator()
        }
    }

    private func direction(_ pair: [String], _ fill: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(pair[0]).font(.system(size: 14, weight: .heavy, design: .rounded)).foregroundStyle(NB.ink)
            Text(pair[1]).font(.nbSmall).foregroundStyle(NB.ink)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .nbBox(fill, radius: 12, shadow: 2)
        .padding(.trailing, 2)
    }
}

/// Konversi klik R3 ke putaran. 60 klik sama dengan satu putaran penuh.
@MainActor
private struct ClickCalculator: View {
    @State private var clicks = 108

    var body: some View {
        NBCard(fill: NB.yellow) {
            Text("Kalkulator klik R3").font(.nbH3).foregroundStyle(NB.ink)
            Text("Satu putaran penuh R3 adalah 60 klik. Hitung dari posisi nol, yaitu saat burr baru saja menyentuh.")
                .font(.nbSmall).foregroundStyle(NB.ink)
            HStack {
                NBRoundButton(systemName: "minus", label: "Kurangi satu klik") { clicks = max(0, clicks - 1) }
                Spacer()
                VStack(spacing: 0) {
                    Text("\(clicks)").font(.nbMono(40)).foregroundStyle(NB.ink)
                    Text("\(clicks / 60) putaran + \(clicks % 60) klik").font(.nbMono(13, weight: .regular)).foregroundStyle(NB.ink)
                }
                Spacer()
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
        VStack(alignment: .leading, spacing: 16) {
            NBSegment(options: [(value: "v60", title: "V60 dan Switch"), (value: "esp", title: "Espresso")], selection: $kind)
            Text(kind == "v60" ? "Rasio air per gram kopi. Makin besar angkanya, makin ringan cup-nya."
                               : "Rasio hasil espresso per gram kopi. Dosis 18 g dan rasio 1:2 berarti sekitar 36 g di cup.")
                .font(.nbBody).foregroundStyle(NB.muted)
            ForEach(kind == "v60" ? learn.ratioV60 : learn.ratioEsp, id: \.self) { item in
                NBCard {
                    HStack {
                        Text(fmtRatio(item.r)).font(.nbMono(22)).foregroundStyle(NB.ink)
                        Text(item.name).font(.nbH3).foregroundStyle(NB.ink)
                        Spacer()
                    }
                    Text(item.d).font(.nbBody).foregroundStyle(NB.muted)
                    if let use = item.use { NBTag(text: use, fill: NB.lime) }
                    if kind == "v60" {
                        Button(isCurrent(item.r) ? "Sedang dipakai" : "Pakai rasio ini") { app.ratio = clampedV60(item.r) }
                            .buttonStyle(NBButtonStyle(fill: isCurrent(item.r) ? NB.green : NB.surface, radius: 12, minHeight: 44))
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
        VStack(alignment: .leading, spacing: 16) {
            Text("Teknik tuang yang dipakai di langkah resep.").font(.nbBody).foregroundStyle(NB.muted)
            ForEach(learn.techOrder, id: \.self) { key in
                if let t = learn.tech[key] {
                    NBCard {
                        Text(t.name).font(.nbH3).foregroundStyle(NB.ink)
                        Text(t.how).font(.nbBody).foregroundStyle(NB.muted)
                    }
                }
            }
        }
    }
}
