import Foundation
import BrewShared

enum APIError: LocalizedError {
    case invalidURL
    case unauthorized
    case server(String)
    case network(String)
    case decoding

    var errorDescription: String? {
        switch self {
        case .invalidURL: return "Alamat server tidak valid"
        case .unauthorized: return "Sesi habis, login lagi"
        case .server(let msg): return msg
        case .network(let msg): return "Tidak bisa terhubung ke server: \(msg)"
        case .decoding: return "Balasan server tidak dikenali"
        }
    }
}

/// Klien HTTP tipis ke backend Vapor. Tanggal memakai BrewJSON (milidetik).
struct APIClient {
    let baseURL: String
    var token: String?

    private func url(_ path: String) throws -> URL {
        var base = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        while base.hasSuffix("/") { base.removeLast() }
        guard let u = URL(string: base + "/v1/" + path), u.scheme == "http" || u.scheme == "https" else { throw APIError.invalidURL }
        return u
    }

    private func perform(_ method: String, _ path: String, body: Data?) async throws -> Data {
        var req = URLRequest(url: try url(path))
        req.httpMethod = method
        req.timeoutInterval = 20
        if let body {
            req.httpBody = body
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        if let token { req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: req)
        } catch {
            throw APIError.network(error.localizedDescription)
        }
        guard let http = response as? HTTPURLResponse else { throw APIError.decoding }
        switch http.statusCode {
        case 200..<300:
            return data
        case 401:
            // Login yang salah juga 401, jadi pakai pesan dari server kalau ada.
            if let body = try? BrewJSON.makeDecoder().decode(ErrorBody.self, from: data), path.hasPrefix("auth/") { throw APIError.server(body.reason) }
            throw APIError.unauthorized
        default:
            if let body = try? BrewJSON.makeDecoder().decode(ErrorBody.self, from: data) { throw APIError.server(body.reason) }
            throw APIError.server("Server membalas \(http.statusCode)")
        }
    }

    func post<B: Encodable, R: Decodable>(_ path: String, body: B) async throws -> R {
        let payload = try BrewJSON.makeEncoder().encode(body)
        let data = try await perform("POST", path, body: payload)
        do { return try BrewJSON.makeDecoder().decode(R.self, from: data) } catch { throw APIError.decoding }
    }

    func get<R: Decodable>(_ path: String) async throws -> R {
        let data = try await perform("GET", path, body: nil)
        do { return try BrewJSON.makeDecoder().decode(R.self, from: data) } catch { throw APIError.decoding }
    }

    func send(_ method: String, _ path: String) async throws {
        _ = try await perform(method, path, body: nil)
    }
}
