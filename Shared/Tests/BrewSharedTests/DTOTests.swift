import XCTest
@testable import BrewShared

final class DTOTests: XCTestCase {
    func testBeanRoundTrip() throws {
        let bean = BeanDTO(name: "Tropi Frutty", short: "Tropi", roaster: "Two Hands Full", roast: "light",
                           roastDate: "2026-11-01", notes: ["peach"], updatedAt: Date().roundedToMillis)
        let data = try BrewJSON.makeEncoder().encode(bean)
        let back = try BrewJSON.makeDecoder().decode(BeanDTO.self, from: data)
        XCTAssertEqual(bean, back)
    }

    func testSyncRequestRoundTrip() throws {
        let now = Date().roundedToMillis
        let req = SyncRequest(since: nil,
                              beans: [],
                              brews: [BrewDTO(recipeID: "japanese", recipeName: "Japanese Iced", dose: 20, roast: "light", ratio: 16, clicks: 96, seconds: 190, updatedAt: now)],
                              favorites: [FavoriteDTO(recipeID: "hoffmann", isFavorite: true, updatedAt: now)])
        let data = try BrewJSON.makeEncoder().encode(req)
        let back = try BrewJSON.makeDecoder().decode(SyncRequest.self, from: data)
        XCTAssertEqual(back.brews.first?.clicks, 96)
        XCTAssertEqual(back.favorites.first?.recipeID, "hoffmann")
    }
}
