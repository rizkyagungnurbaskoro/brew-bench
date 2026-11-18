import Vapor
import BrewShared

extension EngineDTO: Content {}

/// Menyajikan engine.js supaya resep bisa di-update tanpa rilis app baru.
struct EngineController: RouteCollection {
    func boot(routes: RoutesBuilder) throws {
        routes.get("engine", use: engine)
    }

    @Sendable
    func engine(req: Request) async throws -> EngineDTO {
        let path = req.application.directory.workingDirectory + "Resources/engine.js"
        guard let data = FileManager.default.contents(atPath: path), let script = String(data: data, encoding: .utf8) else {
            throw Abort(.notFound, reason: "engine.js tidak ditemukan di server")
        }
        var version = 1
        if let range = script.range(of: #"version:\s*(\d+)"#, options: .regularExpression) {
            let digits = script[range].filter { $0.isNumber }
            version = Int(digits) ?? 1
        }
        return EngineDTO(version: version, script: script)
    }
}
