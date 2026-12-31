import XCTest

/// Shared harness for the closed-beta UI tests (Phase 8A, BB-T3). Subclasses: BetaAcceptanceUITests, BetaReliabilityUITests.
/// Closed-beta acceptance through the real app (Phase 8A). Run against a **beta build**
/// (`BEANLOG_BETA_SERVER` pointing at the loopback fault proxy) and a disposable BeanLog with
/// synthetic accounts. Skipped unless configured:
///   TEST_RUNNER_BEANLOG_E2E_PROXY, _DIRECT, _EMAIL, _PASSWORD (account A), _EMAIL2, _PASSWORD2 (account B),
///   _EXPECT_BETA=1 for the beta-mode test, optional _SHOTS (PNG directory), _HOOKS=1 when the proxy
///   can back up and restore the instance (`BB_PROXY_HOOK_BACKUP` / `_RESTORE` in faultproxy.py).
class LiveBetaUITestCase: XCTestCase {
    let env = ProcessInfo.processInfo.environment
    var proxy: String { env["BEANLOG_E2E_PROXY"] ?? "" }
    var direct: String { env["BEANLOG_E2E_DIRECT"] ?? "" }
    let run = String(UUID().uuidString.prefix(5))
    let desktop = URLSession(configuration: .ephemeral)
    var deskBearer: String?
    var emailA: String { env["BEANLOG_E2E_EMAIL"] ?? "" }
    var passA: String { env["BEANLOG_E2E_PASSWORD"] ?? "" }
    var emailB: String { env["BEANLOG_E2E_EMAIL2"] ?? "" }
    var passB: String { env["BEANLOG_E2E_PASSWORD2"] ?? "" }

    override func setUpWithError() throws {
        continueAfterFailure = false
        try XCTSkipIf(proxy.isEmpty || passA.isEmpty || passB.isEmpty, "live BeanLog not configured")
        proxyControl("/__proxy/offline?on=0")
    }

    // MARK: harness

