import SwiftUI
import SwiftData

/// Data brew yang mau dicatat ke Jurnal.
struct BrewDraft {
    let recipeID: String
    let recipeName: String
    let dose: Double
    let roast: Roast
    let ratio: Double
    let clicks: Int
    let seconds: Int
    let beanID: UUID?
    let beanName: String
}

@MainActor
struct SaveBrewView: View {
    let draft: BrewDraft
    /// true kalau tersimpan, false kalau dilewati.
    let onDone: (Bool) -> Void

    @Environment(\.modelContext) private var context
    @EnvironmentObject private var sync: SyncService
    @State private var rating = 0
    @State private var tags: Set<String> = []
    @State private var note = ""

    static let tasteTags = ["Asam", "Manis", "Pahit", "Tipis", "Seimbang", "Kering", "Berat", "Cerah"]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("Catat brew ini").font(.nbTitle).foregroundStyle(NB.ink)
                Text(summary).font(.nbMono(13, weight: .regular)).foregroundStyle(NB.muted)

                NBLabel("Rating")
                HStack(spacing: 6) {
                    ForEach(1...5, id: \.self) { n in
                        Button {
                            rating = (rating == n) ? 0 : n
                        } label: {
                            Image(systemName: "star.fill")
                                .font(.system(size: 22, weight: .bold))
                                .foregroundStyle(NB.ink)
                                .frame(maxWidth: .infinity, minHeight: 54)
                        }
                        .buttonStyle(NBButtonStyle(fill: n <= rating ? NB.lime : NB.surface, radius: 14, minHeight: 54))
                        .accessibilityLabel("\(n) bintang")
                    }
                }

                NBLabel("Rasa, boleh pilih beberapa")
                FlowLayout(spacing: 8) {
                    ForEach(Self.tasteTags, id: \.self) { t in
                        NBChip(title: t, selected: tags.contains(t)) {
                            if tags.contains(t) { tags.remove(t) } else { tags.insert(t) }
                        }
                    }
                }

                NBLabel("Catatan")
                TextField("Apa yang lo rasain? Apa yang mau diubah besok?", text: $note, axis: .vertical)
                    .lineLimit(3...6)
                    .padding(12)
                    .nbBox(NB.surface, radius: 14, shadow: 3)
                    .padding(.trailing, 3)

                HStack(spacing: 12) {
                    Button { save() } label: {
                        Text("Simpan ke Jurnal").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(NBButtonStyle(fill: NB.lime, radius: 16, minHeight: 56))
                    Button { onDone(false) } label: { Text("Lewati") }
                        .buttonStyle(NBButtonStyle(fill: NB.surface, radius: 16, minHeight: 56))
                }
            }
            .padding(20)
        }
        .background(NB.yellow.ignoresSafeArea())
        .presentationDetents([.large])
    }

    private var summary: String {
        var s = "\(draft.recipeName) · \(Int(draft.dose)) g · \(fmtRatio(draft.ratio)) · \(draft.clicks) klik"
        if draft.seconds > 0 { s += " · \(fmtClock(Double(draft.seconds)))" }
        if !draft.beanName.isEmpty { s += " · \(draft.beanName)" }
        return s
    }

    private func save() {
        let brew = Brew(recipeID: draft.recipeID, recipeName: draft.recipeName, dose: draft.dose, roast: draft.roast.rawValue,
                        ratio: draft.ratio, clicks: draft.clicks, seconds: draft.seconds, beanID: draft.beanID,
                        beanName: draft.beanName, rating: rating, tags: Self.tasteTags.filter { tags.contains($0) },
                        note: note.trimmingCharacters(in: .whitespacesAndNewlines))
        context.insert(brew)
        try? context.save()
        sync.scheduleSync()
        onDone(true)
    }
}
