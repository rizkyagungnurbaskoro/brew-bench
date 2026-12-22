import SwiftUI

/// Account-sheet card for the closed beta: feedback, privacy notice, beta limits, data export
/// and account deletion (App Store guideline 5.1.1(v)).
@MainActor
struct BetaAccountCard: View {
    @EnvironmentObject private var beanlog: BeanLogConnection
    @State private var sheet: Sheet?

    enum Sheet: String, Identifiable {
        case feedback, privacy, limits, delete
        var id: String { rawValue }
    }

    var body: some View {
        NBCard(fill: NB.surface) {
            NBSectionHeader(title: L10n.Beta.cardTitle, systemName: "hand.raised.fill", fill: NB.lime, compact: true)
            if BetaConfig.isBeta {
                Text(L10n.Beta.betaBuildNote).font(.nbSmall).foregroundStyle(NB.muted)
                    .accessibilityIdentifier("beta.buildNote")
            }
            row(L10n.Beta.feedback, "bubble.left.and.text.bubble.right.fill", id: "beta.feedback") { sheet = .feedback }
            row(L10n.Beta.privacy, "lock.shield.fill", id: "beta.privacy") { sheet = .privacy }
            row(L10n.Beta.limits, "exclamationmark.triangle.fill", id: "beta.limits") { sheet = .limits }
            if beanlog.workspace != nil {
                BetaExportRow().id(beanlog.workspace?.key)
                row(L10n.Beta.deleteAccount, "trash.fill", id: "beta.deleteAccount", fill: NB.pink) { sheet = .delete }
            }
        }
        .sheet(item: $sheet) { which in
            switch which {
            case .feedback: FeedbackView()
            case .privacy: PrivacyNoticeView()
            case .limits: BetaLimitsView()
            case .delete: DeleteAccountView()
            }
        }
    }

    private func row(_ title: String, _ icon: String, id: String, fill: Color = NB.surface, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack { Label(title, systemImage: icon); Spacer(); Image(systemName: "chevron.right") }
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(NBButtonStyle(fill: fill, minHeight: 48))
        .accessibilityIdentifier(id)
    }
}

/// The temporary export file lives only while it is shared; it never outlives the account on the phone.
enum BetaExport {
    static var temporaryFile: URL { FileManager.default.temporaryDirectory.appendingPathComponent("beanlog-export.json") }
    static func removeTemporaryFile() { try? FileManager.default.removeItem(at: temporaryFile) }
}

/// Shared chrome of the small beta sheets.
private struct BetaSheet<Content: View>: View {
    let title: String
    @ViewBuilder var content: () -> Content
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: NBSpace.section) {
                HStack {
                    Text(title).font(.nbTitle).foregroundStyle(NB.ink).accessibilityAddTraits(.isHeader)
                    Spacer()
                    Button { dismiss() } label: { Label(L10n.Beta.close, systemImage: "xmark") }.buttonStyle(.nb)
                        .accessibilityIdentifier("beta.sheet.close")
                }
                content()
            }
            .nbSheetPage()
        }
        .scrollDismissesKeyboard(.interactively)
        .background(NB.bg.ignoresSafeArea())
        .nbTypeCap()
    }
}

// MARK: - Feedback

@MainActor
struct FeedbackView: View {
    @EnvironmentObject private var beanlog: BeanLogConnection
    @State private var kind = "bug"
    @State private var message = ""
    @State private var busy = false
    @State private var sent = false
    @State private var error: String?

    private var canSend: Bool { beanlog.workspace != nil && !beanlog.sessionEnded && !message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !busy }

