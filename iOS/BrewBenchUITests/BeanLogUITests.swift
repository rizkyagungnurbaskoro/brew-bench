import XCTest

/// The real app, driven through its UI, against the isolated BeanLog backend (synthetic
/// second account) through the loopback fault proxy. Skipped unless configured:
///   TEST_RUNNER_BEANLOG_E2E_PROXY, _DIRECT, _EMAIL2, _PASSWORD2, optional _SHOTS (PNG dir).
final class BeanLogUITests: XCTestCase {
    private let env = ProcessInfo.processInfo.environment
    private var proxy: String { env["BEANLOG_E2E_PROXY"] ?? "" }
    private var direct: String { env["BEANLOG_E2E_DIRECT"] ?? "" }
    private let run = String(UUID().uuidString.prefix(5))

    override func setUpWithError() throws {
        continueAfterFailure = false
        try XCTSkipIf(proxy.isEmpty || env["BEANLOG_E2E_PASSWORD2"] == nil, "live BeanLog not configured")
    }

    // MARK: helpers

    private func proxyControl(_ path: String) {
        _ = try? Data(contentsOf: URL(string: proxy + path)!)
    }

    private let desktop = URLSession(configuration: .ephemeral)
    /// Production cookies are `Secure` and are not sent over loopback HTTP, so the harness's
    /// "desktop" uses a bearer token (the same routes, same account).
    private var deskBearer: String?

    @discardableResult
    private func desk(_ method: String, _ path: String, _ body: [String: Any]? = nil) throws -> [String: Any] {
        var r = URLRequest(url: URL(string: direct + "/api/v1" + path)!)
        r.httpMethod = method
        r.setValue("1", forHTTPHeaderField: "X-BeanLog-CSRF")
        if let deskBearer { r.setValue("Bearer \(deskBearer)", forHTTPHeaderField: "Authorization") }
        if method == "POST" { r.setValue(UUID().uuidString, forHTTPHeaderField: "Idempotency-Key") }
        if let body {
            r.httpBody = try JSONSerialization.data(withJSONObject: body)
            r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        var out: Data?
        var status = 0
        let done = expectation(description: path)
        desktop.dataTask(with: r) { d, resp, _ in out = d; status = (resp as? HTTPURLResponse)?.statusCode ?? 0; done.fulfill() }.resume()
        wait(for: [done], timeout: 20)
        XCTAssertLessThan(status, 300, "\(method) \(path)")
        return (out.flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any]) ?? [:]
    }

    private func shot(_ app: XCUIApplication, _ name: String) {
        let s = app.screenshot()
        let a = XCTAttachment(screenshot: s)
        a.name = name
        a.lifetime = .keepAlways
        add(a)
        if let dir = env["BEANLOG_E2E_SHOTS"] {
            try? s.pngRepresentation.write(to: URL(fileURLWithPath: dir).appendingPathComponent("\(name).png"))
        }
    }

    private func element(_ app: XCUIApplication, containing text: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }

