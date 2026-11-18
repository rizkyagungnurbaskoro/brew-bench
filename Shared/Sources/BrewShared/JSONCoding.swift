import Foundation

/// Satu aturan JSON untuk server dan app: tanggal dalam milidetik sejak 1970.
/// Presisi milidetik penting supaya perbandingan updatedAt saat sync tidak ambigu.
public enum BrewJSON {
    public static func makeEncoder() -> JSONEncoder {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .millisecondsSince1970
        return e
    }

    public static func makeDecoder() -> JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .millisecondsSince1970
        return d
    }
}

public extension Date {
    /// Bulatkan ke milidetik supaya sama persis setelah bolak-balik lewat JSON dan database.
    var roundedToMillis: Date {
        Date(timeIntervalSince1970: (timeIntervalSince1970 * 1000).rounded() / 1000)
    }
}