    var body: some View {
        BetaSheet(title: L10n.Beta.feedback) {
            if beanlog.workspace == nil || beanlog.sessionEnded {
                Text(L10n.Beta.feedbackNeedsAccount).font(.nbBody).foregroundStyle(NB.ink).nbInset(NB.yellow)
                    .accessibilityIdentifier("feedback.needsAccount")
            }
            Text(L10n.Beta.feedbackHint).font(.nbSmall).foregroundStyle(NB.ink)
            NBCard {
                NBLabel(L10n.Beta.feedbackKind)
                Picker(L10n.Beta.feedbackKind, selection: $kind) {
                    Text(L10n.Beta.kindBug).tag("bug")
                    Text(L10n.Beta.kindIdea).tag("idea")
                    Text(L10n.Beta.kindOther).tag("other")
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("feedback.kind")
                TextField(L10n.Beta.feedbackPlaceholder, text: $message, axis: .vertical)
                    .lineLimit(5...10)
                    .nbField(NB.surface2)
                    .onChange(of: message) { _, new in if new.count > 4000 { message = String(new.prefix(4000)) } }
                    .accessibilityIdentifier("feedback.message")
            }
            if sent {
                Label(L10n.Beta.feedbackSent, systemImage: "checkmark.circle.fill").font(.nbStrong).foregroundStyle(NB.ink)
                    .nbInset(NB.green).accessibilityIdentifier("feedback.sent")
            }
            if let error {
                Label(error, systemImage: "exclamationmark.triangle.fill").font(.nbSmall).foregroundStyle(NB.ink)
                    .nbInset(NB.pink).accessibilityIdentifier("feedback.error")
            }
            Button { Task { await send() } } label: {
                Label(busy ? L10n.Beta.feedbackSending : L10n.Beta.feedbackSend, systemImage: "paperplane.fill").frame(maxWidth: .infinity)
            }
            .buttonStyle(NBButtonStyle(fill: NB.lime))
            .disabled(!canSend)
            .accessibilityIdentifier("feedback.send")
        }
    }

    private func send() async {
        guard let api = beanlog.workspace?.api as? BLAPI else { return }
        busy = true; sent = false; error = nil
        defer { busy = false }
        let info = Bundle.main.infoDictionary
        let version = (info?["CFBundleShortVersionString"] as? String ?? "0") + "+" + (info?["CFBundleVersion"] as? String ?? "0")
        let platform = "iOS \(UIDevice.current.systemVersion)"
        do {
            _ = try await api.submitFeedback(kind: kind, message: message.trimmingCharacters(in: .whitespacesAndNewlines),
                                             appVersion: version, platform: platform)
            sent = true
            message = ""
        } catch {
            // The text stays so nothing is lost.
            let reason = (error as? LocalizedError)?.errorDescription
            self.error = [L10n.Beta.feedbackKeptOnFailure, reason].compactMap { $0 }.joined(separator: " ")
        }
    }
}

// MARK: - Privacy and limits

@MainActor
struct PrivacyNoticeView: View {
    var body: some View {
        BetaSheet(title: L10n.Beta.privacyTitle) {
            Text(L10n.Beta.privacyIntro).font(.nbBody).foregroundStyle(NB.ink)
            ForEach([L10n.Beta.privacyStored, L10n.Beta.privacyOnPhone, L10n.Beta.privacyNot, L10n.Beta.privacySeen,
                     L10n.Beta.privacyDelete, L10n.Beta.privacyExport], id: \.self) { text in
                NBCard { Text(text).font(.nbBody).foregroundStyle(NB.ink).fixedSize(horizontal: false, vertical: true) }
            }
            if let url = BetaConfig.privacyURL() {
                Link(destination: url) { Label(L10n.Beta.privacyLink, systemImage: "safari").frame(maxWidth: .infinity) }
                    .buttonStyle(NBButtonStyle(fill: NB.lime))
                    .accessibilityIdentifier("privacy.link")
            } else {
                Text(L10n.Beta.privacyNoLink).font(.nbSmall).foregroundStyle(NB.muted)
                    .accessibilityIdentifier("privacy.noLink")
            }
        }
    }
}

@MainActor
struct BetaLimitsView: View {
    var body: some View {
        BetaSheet(title: L10n.Beta.limitsTitle) {
            NBCard(fill: NB.yellow) {
                ForEach(Array(L10n.Beta.limitsList.enumerated()), id: \.offset) { _, line in
                    Label { Text(line).font(.nbBody).foregroundStyle(NB.ink).fixedSize(horizontal: false, vertical: true) }
                        icon: { Image(systemName: "circle.fill").font(.system(size: 6)).foregroundStyle(NB.ink) }
                }
            }
            .accessibilityIdentifier("limits.list")
        }
    }
}

// MARK: - Export

@MainActor
struct BetaExportRow: View {
    @EnvironmentObject private var beanlog: BeanLogConnection
    @State private var url: URL?
    @State private var busy = false
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: NBSpace.xs) {
            if let url {
                ShareLink(item: url) { Label(L10n.Beta.exportReady, systemImage: "square.and.arrow.up").frame(maxWidth: .infinity) }
                    .buttonStyle(NBButtonStyle(fill: NB.lime, minHeight: 48))
                    .accessibilityIdentifier("beta.exportShare")
            } else {
                Button { Task { await export() } } label: {
                    Label(busy ? L10n.Beta.exporting : L10n.Beta.exportData, systemImage: "arrow.down.doc.fill").frame(maxWidth: .infinity)
                }
                .buttonStyle(NBButtonStyle(fill: NB.surface, minHeight: 48))
                .disabled(busy || beanlog.sessionEnded)
                .accessibilityIdentifier("beta.export")
            }
            if let error { Text(error).font(.nbSmall).foregroundStyle(NB.ink).nbInset(NB.pink) }
        }
    }

    private func export() async {
        guard let api = beanlog.workspace?.api as? BLAPI else { return }
        busy = true; error = nil
        defer { busy = false }
        do {
            let data = try await api.exportAccount()
            let file = BetaExport.temporaryFile
            try data.write(to: file, options: [.atomic, .completeFileProtection])
            url = file
        } catch {
            self.error = (error as? LocalizedError)?.errorDescription ?? L10n.Beta.exportFailed
        }
    }
}

