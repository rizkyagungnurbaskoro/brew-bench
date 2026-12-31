import XCTest

/// Visual inspection of the restore-review screens, skipped unless `RESTORE_SHOTS` names a
/// directory. Run `RestoreDemoSeedTests` first (SEED_RESTORE_DEMO=1) on the same simulator.
final class RestoreScreenshotUITests: XCTestCase {
    func testRestoreBannerAndReviewSheet() throws {
        let configured = ProcessInfo.processInfo.environment["RESTORE_SHOTS"].flatMap { $0.isEmpty ? nil : $0 }
        try XCTSkipIf(configured == nil, "RESTORE_SHOTS not set")
        let dir = try XCTUnwrap(configured)
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-nbScreen", "home"]
        app.launch()
        func shot(_ name: String) throws {
            try app.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: dir).appendingPathComponent(name + ".png"))
        }
        app.tabBars.buttons["Jurnal"].tap()
        let banner = app.staticTexts["restore.banner"]
        XCTAssertTrue(banner.waitForExistence(timeout: 15), "restore banner")
        try shot("1-journal-banner")
        app.buttons["restore.open"].tap()
        XCTAssertTrue(app.buttons["restore.resend"].waitForExistence(timeout: 10), "review sheet")
        try shot("2-review-sheet-top")
        app.swipeUp()
        try shot("3-review-sheet-bottom")
    }
}
