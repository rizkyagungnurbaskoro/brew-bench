import SwiftUI

/// Penjelasan singkat satu topik, dibuka dari saran dial-in, mode espresso, atau Belajar.
struct ExplainerSheet: View {
    let topic: ExplainerTopic
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: NBSpace.m) {
                HStack(alignment: .top, spacing: NBSpace.s) {
                    NBIconBadge(systemName: topic.icon, fill: NB.yellow, size: 44)
                    Text(topic.title).font(.nbTitle).foregroundStyle(NB.ink).frame(maxWidth: .infinity, alignment: .leading)
                    Button { dismiss() } label: { Image(systemName: "xmark").font(.nbStrong) }
                        .buttonStyle(NBButtonStyle(fill: NB.surface, radius: NBRadius.pill, minHeight: 44, hPadding: NBSpace.s))
                        .accessibilityLabel("Tutup")
                }
                Text(topic.summary).font(.nbH3).foregroundStyle(NB.ink)
                ForEach(topic.paragraphs, id: \.self) { p in
                    Text(p).font(.nbBody).foregroundStyle(NB.ink).fixedSize(horizontal: false, vertical: true)
                }
            }
            .nbSheetPage()
        }
        .background(NB.bg.ignoresSafeArea())
        .nbTypeCap()
        .presentationDetents([.medium, .large])
    }
}

/// Kartu topik di Belajar.
struct ExplainerCard: View {
    let topic: ExplainerTopic
    var body: some View {
        NBCard {
            NBSectionHeader(title: topic.title, systemName: topic.icon, fill: NB.yellow, compact: true)
            ForEach(topic.paragraphs, id: \.self) { p in
                Text(p).font(.nbBody).foregroundStyle(NB.ink).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