    /// Closes the account sheet (its close button may have scrolled out of view).
    private func closeSheet(_ app: XCUIApplication) {
        let close = app.buttons["account.close"]
        let account = app.buttons["Akun dan sinkron"]
        for attempt in 0..<4 {
            if account.exists && !close.exists { break }
            if !close.isHittable { app.swipeDown(); sleep(1) }
            if close.isHittable { close.tap() }
            else if attempt == 3 { close.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6)).tap() }
            sleep(1)
        }
        let hittable = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isHittable == true"), object: account)
        let ok = XCTWaiter.wait(for: [hittable], timeout: 8) == .completed
        if !ok { shot(app, "debug-close"); print("DEBUG-TREE", app.debugDescription.prefix(6000)) }
        XCTAssertTrue(ok, "account sheet closed")
    }

    private func launch(reset: Bool) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-nbScreen", "home"] + (reset ? ["-beanlogResetForTesting"] : [])
        app.launchEnvironment["BEANLOG_DEV_SERVER"] = proxy
        app.launch()
        return app
    }

    // MARK: test

    func testConnectedRoundTripThroughTheApp() throws {
        // Desktop: a coffee with one bag in the synthetic second account.
        let login = try desk("POST", "/auth/login", ["email": env["BEANLOG_E2E_EMAIL2"]!, "password": env["BEANLOG_E2E_PASSWORD2"]!,
                                                      "client": "mobile", "device_label": "UI harness desktop"])
        deskBearer = login["access_token"] as? String
        let coffeeName = "UI Kopi \(run)"
        let coffee = try desk("POST", "/coffees", ["name": coffeeName, "process": "washed"])
        let coffeeID = try XCTUnwrap(coffee["id"] as? Int)
        let bagResp = try desk("POST", "/coffees/\(coffeeID)/bags", ["purchased_weight_mg": 250_000, "roast_date": "2026-11-30"])
        let bagID = try XCTUnwrap((bagResp["bag"] as? [String: Any])?["id"] as? Int)
        proxyControl("/__proxy/offline?on=0")

        var app = launch(reset: true)
        // Sign in from the account sheet.
        app.buttons["Akun dan sinkron"].tap()
        let email = app.textFields["beanlog.email"]
        XCTAssertTrue(email.waitForExistence(timeout: 10))
        // On a tall screen the form can sit under the home indicator: scroll it into view first.
        for _ in 0..<4 where !(email.isHittable && email.frame.maxY < app.frame.height - 120) { app.swipeUp() }
        email.tap(); email.typeText(env["BEANLOG_E2E_EMAIL2"]!)
        let pw = app.secureTextFields["beanlog.password"]
        pw.tap(); pw.typeText(env["BEANLOG_E2E_PASSWORD2"]!)
        app.buttons["beanlog.signIn"].tap()
        XCTAssertTrue(app.staticTexts["beanlog.account"].waitForExistence(timeout: 20), "signed in")
        // iOS offers to save the password (synthetic account): decline.
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        for candidate in [app.buttons["Not Now"], springboard.buttons["Not Now"]] where candidate.waitForExistence(timeout: 3) {
            candidate.tap()
            break
        }
        shot(app, "01-account-connected")
        closeSheet(app)

        // Beans: the desktop coffee with its synced stock; choose its bag explicitly.
        app.tabBars.buttons["Beans"].tap()
        let found = element(app, containing: coffeeName).waitForExistence(timeout: 20)
        if !found { shot(app, "debug-beans") }
        XCTAssertTrue(found)
        XCTAssertTrue(element(app, containing: "250 g").exists)
        shot(app, "02-beans-beanlog-shelf")
        app.buttons["bag.use.\(coffeeName)"].tap()
        XCTAssertTrue(app.buttons["bag.release.\(coffeeName)"].waitForExistence(timeout: 5))

        // Home: selected coffee, bag stock; brew offline.
        app.tabBars.buttons["Pagi"].tap()
        XCTAssertTrue(app.staticTexts["home.coffee"].waitForExistence(timeout: 5))
        shot(app, "03-home-connected")
        proxyControl("/__proxy/offline?on=1")
        app.buttons["home.brewTemplate"].tap()
        let start = app.buttons["Mulai"]
        XCTAssertTrue(start.waitForExistence(timeout: 10))
        start.tap()
        sleep(3)
        app.buttons["Tutup"].firstMatch.tap()
        let submit = app.buttons["save.submit"]
        XCTAssertTrue(submit.waitForExistence(timeout: 10))
        shot(app, "04-save-connected")
        submit.tap()
        XCTAssertTrue(app.staticTexts["save.savedLocally"].waitForExistence(timeout: 10), "saved locally, not 'synced'")
        shot(app, "05-saved-locally")

        // Terminate and relaunch (no reset): the brew is still pending.
        app.terminate()
        app = launch(reset: false)
        app.tabBars.buttons["Jurnal"].tap()
        XCTAssertTrue(element(app, containing: "Menunggu sinkron").waitForExistence(timeout: 10))
        shot(app, "06-journal-pending")

        // Back online: synced and deducted exactly once.
        proxyControl("/__proxy/offline?on=0")
        app.tabBars.buttons["Pagi"].tap()
        app.buttons["Akun dan sinkron"].firstMatch.tap()
        let syncNow = app.buttons["beanlog.syncNow"]
        if syncNow.waitForExistence(timeout: 5) { syncNow.tap() }
        XCTAssertTrue(element(app, containing: "Semua tersinkron").waitForExistence(timeout: 30))
        closeSheet(app)
        app.tabBars.buttons["Jurnal"].tap()
        XCTAssertTrue(element(app, containing: "Tersinkron, stok terpotong").waitForExistence(timeout: 20))
        shot(app, "07-journal-synced")

        let bag = try desk("GET", "/bags/\(bagID)")
        let remaining = try XCTUnwrap(bag["remaining_weight_mg"] as? Int)
        let brews = try desk("GET", "/brews?coffee_id=\(coffeeID)")
        let items = try XCTUnwrap(brews["items"] as? [[String: Any]])
        XCTAssertEqual(items.count, 1, "one brew in BeanLog")
        let dose = try XCTUnwrap(items.first?["dose_mg"] as? Int)
        XCTAssertEqual(remaining, 250_000 - dose, "exactly one deduction")
        print("E2E-UI-EVIDENCE bag 250000 -> \(remaining), dose \(dose), desktop brews \(items.count)")

        // Desktop edit shows on the phone.
        try desk("PATCH", "/coffees/\(coffeeID)", ["personal_notes": "Catatan dari desktop \(run)"])
        app.tabBars.buttons["Pagi"].tap()
        app.buttons["Akun dan sinkron"].firstMatch.tap()
        if syncNow.waitForExistence(timeout: 5) { syncNow.tap() }
        sleep(2)
        closeSheet(app)
        app.tabBars.buttons["Beans"].tap()
        XCTAssertTrue(element(app, containing: "Catatan dari desktop \(run)").waitForExistence(timeout: 20))
        shot(app, "08-beans-desktop-update")
    }
}
