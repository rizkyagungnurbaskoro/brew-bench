import SwiftUI
import SwiftData

/// Mode brew layar penuh: timer besar, target berikutnya, layar tetap menyala.
@MainActor
struct BrewView: View {
    let model: BrewModel
    let dose: Int
    let ratio: Double
    let clicks: Int
    let roast: Roast
    let beanID: UUID?
    let beanName: String
    let onClose: () -> Void

    @EnvironmentObject private var engineStore: EngineStore
    @StateObject private var session: BrewSession
    @State private var showSave = false
    private let ticker = Timer.publish(every: 0.1, on: .main, in: .common).autoconnect()

    init(model: BrewModel, dose: Int, ratio: Double, clicks: Int, roast: Roast, beanID: UUID?, beanName: String, onClose: @escaping () -> Void) {
        self.model = model
        self.dose = dose
        self.ratio = ratio
        self.clicks = clicks
        self.roast = roast
        self.beanID = beanID
        self.beanName = beanName
        self.onClose = onClose
        _session = StateObject(wrappedValue: BrewSession(steps: model.steps))
    }

    private var current: Step? {
        if let i = session.currentIndex { return model.steps[i] }
        return model.steps.first
    }

    private var upcoming: Step? {
        session.timeline.next(after: session.started ? session.currentIndex : -1)
    }

    var body: some View {
        VStack(spacing: 16) {
            topBar
            Text(fmtClock(session.elapsed))
                .font(.nbMono(76, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(NB.ink)
            Text(infoLine)
                .font(.nbMono(14))
                .foregroundStyle(NB.ink)
            targetCard
            nextLine
            Spacer(minLength: 0)
            controls
            Button(session.soundOn ? "Suara: nyala" : "Suara: mati") { session.soundOn.toggle() }
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(NB.ink)
                .frame(minHeight: 44)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(NB.yellow.ignoresSafeArea())
        .onReceive(ticker) { now in session.tick(now: now) }
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
        .sheet(isPresented: $showSave) {
            SaveBrewView(draft: draft) { _ in
                showSave = false
                onClose()
            }
        }
    }

    private var infoLine: String {
        var parts = ["\(dose) g", fmtRatio(ratio), "\(clicks) klik"]
        if model.temp > 0 { parts.append("\(Int(model.temp))°C") }
        return parts.joined(separator: " · ")
    }

    private var draft: BrewDraft {
        BrewDraft(recipeID: model.id, recipeName: model.name, dose: Double(dose), roast: roast, ratio: ratio, clicks: clicks,
                  seconds: Int(session.elapsed.rounded()), beanID: beanID, beanName: beanName)
    }

    private var topBar: some View {
        HStack {
            Text("\(model.name) · \(dose) g")
                .font(.nbH3)
                .foregroundStyle(NB.ink)
                .lineLimit(1)
            Spacer()
            Button("Tutup") { close() }
                .buttonStyle(.nb)
        }
    }

    private var targetCard: some View {
        VStack(spacing: 8) {
            NBLabel(session.started ? (current?.title ?? "") : "Siap")
            Text(bigText)
                .font(.nbMono(56))
                .minimumScaleFactor(0.5)
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .foregroundStyle(NB.ink)
            Text(subText)
                .font(.nbBody)
                .foregroundStyle(NB.muted)
                .multilineTextAlignment(.center)
            HStack(spacing: 6) {
                if let sw = current?.sw { NBTag(text: sw == "tutup" ? "Switch tutup" : "Switch buka", fill: sw == "tutup" ? NB.blue : NB.orange) }
                if let temp = current?.temp { NBTag(text: "\(Int(temp))°C", fill: NB.yellow) }
                if let tech = current?.tech, let name = engineStore.learn?.tech[tech]?.name { NBTag(text: name, fill: NB.lime) }
            }
            ProgressView(value: session.started ? session.timeline.progress(at: session.elapsed) : 0)
                .tint(NB.green)
                .scaleEffect(x: 1, y: 2.4, anchor: .center)
                .padding(.vertical, 6)
        }
        .padding(18)
        .frame(maxWidth: .infinity)
        .nbBox(NB.surface, radius: 22, shadow: 6)
        .padding(.trailing, 6)
    }

    private var bigText: String {
        guard let s = current else { return "—" }
        if session.isDone { return "✓" }
        if s.isPour, let to = s.to { return "\(Int(to.rounded())) g" }
        return s.title
    }

    private var subText: String {
        guard let s = current else { return "" }
        if !session.started {
            return s.isPour ? "\(s.title). Tekan Mulai tepat saat tuangan pertama." : s.note
        }
        return s.note
    }

    @ViewBuilder
    private var nextLine: some View {
        if session.isDone {
            Text("Selesai. Catat rasanya supaya gampang diulang.")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(NB.ink)
        } else if let n = upcoming {
            let when = fmtClock(n.t)
            let what = n.isPour && n.to != nil ? "\(n.title) sampai \(Int((n.to ?? 0).rounded())) g" : n.title
            Text("Berikutnya \(when): \(what)")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(NB.ink)
                .multilineTextAlignment(.center)
        }
    }

    private var controls: some View {
        HStack(spacing: 12) {
            Button {
                if session.isDone { close() } else { session.toggle() }
            } label: {
                Text(primaryTitle)
                    .font(.system(size: 19, weight: .heavy, design: .rounded))
                    .frame(maxWidth: .infinity, minHeight: 64)
            }
            .buttonStyle(NBButtonStyle(fill: NB.lime, radius: 18, minHeight: 64))
            Button {
                session.reset()
            } label: {
                Text("Reset")
                    .font(.system(size: 19, weight: .heavy, design: .rounded))
                    .frame(minHeight: 64)
            }
            .buttonStyle(NBButtonStyle(fill: NB.surface, radius: 18, minHeight: 64))
        }
    }

    private var primaryTitle: String {
        if session.isDone { return "Selesai, catat" }
        if session.running { return "Jeda" }
        return session.started ? "Lanjut" : "Mulai"
    }

    private func close() {
        if session.started {
            session.pause()
            showSave = true
        } else {
            onClose()
        }
    }
}
