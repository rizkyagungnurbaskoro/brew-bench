import Foundation

/// JSON value with exact control over omitted keys versus `null`. The BeanLog sync contract
/// depends on that difference: `review_brew` changes only the fields that are *present*, and
/// a compare-and-set `base` must name every changed field, even when its value is null.
enum JSONValue: Codable, Hashable {
    case null
    case bool(Bool)
    case int(Int)
    case double(Double)
    case string(String)
    case array([JSONValue])
    case object([String: JSONValue])

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null }
        else if let b = try? c.decode(Bool.self) { self = .bool(b) }
        else if let i = try? c.decode(Int.self) { self = .int(i) }
        else if let d = try? c.decode(Double.self) { self = .double(d) }
        else if let s = try? c.decode(String.self) { self = .string(s) }
        else if let a = try? c.decode([JSONValue].self) { self = .array(a) }
        else { self = .object(try c.decode([String: JSONValue].self)) }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .null: try c.encodeNil()
        case .bool(let b): try c.encode(b)
        case .int(let i): try c.encode(i)
        case .double(let d): try c.encode(d)
        case .string(let s): try c.encode(s)
        case .array(let a): try c.encode(a)
        case .object(let o): try c.encode(o)
        }
    }

    subscript(key: String) -> JSONValue? {
        if case .object(let o) = self { return o[key] }
        return nil
    }

    var stringValue: String? { if case .string(let s) = self { return s }; return nil }
    var intValue: Int? {
        switch self {
        case .int(let i): return i
        case .double(let d) where d == d.rounded(): return Int(d)
        default: return nil
        }
    }
    var isNull: Bool { if case .null = self { return true }; return false }

    /// Decode a typed value from this JSON (round trip through the contract decoder).
    func decode<T: Decodable>(_ type: T.Type) throws -> T {
        try BLJSON.decoder.decode(T.self, from: BLJSON.encode(self))
    }

    static func from<T: Encodable>(_ value: T) throws -> JSONValue {
        try BLJSON.decoder.decode(JSONValue.self, from: BLJSON.encoder.encode(value))
    }

    static func optional(_ s: String?) -> JSONValue { s.map(JSONValue.string) ?? .null }
    static func optional(_ i: Int?) -> JSONValue { i.map(JSONValue.int) ?? .null }
}

enum BLJSON {
    /// Snake-case keys come from the contract's CodingKeys; dates are RFC 3339 (UTC).
    static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .custom { decoder in
            let c = try decoder.singleValueContainer()
            let s = try c.decode(String.self)
            guard let date = parseDate(s) else {
                throw DecodingError.dataCorruptedError(in: c, debugDescription: "not an RFC 3339 timestamp: \(s)")
            }
            return date
        }
        return d
    }()

    static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.outputFormatting = [.sortedKeys]
        e.dateEncodingStrategy = .custom { date, encoder in
            var c = encoder.singleValueContainer()
            try c.encode(formatDate(date))
        }
        return e
    }()

    static func encode<T: Encodable>(_ value: T) throws -> Data { try encoder.encode(value) }

    private static let fractional: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()
    private static let whole: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()

    /// Accepts the server's microsecond timestamps (`2026-12-09T18:55:01.317094Z`), offsets
    /// (`+00:00`) and whole seconds.
    static func parseDate(_ raw: String) -> Date? {
        if let d = fractional.date(from: raw) ?? whole.date(from: raw) { return d }
        // Trim fractions longer than milliseconds, which some formatters refuse.
        if let dot = raw.firstIndex(of: ".") {
            let afterDot = raw[raw.index(after: dot)...]
            let digits = afterDot.prefix { $0.isNumber }
            let rest = afterDot.dropFirst(digits.count)
            let trimmed = raw[..<dot] + "." + digits.prefix(3) + rest
            return fractional.date(from: String(trimmed))
        }
        return nil
    }

    static func formatDate(_ date: Date) -> String { fractional.string(from: date) }
}