    @discardableResult
    func proxyControl(_ path: String) -> [String: Any] {
        var req = URLRequest(url: URL(string: proxy + path)!)
        if path.hasPrefix("/__proxy/hook") {
            req.httpMethod = "POST"
            req.setValue(env["BEANLOG_E2E_HOOK_TOKEN"] ?? "", forHTTPHeaderField: "X-Hook-Token")
        }
        var out: Data?
        let done = expectation(description: path)
        URLSession(configuration: .ephemeral).dataTask(with: req) { d, _, _ in out = d; done.fulfill() }.resume()
        wait(for: [done], timeout: 100)
        return (out.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }) ?? [:]
    }

    /// A call to the BeanLog behind the proxy as the "desktop" of one account (bearer: production
    /// cookies are Secure and are not sent over loopback http).
    @discardableResult
    func desk(_ method: String, _ path: String, _ body: [String: Any]? = nil, expect: ClosedRange<Int> = 200...299) throws -> (Int, [String: Any]) {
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
        XCTAssertTrue(expect.contains(status), "\(method) \(path) -> \(status)")
        return (status, (out.flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any]) ?? [:])
    }

    func deskLogin(_ email: String, _ password: String) throws {
        deskBearer = nil
        let (_, login) = try desk("POST", "/auth/login", ["email": email, "password": password, "client": "mobile", "device_label": "UI harness desktop"])
        deskBearer = login["access_token"] as? String
        XCTAssertNotNil(deskBearer)
    }

    func makeCoffeeWithBag(_ name: String, grams: Int = 250) throws -> (coffee: Int, bag: Int) {
        let (_, coffee) = try desk("POST", "/coffees", ["name": name, "process": "washed"])
        let coffeeID = try XCTUnwrap(coffee["id"] as? Int)
        let (_, bagResp) = try desk("POST", "/coffees/\(coffeeID)/bags", ["purchased_weight_mg": grams * 1000, "roast_date": "2026-11-30"])
        return (coffeeID, try XCTUnwrap((bagResp["bag"] as? [String: Any])?["id"] as? Int))
    }

    func shot(_ app: XCUIApplication, _ name: String) {
        let s = app.screenshot()
        let a = XCTAttachment(screenshot: s)
        a.name = name
        a.lifetime = .keepAlways
        add(a)
        if let dir = env["BEANLOG_E2E_SHOTS"] {
            try? s.pngRepresentation.write(to: URL(fileURLWithPath: dir).appendingPathComponent("\(name).png"))
        }
    }

    func element(_ app: XCUIApplication, containing text: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }

    func launch(reset: Bool = false, failSaves: Int = 0, skipOnboarding: Bool = true) -> XCUIApplication {
        let app = XCUIApplication()
        var args: [String] = []
        if reset { args += ["-beanlogResetForTesting"] }
        if failSaves > 0 { args += ["-bbFailSaves", String(failSaves)] }
        app.launchArguments = args
        app.launch()
        if skipOnboarding, app.buttons["Lewati"].waitForExistence(timeout: 4) { app.buttons["Lewati"].tap() }
        return app
    }

    func openAccount(_ app: XCUIApplication) {
        declineSavePassword(app, timeout: 0)
        if app.tabBars.buttons["Pagi"].exists, !app.buttons["Akun dan sinkron"].firstMatch.exists { goTab(app, "Pagi") }
        let b = app.buttons["Akun dan sinkron"].firstMatch
        let found = b.waitForExistence(timeout: 10)
        if !found { shot(app, "debug-no-account-button") }
        XCTAssertTrue(found, "account button")
        b.tap()
        XCTAssertTrue(app.buttons["account.close"].waitForExistence(timeout: 10))
    }

    func closeSheet(_ app: XCUIApplication) {
        let close = app.buttons["account.close"]
        let account = app.buttons["Akun dan sinkron"].firstMatch
        for attempt in 0..<4 {
            declineSavePassword(app, timeout: 0)
            if account.exists && !close.exists { break }
            if !close.isHittable {
                app.swipeDown()
                _ = waitUntil(close, "isHittable == true", timeout: 1.5)
            }
            if close.isHittable { close.tap() }
            else if attempt == 3 { close.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6)).tap() }
            _ = waitUntil(close, "exists == false", timeout: 2)   // the sheet's own state, instead of a fixed second
        }
        XCTAssertTrue(account.waitForExistence(timeout: 8), "account sheet closed")
    }

    /// Taps a tab and waits until it is selected (a closing sheet can swallow the first tap, and iOS 26's floating tab bar
    /// can report the selection a moment late). Fails with the tab's name instead of leaving later assertions to explain it.
    func goTab(_ app: XCUIApplication, _ name: String) {
        let tab = app.tabBars.buttons[name]
        XCTAssertTrue(tab.waitForExistence(timeout: 10), "tab \(name)")
        for _ in 0..<4 {
            declineSavePassword(app, timeout: 0)
            if tab.isSelected { return }
            if tab.isHittable { tab.tap() }
            if waitUntil(tab, "isSelected == true", timeout: 2) { return }
        }
        XCTAssertTrue(waitUntil(tab, "isSelected == true", timeout: 5), "tab \(name) did not become selected")
    }

    /// Waits for a predicate on an element (no fixed sleeps).
    @discardableResult
    func waitUntil(_ element: XCUIElement, _ format: String, timeout: TimeInterval) -> Bool {
        let expectation = XCTNSPredicateExpectation(predicate: NSPredicate(format: format), object: element)
        return XCTWaiter.wait(for: [expectation], timeout: timeout) == .completed
    }

    /// Waits for an arbitrary condition (polled by XCTest, no fixed sleep).
    @discardableResult
    func waitFor(timeout: TimeInterval, _ condition: @escaping () -> Bool) -> Bool {
        let expectation = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in condition() }, object: nil)
        return XCTWaiter.wait(for: [expectation], timeout: timeout) == .completed
    }

    /// Whether the element holds the keyboard focus (XCUIElement exposes it only through key-value coding).
    func hasKeyboardFocus(_ element: XCUIElement) -> Bool {
        (element.value(forKey: "hasKeyboardFocus") as? Bool) == true
    }

    /// Scrolls until the element can be tapped and is clear of the home indicator (an element on the very bottom edge
    /// is reported hittable, but a tap there misses it on some iOS versions).
    func scrollTo(_ el: XCUIElement, in app: XCUIApplication, maxSwipes: Int = 8) {
        var n = 0
        while !(el.exists && el.isHittable && el.frame.maxY < app.frame.height - 70) && n < maxSwipes { app.swipeUp(); n += 1 }
    }

    /// iOS offers to save (or update) the password after a sign-in. The card is hosted by a system process but is reachable
    /// through the app's own element tree, and on iOS 26 it can arrive several seconds late and cover the app. It is matched
    /// by its title ("Save Password?" or "Update Password?"; the system language of the simulators is English) *and* its
    /// "Not Now" button, so that any other system prompt is left alone (and shows up as a failure instead of being dismissed
    /// silently). Each dismissal waits for the card itself to disappear; a second card arriving right behind the first (a
    /// test that signs in twice) is dismissed too, up to a small bound, and a card that will not go away fails the test
    /// with its title. Returns whether at least one card was dismissed.
    @discardableResult
    func declineSavePassword(_ app: XCUIApplication, timeout: TimeInterval = 10) -> Bool {
        let title = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS[c] 'Save Password' OR label CONTAINS[c] 'Update Password'")).firstMatch
        let notNow = app.buttons["Not Now"]
        func cardShown() -> Bool { title.exists && notNow.exists }
        let deadline = Date().addingTimeInterval(timeout)
        var taps = 0
        var dismissed = 0
        while true {
            if cardShown() {
                taps += 1
                let shownTitle = title.label
                guard taps <= 4 else {
                    XCTFail("the password card \"\(shownTitle)\" is still on screen after \(taps - 1) taps on Not Now")
                    return dismissed > 0
                }
                if notNow.isHittable { notNow.tap() }
                else { notNow.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap() }
                // The card itself going away is the signal (the title's accessibility element can linger a moment).
                if waitFor(timeout: 5, { !cardShown() }) {
                    dismissed += 1
                    print("SAVE-PW-DECLINED \(shownTitle)")
                    // A second card can arrive right behind the first: look again briefly before returning.
                    if waitFor(timeout: 1.5, { cardShown() }) { continue }
                    return true
                }
                continue   // still there after 5 s: the first tap may have landed during the animation; tap again (bounded)
            }
            if Date() >= deadline { return dismissed > 0 }
            usleep(300_000)
        }
    }

    /// Signs in from the account sheet (the server is fixed in a beta build), leaving the sheet open.
    func signIn(_ app: XCUIApplication, _ email: String, _ password: String) {
        let field = app.textFields["beanlog.email"]
        scrollTo(field, in: app)
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap(); field.typeText(email)
        let pw = app.secureTextFields["beanlog.password"]
        scrollTo(pw, in: app)
        pw.tap(); pw.typeText(password)
        let go = app.buttons["beanlog.signIn"]
        scrollTo(go, in: app)
        go.tap()
        XCTAssertTrue(app.staticTexts["beanlog.account"].waitForExistence(timeout: 25), "signed in as \(email)")
        declineSavePassword(app)
    }

    func signInAndClose(_ app: XCUIApplication, _ email: String, _ password: String) {
        openAccount(app)
        signIn(app, email, password)
        closeSheet(app)
    }

    func useBag(_ app: XCUIApplication, coffee: String) {
        goTab(app, "Beans")
        let seen = element(app, containing: coffee).waitForExistence(timeout: 25)
        if !seen { shot(app, "debug-useBag-\(coffee.prefix(6))") }
        XCTAssertTrue(seen, "\(coffee) synced")
        app.buttons["bag.use.\(coffee)"].tap()
        XCTAssertTrue(app.buttons["bag.release.\(coffee)"].waitForExistence(timeout: 5))
    }

    /// Home -> timer -> start -> run `seconds` -> close -> the save sheet is open.
    func brewToSaveSheet(_ app: XCUIApplication, seconds: UInt32 = 3) {
        goTab(app, "Pagi")
        let brew = app.buttons["home.brewTemplate"]
        XCTAssertTrue(brew.waitForExistence(timeout: 10))
        brew.tap()
        let start = app.buttons["Mulai"]
        XCTAssertTrue(start.waitForExistence(timeout: 10))
        start.tap()
        sleep(seconds)
        app.buttons["Tutup"].firstMatch.tap()
        XCTAssertTrue(app.buttons["save.submit"].waitForExistence(timeout: 10), "save sheet")
    }

    func syncNow(_ app: XCUIApplication) {
        goTab(app, "Pagi")
        openAccount(app)
        let b = app.buttons["beanlog.syncNow"]
        scrollTo(b, in: app)
        if b.waitForExistence(timeout: 5), b.isEnabled {
            b.tap()
            // The button reads "Sinkron..." and is disabled while a sync runs: wait for it to start (a very fast sync may
            // be over before we look, so this is bounded and best effort), then for it to finish. No fixed sleep.
            _ = waitUntil(b, "label == 'Sinkron...'", timeout: 1.5)
            // Only the label is the signal: after a revoked session the app keeps the button disabled ("session ended").
            XCTAssertTrue(waitUntil(b, "label != 'Sinkron...'", timeout: 30), "the sync finished")
        }
        closeSheet(app)
    }

    func labelSeconds(_ s: String) -> Int? {
        guard let r = s.range(of: #"\d+:\d{2}"#, options: .regularExpression) else { return nil }
        let p = s[r].split(separator: ":").compactMap { Int($0) }
        return p.count == 2 ? p[0] * 60 + p[1] : nil
    }

    func deskList(_ path: String) throws -> (Int, [[String: Any]]) {
        var r = URLRequest(url: URL(string: direct + "/api/v1" + path)!)
        r.setValue("1", forHTTPHeaderField: "X-BeanLog-CSRF")
        if let deskBearer { r.setValue("Bearer \(deskBearer)", forHTTPHeaderField: "Authorization") }
        var out: Data?
        var status = 0
        let done = expectation(description: path)
        desktop.dataTask(with: r) { d, resp, _ in out = d; status = (resp as? HTTPURLResponse)?.statusCode ?? 0; done.fulfill() }.resume()
        wait(for: [done], timeout: 20)
        XCTAssertEqual(status, 200, path)
        return (status, (out.flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [[String: Any]]) ?? [])
    }
}
