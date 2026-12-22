import Foundation

/// A beta build is made by passing a build setting, for example
///   xcodebuild … BEANLOG_BETA_SERVER='https:/$()/beta.example.com'
/// (`$()` keeps `//` from starting an xcconfig comment). The value reaches Info.plist as
/// `BLBetaServer`. In a beta build the BeanLog server is fixed: testers never type it, the sign-in
/// form cannot send credentials anywhere else, and the old local-server (Vapor) sync, its
/// localhost default and the owner's seed beans are not part of the app. The address still goes
/// through `BLServer.parse` (HTTPS only in Release). Empty or unexpanded = a normal build.
enum BetaConfig {
    static func server(_ bundle: Bundle = .main) -> String? {
        guard let raw = bundle.object(forInfoDictionaryKey: "BLBetaServer") as? String else { return nil }
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty || value.hasPrefix("$(") ? nil : value
    }
    static var isBeta: Bool { server() != nil }

    /// The published privacy notice (HTTPS), set at build time like the server:
    /// `BEANLOG_PRIVACY_URL='https:/$()/example.com/privacy'`. Empty = the in-app text only.
    static func privacyURL(_ bundle: Bundle = .main) -> URL? {
        guard let raw = bundle.object(forInfoDictionaryKey: "BLPrivacyURL") as? String else { return nil }
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty, !value.hasPrefix("$("), let url = URL(string: value), url.scheme == "https", url.host != nil else { return nil }
        return url
    }
}
