import Vapor
import BrewShared

/// Katalog kurasi dari Resources/catalog_seed.json. File yang sama dibundel di app.
struct SeedCatalogProvider: CatalogProvider {
    let seed: CatalogSeedDTO
    var name: String { "seed" }
    var isEnabled: Bool { true }

    static func load(directory: String) throws -> CatalogSeedDTO {
        let path = directory + "Resources/catalog_seed.json"
        guard let data = FileManager.default.contents(atPath: path) else {
            throw Abort(.internalServerError, reason: "catalog_seed.json tidak ditemukan di server")
        }
        return try BrewJSON.makeDecoder().decode(CatalogSeedDTO.self, from: data)
    }

    func gear(_ query: GearQuery, ctx: CatalogContext) async -> [GearCatalogEntryDTO] {
        seed.gear.filter { CatalogFilter.matches($0, query) }
    }

    func beans(_ query: BeanQuery, ctx: CatalogContext) async -> [BeanCatalogEntryDTO] {
        seed.beans.filter { CatalogFilter.matches($0, query) }
    }
}