// MARK: - Delete account

@MainActor
struct DeleteAccountView: View {
    @EnvironmentObject private var beanlog: BeanLogConnection
    @Environment(\.dismiss) private var dismiss
    @State private var password = ""
    @State private var busy = false
    @State private var error: String?
    @State private var confirming = false

    var body: some View {
        BetaSheet(title: L10n.Beta.deleteTitle) {
            Text(L10n.Beta.deleteWarning).font(.nbBody).foregroundStyle(NB.ink).nbInset(NB.pink)
                .accessibilityIdentifier("delete.warning")
            if beanlog.pendingCount > 0 {
                Text(L10n.Beta.deletePending(beanlog.pendingCount)).font(.nbStrong).foregroundStyle(NB.ink).nbInset(NB.yellow)
                    .accessibilityIdentifier("delete.pending")
            }
            Text(L10n.Beta.deleteExportFirst).font(.nbSmall).foregroundStyle(NB.muted)
            SecureField(L10n.Beta.deletePassword, text: $password)
                .textContentType(.none)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .foregroundStyle(NB.ink)
                .tint(NB.ink)
                .nbField(NB.surface)
                .accessibilityIdentifier("delete.password")
            if let error {
                VStack(alignment: .leading, spacing: NBSpace.xxs) {
                    Label(error, systemImage: "exclamationmark.triangle.fill").font(.nbSmall).foregroundStyle(NB.ink)
                    Text(L10n.Beta.deleteFailedKept).font(.nbSmall).foregroundStyle(NB.ink)
                }
                .nbInset(NB.pink).accessibilityIdentifier("delete.error")
            }
            Button { confirming = true } label: {
                Label(busy ? L10n.Beta.deleting : L10n.Beta.deleteConfirm, systemImage: "trash.fill").frame(maxWidth: .infinity)
            }
            .buttonStyle(NBButtonStyle(fill: NB.pink))
            .disabled(busy || password.isEmpty || beanlog.sessionEnded)
            .accessibilityIdentifier("delete.confirm")
        }
        .confirmationDialog(L10n.Beta.deleteTitle, isPresented: $confirming, titleVisibility: .visible) {
            Button(L10n.Beta.deleteConfirm, role: .destructive) { Task { await delete() } }
                .accessibilityIdentifier("delete.confirm.yes")
            Button(L10n.BeanLog.cancel, role: .cancel) {}
        } message: { Text(L10n.Beta.deleteWarning) }
    }

    private func delete() async {
        busy = true; error = nil
        defer { busy = false }
        do {
            try await beanlog.deleteAccount(password: password)
            password = ""
            dismiss()
        } catch {
            self.error = (error as? LocalizedError)?.errorDescription ?? L10n.BeanLog.refusedGeneric
        }
    }
}

// MARK: - Connectivity banner

/// A thin strip at the top of the tabs while connected: offline state and unsent changes.
/// Hidden when everything is in sync and online.
@MainActor
struct ConnectivityBanner: View {
    @EnvironmentObject private var beanlog: BeanLogConnection

    var body: some View {
        if beanlog.isConnected, !beanlog.isOnline || beanlog.pendingCount > 0 {
            HStack(spacing: NBSpace.xs) {
                Image(systemName: beanlog.isOnline ? "clock.arrow.circlepath" : "wifi.slash")
                Text(beanlog.isOnline ? L10n.BeanLog.pendingBanner(beanlog.pendingCount) : L10n.BeanLog.offlinePending(beanlog.pendingCount))
                    .accessibilityIdentifier("connectivity.text")
            }
            .font(.nbSmall.weight(.semibold)).foregroundStyle(NB.ink)
            .padding(.horizontal, NBSpace.m).padding(.vertical, NBSpace.xs)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(beanlog.isOnline ? NB.yellow : NB.orange)
            .overlay(alignment: .bottom) { Rectangle().fill(NB.ink).frame(height: 2) }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("connectivity.banner")
        }
    }
}
