import XCTest

/// Closed-beta acceptance through the real app (Phase 8A). Run against a **beta build**
/// (`BEANLOG_BETA_SERVER` pointing at the loopback fault proxy) and a disposable BeanLog with
/// synthetic accounts. Skipped unless configured:
///   TEST_RUNNER_BEANLOG_E2E_PROXY, _DIRECT, _EMAIL, _PASSWORD (account A), _EMAIL2, _PASSWORD2 (account B),
///   _EXPECT_BETA=1 for the beta-mode test, optional _SHOTS (PNG directory), _HOOKS=1 when the proxy
///   can back up and restore the instance (`BB_PROXY_HOOK_BACKUP` / `_RESTORE` in faultproxy.py).
final class BetaAcceptanceUITests: XCTestCase {
    private let env = ProcessInfo.processInfo.environment
    private var proxy: String { env["BEANLOG_E2E_PROXY"] ?? "" }
    private var direct: String { env["BEANLOG_E2E_DIRECT"] ?? "" }
    private let run = String(UUID().uuidString.prefix(5))
    private let desktop = URLSession(configuration: .ephemeral)
    private var deskBearer: String?
    private var emailA: String { env["BEANLOG_E2E_EMAIL"] ?? "" }
    private var passA: String { env["BEANLOG_E2E_PASSWORD"] ?? "" }
    private var emailB: String { env["BEANLOG_E2E_EMAIL2"] ?? "" }
    private var passB: String { env["BEANLOG_E2E_PASSWORD2"] ?? "" }

    override func setUpWithError() throws {
        continueAfterFailure = false
        try XCTSkipIf(proxy.isEmpty || passA.isEmpty || passB.isEmpty, "live BeanLog not configured")
        proxyControl("/__proxy/offline?on=0")
    }

    // MARK: harness

    @discardableResult
    private func proxyControl(_ path: String) -> [String: Any] {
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
    private func desk(_ method: String, _ path: String, _ body: [String: Any]? = nil, expect: ClosedRange<Int> = 200...299) throws -> (Int, [String: Any]) {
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

    private func deskLogin(_ email: String, _ password: String) throws {
        deskBearer = nil
        let (_, login) = try desk("POST", "/auth/login", ["email": email, "password": password, "client": "mobile", "device_label": "UI harness desktop"])
        deskBearer = login["access_token"] as? String
        XCTAssertNotNil(deskBearer)
    }

    private func makeCoffeeWithBag(_ name: String, grams: Int = 250) throws -> (coffee: Int, bag: Int) {
        let (_, coffee) = try desk("POST", "/coffees", ["name": name, "process": "washed"])
        let coffeeID = try XCTUnwrap(coffee["id"] as? Int)
        let (_, bagResp) = try desk("POST", "/coffees/\(coffeeID)/bags", ["purchased_weight_mg": grams * 1000, "roast_date": "2026-11-30"])
        return (coffeeID, try XCTUnwrap((bagResp["bag"] as? [String: Any])?["id"] as? Int))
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

    private func launch(reset: Bool = false, failSaves: Int = 0, skipOnboarding: Bool = true) -> XCUIApplication {
        let app = XCUIApplication()
        var args: [String] = []
        if reset { args += ["-beanlogResetForTesting"] }
        if failSaves > 0 { args += ["-bbFailSaves", String(failSaves)] }
        app.launchArguments = args
        app.launch()
        if skipOnboarding, app.buttons["Lewati"].waitForExistence(timeout: 4) { app.buttons["Lewati"].tap() }
        return app
    }

    private func openAccount(_ app: XCUIApplication) {
        if app.tabBars.buttons["Pagi"].exists, !app.buttons["Akun dan sinkron"].firstMatch.exists { goTab(app, "Pagi") }
        let b = app.buttons["Akun dan sinkron"].firstMatch
        let found = b.waitForExistence(timeout: 10)
        if !found { shot(app, "debug-no-account-button") }
        XCTAssertTrue(found, "account button")
        b.tap()
        XCTAssertTrue(app.buttons["account.close"].waitForExistence(timeout: 10))
    }

    private func closeSheet(_ app: XCUIApplication) {
        let close = app.buttons["account.close"]
        let account = app.buttons["Akun dan sinkron"].firstMatch
        for attempt in 0..<4 {
            if account.exists && !close.exists { break }
            if !close.isHittable { app.swipeDown(); sleep(1) }
            if close.isHittable { close.tap() }
            else if attempt == 3 { close.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6)).tap() }
            sleep(1)
        }
        XCTAssertTrue(account.waitForExistence(timeout: 8), "account sheet closed")
    }

    /// Taps a tab and makes sure it became selected (a closing sheet can swallow the first tap).
    private func goTab(_ app: XCUIApplication, _ name: String) {
        let tab = app.tabBars.buttons[name]
        XCTAssertTrue(tab.waitForExistence(timeout: 10), "tab \(name)")
        for _ in 0..<4 {
            if tab.isSelected { return }
            if tab.isHittable { tab.tap() }
            usleep(700_000)
        }
        // On iOS 26 the floating tab bar can report isSelected late; the next assertion checks the screen.
    }

    private func scrollTo(_ el: XCUIElement, in app: XCUIApplication, maxSwipes: Int = 8) {
        var n = 0
        while !(el.exists && el.isHittable) && n < maxSwipes { app.swipeUp(); n += 1 }
    }

    private func declineSavePassword(_ app: XCUIApplication) {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        for candidate in [app.buttons["Not Now"], springboard.buttons["Not Now"]] where candidate.waitForExistence(timeout: 2) {
            candidate.tap()
            break
        }
    }

    /// Signs in from the account sheet (the server is fixed in a beta build), leaving the sheet open.
    private func signIn(_ app: XCUIApplication, _ email: String, _ password: String) {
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

    private func signInAndClose(_ app: XCUIApplication, _ email: String, _ password: String) {
        openAccount(app)
        signIn(app, email, password)
        closeSheet(app)
    }

    private func useBag(_ app: XCUIApplication, coffee: String) {
        goTab(app, "Beans")
        let seen = element(app, containing: coffee).waitForExistence(timeout: 25)
        if !seen { shot(app, "debug-useBag-\(coffee.prefix(6))") }
        XCTAssertTrue(seen, "\(coffee) synced")
        app.buttons["bag.use.\(coffee)"].tap()
        XCTAssertTrue(app.buttons["bag.release.\(coffee)"].waitForExistence(timeout: 5))
    }

    /// Home -> timer -> start -> run `seconds` -> close -> the save sheet is open.
    private func brewToSaveSheet(_ app: XCUIApplication, seconds: UInt32 = 3) {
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

    private func syncNow(_ app: XCUIApplication) {
        goTab(app, "Pagi")
        openAccount(app)
        let b = app.buttons["beanlog.syncNow"]
        scrollTo(b, in: app)
        if b.waitForExistence(timeout: 5), b.isEnabled { b.tap() }
        sleep(2)
        closeSheet(app)
    }

    private func labelSeconds(_ s: String) -> Int? {
        guard let r = s.range(of: #"\d+:\d{2}"#, options: .regularExpression) else { return nil }
        let p = s[r].split(separator: ":").compactMap { Int($0) }
        return p.count == 2 ? p[0] * 60 + p[1] : nil
    }

    // MARK: 1. beta mode (first launch, nothing personal, no legacy sync)

    func testBetaModeHidesLegacySyncAndPersonalSeed() throws {
        try XCTSkipUnless(env["BEANLOG_E2E_EXPECT_BETA"] == "1", "needs a beta build (BEANLOG_BETA_SERVER)")
        let app = launch(reset: true, skipOnboarding: false)
        XCTAssertTrue(app.buttons["Lewati"].waitForExistence(timeout: 10), "first launch shows onboarding")
        shot(app, "b01-first-launch-onboarding")
        app.buttons["Lewati"].tap()
        XCTAssertTrue(app.buttons["Akun dan sinkron"].firstMatch.waitForExistence(timeout: 10))
        XCTAssertFalse(element(app, containing: "Kiigung").exists, "no personal display name seeded")
        shot(app, "b02-home-empty-beta")
        goTab(app, "Beans")
        sleep(1)
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'bag.use.'")).count, 0)
        shot(app, "b03-beans-empty-beta")
        goTab(app, "Pagi")
        openAccount(app)
        XCTAssertTrue(app.staticTexts["beanlog.server.fixed"].waitForExistence(timeout: 5), "server is fixed")
        XCTAssertFalse(app.textFields["beanlog.server"].exists, "no editable server field")
        XCTAssertTrue(element(app, containing: "Build beta").exists)
        XCTAssertFalse(element(app, containing: "Alamat server").exists, "legacy Vapor server card is hidden")
        XCTAssertFalse(element(app, containing: "localhost:8080").exists)
        XCTAssertFalse(app.textFields["http://192.168.1.10:8080"].exists)
        shot(app, "b04-account-beta")
    }

    // MARK: 2. privacy, limits, feedback

    func testPrivacyLimitsAndFeedbackScreens() throws {
        let app = launch(reset: true)
        openAccount(app)
        let limits = app.buttons["beta.limits"]
        scrollTo(limits, in: app)
        limits.tap()
        XCTAssertTrue(element(app, containing: "bisa kehilangan data").waitForExistence(timeout: 5))
        shot(app, "p01-limits")
        app.buttons["beta.sheet.close"].tap()
        let privacy = app.buttons["beta.privacy"]
        scrollTo(privacy, in: app)
        privacy.tap()
        XCTAssertTrue(element(app, containing: "Argon2id").waitForExistence(timeout: 5))
        shot(app, "p02-privacy")
        app.buttons["beta.sheet.close"].tap()
        let fb = app.buttons["beta.feedback"]
        scrollTo(fb, in: app)
        fb.tap()
        XCTAssertTrue(app.staticTexts["feedback.needsAccount"].waitForExistence(timeout: 5), "signed out: feedback says it needs an account")
        XCTAssertFalse(app.buttons["feedback.send"].isEnabled)
        app.buttons["beta.sheet.close"].tap()
        closeSheet(app)

        signInAndClose(app, emailA, passA)
        openAccount(app)
        let fb2 = app.buttons["beta.feedback"]
        scrollTo(fb2, in: app)
        fb2.tap()
        let msg = app.descendants(matching: .any).matching(identifier: "feedback.message").firstMatch
        XCTAssertTrue(msg.waitForExistence(timeout: 5))
        msg.tap(); msg.typeText("Uji umpan balik \(run)")
        app.buttons["feedback.send"].tap()
        XCTAssertTrue(app.staticTexts["feedback.sent"].waitForExistence(timeout: 15), "feedback accepted by the server")
        shot(app, "p03-feedback-sent")
    }

    // MARK: 3. timer survives termination

    func testBrewTimerSurvivesTerminationAndResumes() throws {
        var app = launch(reset: true)
        goTab(app, "Resep")
        let first = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Hoffmann'")).firstMatch
        XCTAssertTrue(first.waitForExistence(timeout: 10)); first.tap()
        let go = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Seduh' OR label CONTAINS 'Mulai'")).firstMatch
        scrollTo(go, in: app)
        XCTAssertTrue(go.waitForExistence(timeout: 10)); go.tap()
        let start = app.buttons["Mulai"]
        XCTAssertTrue(start.waitForExistence(timeout: 10))
        start.tap()
        sleep(14)
        let before = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Waktu '")).firstMatch
        XCTAssertTrue(before.waitForExistence(timeout: 5))
        let t0 = labelSeconds(before.label) ?? -1
        XCTAssertGreaterThanOrEqual(t0, 13)
        shot(app, "t01-timer-running")
        app.terminate()
        sleep(6)
        app = launch()
        let resumed = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Waktu '")).firstMatch
        XCTAssertTrue(resumed.waitForExistence(timeout: 15), "the brew screen came back by itself")
        let t1 = labelSeconds(resumed.label) ?? -1
        XCTAssertGreaterThanOrEqual(t1, t0 + 6, "timer kept counting wall-clock time while terminated (\(t0) -> \(t1))")
        XCTAssertTrue(app.buttons["Jeda"].exists, "still running")
        shot(app, "t02-timer-resumed-after-termination")
        app.buttons["Tutup"].firstMatch.tap()
        XCTAssertTrue(app.buttons["save.submit"].waitForExistence(timeout: 10))
    }

    // MARK: 4. the journey: sign in, sync, choose, brew offline, terminate, reconnect, stock, rating/note, desktop edit

    func testJourneyOfflineBrewRatingNoteStockAndDesktopEdit() throws {
        try deskLogin(emailA, passA)
        let coffeeName = "Beta Kopi \(run)"
        let (coffeeID, bagID) = try makeCoffeeWithBag(coffeeName)

        var app = launch(reset: true)
        signInAndClose(app, emailA, passA)
        shot(app, "j01-signed-in-home")
        useBag(app, coffee: coffeeName)
        XCTAssertTrue(element(app, containing: "250 g").exists, "synced stock 250 g")
        shot(app, "j02-beans-shelf")

        // Offline brew with a rating and a note.
        proxyControl("/__proxy/offline?on=1")
        brewToSaveSheet(app, seconds: 3)
        app.buttons["4 bintang"].tap()
        let note = app.descendants(matching: .any).matching(identifier: "save.note").firstMatch
        XCTAssertTrue(note.waitForExistence(timeout: 5))
        scrollTo(note, in: app)
        note.tap()
        sleep(1)
        note.typeText("Manis dan bersih \(run)")
        shot(app, "j03-save-sheet-rating-note")
        app.buttons["save.submit"].tap()
        XCTAssertTrue(app.staticTexts["save.savedLocally"].waitForExistence(timeout: 10), "saved on the phone, not claimed as synced")
        shot(app, "j04-saved-locally")
        app.buttons["Nanti saja"].tap()

        // Offline status and pending indicator appear on their own.
        let banner = app.staticTexts["connectivity.text"]
        XCTAssertTrue(banner.waitForExistence(timeout: 30), "offline/pending banner")
        let offlineSeen = NSPredicate(format: "label CONTAINS 'Offline'")
        let waitOffline = XCTNSPredicateExpectation(predicate: offlineSeen, object: banner)
        XCTAssertEqual(XCTWaiter.wait(for: [waitOffline], timeout: 30), .completed, "banner says Offline: \(banner.label)")
        XCTAssertTrue(banner.label.contains("1 menunggu sinkron"), "pending count shown: \(banner.label)")
        shot(app, "j05-offline-banner")

        // Terminate and relaunch while still offline: the brew is still queued.
        app.terminate()
        app = launch()
        goTab(app, "Jurnal")
        XCTAssertTrue(element(app, containing: "Menunggu sinkron").waitForExistence(timeout: 15))
        shot(app, "j06-after-relaunch-pending")

        // Reconnect.
        proxyControl("/__proxy/offline?on=0")
        goTab(app, "Pagi")
        syncNow(app)
        goTab(app, "Jurnal")
        XCTAssertTrue(element(app, containing: "Tersinkron, stok terpotong").waitForExistence(timeout: 40), "synced and deducted")
        shot(app, "j07-journal-synced")
        XCTAssertFalse(app.staticTexts["connectivity.text"].exists, "banner is gone when synced and online")

        // The server: 250 g bag, 20 g brew -> 230 g, exactly one brew and one consumption event.
        let (_, bag) = try desk("GET", "/bags/\(bagID)")
        XCTAssertEqual(bag["remaining_weight_mg"] as? Int, 230_000, "230 g left of 250 g")
        let (_, brews) = try desk("GET", "/brews?coffee_id=\(coffeeID)")
        let items = try XCTUnwrap(brews["items"] as? [[String: Any]])
        XCTAssertEqual(items.count, 1, "exactly one brew")
        XCTAssertEqual(items.first?["dose_mg"] as? Int, 20_000)
        let (_, events) = try desk("GET", "/bags/\(bagID)/events")
        let evItems = (events["items"] as? [[String: Any]]) ?? []
        let consumption = evItems.filter { ($0["event_type"] as? String) == "consumption" }
        XCTAssertEqual(consumption.count, 1, "exactly one consumption event: \(evItems.map { $0["event_type"] ?? "?" })")
        // Rating and note arrived accurately.
        let review = items.first?["review"] as? [String: Any]
        XCTAssertEqual(review?["rating_5"] as? Int, 4, "4 stars on the server")
        XCTAssertTrue((review?["notes"] as? String ?? "").contains("Manis dan bersih \(run)"), "note on the server: \(String(describing: review?["notes"]))")
        print("E2E-UI-EVIDENCE journey bag 250 -> \(bag["remaining_weight_mg"] ?? "?"), brews \(items.count), consumption events \(consumption.count), rating \(review?["rating_5"] ?? "?")")

        // A desktop edit reaches the phone.
        try desk("PATCH", "/coffees/\(coffeeID)", ["personal_notes": "Dari desktop \(run)"])
        syncNow(app)
        goTab(app, "Beans")
        XCTAssertTrue(element(app, containing: "Dari desktop \(run)").waitForExistence(timeout: 25), "desktop edit visible on the phone")
        shot(app, "j08-desktop-edit-on-phone")
    }

    // MARK: 5. session revocation, account switch, failed-save recovery

    func testSessionRevocationAccountSwitchAndFailedSaveRecovery() throws {
        try deskLogin(emailA, passA)
        let coffeeA = "Revoke Kopi \(run)"
        let (coffeeIDA, bagIDA) = try makeCoffeeWithBag(coffeeA)

        var app = launch(reset: true)
        signInAndClose(app, emailA, passA)
        useBag(app, coffee: coffeeA)

        // The server revokes this phone's session (as a "sign out everywhere" or a stolen-device action would).
        let (_, sessions) = try deskList("/auth/sessions")
        for s in sessions where (s["device_label"] as? String ?? "").hasPrefix("Brew Bench") && (s["current"] as? Bool) == false {
            try desk("DELETE", "/auth/sessions/\(s["public_id"] as? String ?? "")", expect: 200...299)
        }
        syncNow(app)
        openAccount(app)
        XCTAssertTrue(app.staticTexts["beanlog.sessionEnded"].waitForExistence(timeout: 15), "the phone learns the session ended")
        shot(app, "s01-session-ended")
        closeSheet(app)

        // Offline brewing keeps working with an ended session; nothing is lost.
        brewToSaveSheet(app, seconds: 3)
        app.buttons["5 bintang"].tap()
        app.buttons["save.submit"].tap()
        XCTAssertTrue(app.staticTexts["save.savedLocally"].waitForExistence(timeout: 10))
        app.buttons["Nanti saja"].tap()
        XCTAssertTrue(app.staticTexts["connectivity.text"].waitForExistence(timeout: 20), "pending indicator while the session is ended")

        // Sign in again with the same account: the same store resumes and sends the brew once.
        openAccount(app)
        let email = app.textFields["beanlog.email"]
        scrollTo(email, in: app)
        email.tap(); email.typeText(emailA)
        let pw = app.secureTextFields["beanlog.password"]
        scrollTo(pw, in: app)
        pw.tap(); pw.typeText(passA)
        let go = app.buttons["beanlog.signIn"]
        scrollTo(go, in: app)
        go.tap()
        declineSavePassword(app)
        XCTAssertFalse(app.staticTexts["beanlog.sessionEnded"].waitForExistence(timeout: 5), "session resumed")
        closeSheet(app)
        goTab(app, "Jurnal")
        XCTAssertTrue(element(app, containing: "Tersinkron, stok terpotong").waitForExistence(timeout: 40))
        let (_, bag1) = try desk("GET", "/bags/\(bagIDA)")
        XCTAssertEqual(bag1["remaining_weight_mg"] as? Int, 230_000, "one 20 g deduction after the session was re-established")

        // Failed local save: the sheet says so, keeps the draft, and a retry saves exactly once.
        app.terminate()
        app = launch(failSaves: 1)
        brewToSaveSheet(app, seconds: 3)
        app.buttons["3 bintang"].tap()
        app.buttons["save.submit"].tap()
        XCTAssertTrue(app.staticTexts["save.error"].waitForExistence(timeout: 10), "save failure is shown")
        XCTAssertFalse(app.staticTexts["save.savedLocally"].exists, "never claims it saved")
        shot(app, "s02-failed-save")
        XCTAssertTrue(app.buttons["Coba simpan lagi"].exists)
        app.buttons["save.submit"].tap()
        XCTAssertTrue(app.staticTexts["save.savedLocally"].waitForExistence(timeout: 10), "retry saved")
        app.buttons["Nanti saja"].tap()
        syncNow(app)
        goTab(app, "Jurnal")
        sleep(3)
        let (_, bag2) = try desk("GET", "/bags/\(bagIDA)")
        XCTAssertEqual(bag2["remaining_weight_mg"] as? Int, 210_000, "failed save + retry = exactly one more deduction (20 g)")
        let (_, brews) = try desk("GET", "/brews?coffee_id=\(coffeeIDA)")
        XCTAssertEqual((brews["items"] as? [[String: Any]])?.count, 2, "two brews in total, no ghost from the failed save")

        // Account switch: B's phone store is separate from A's.
        try deskLogin(emailB, passB)
        let coffeeB = "Switch Kopi \(run)"
        _ = try makeCoffeeWithBag(coffeeB)
        openAccount(app)
        let out = app.buttons["beanlog.signOut"]
        scrollTo(out, in: app)
        out.tap()
        app.buttons["beanlog.signOut.confirm"].firstMatch.tap()
        XCTAssertTrue(app.textFields["beanlog.email"].waitForExistence(timeout: 15), "signed out")
        signIn(app, emailB, passB)
        closeSheet(app)
        goTab(app, "Beans")
        XCTAssertTrue(element(app, containing: coffeeB).waitForExistence(timeout: 25), "B sees B's coffee")
        XCTAssertFalse(element(app, containing: coffeeA).exists, "B never sees A's coffee")
        shot(app, "s03-account-b-isolated")
        goTab(app, "Jurnal")
        XCTAssertFalse(element(app, containing: "Tersinkron").exists, "B's journal has none of A's brews")
        openAccount(app)
        scrollTo(app.buttons["beanlog.signOut"], in: app)
        app.buttons["beanlog.signOut"].tap()
        app.buttons["beanlog.signOut.confirm"].firstMatch.tap()
        XCTAssertTrue(app.textFields["beanlog.email"].waitForExistence(timeout: 15))
        signIn(app, emailA, passA)
        closeSheet(app)
        goTab(app, "Beans")
        XCTAssertTrue(element(app, containing: coffeeA).waitForExistence(timeout: 25), "A is back")
        XCTAssertFalse(element(app, containing: coffeeB).exists, "A never sees B's coffee")
        shot(app, "s04-account-a-back")
    }

    private func deskList(_ path: String) throws -> (Int, [[String: Any]]) {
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

    // MARK: 6. restore reconciliation (the proxy backs up and restores the disposable instance)

    func testRestoreReconciliationThroughTheApp() throws {
        try XCTSkipUnless(env["BEANLOG_E2E_HOOKS"] == "1", "needs the proxy backup/restore hooks")
        try deskLogin(emailA, passA)
        let coffee = "Restore Kopi \(run)"
        let (coffeeID, bagID) = try makeCoffeeWithBag(coffee)
        var app = launch(reset: true)
        signInAndClose(app, emailA, passA)
        useBag(app, coffee: coffee)

        // Take the backup, then brew once: this brew is acknowledged by the server and absent from the backup.
        XCTAssertEqual(proxyControl("/__proxy/hook?name=backup")["hook"] as? [String: Any] != nil, true)
        brewToSaveSheet(app, seconds: 3)
        app.buttons["save.submit"].tap()
        XCTAssertTrue(app.staticTexts["save.savedLocally"].waitForExistence(timeout: 10))
        app.buttons["Nanti saja"].tap()
        goTab(app, "Jurnal")
        let syncedLabel = element(app, containing: "Tersinkron, stok terpotong").waitForExistence(timeout: 40)
        if !syncedLabel { shot(app, "debug-restore-journal") }
        XCTAssertTrue(syncedLabel)
        let (_, before) = try desk("GET", "/bags/\(bagID)")
        XCTAssertEqual(before["remaining_weight_mg"] as? Int, 230_000)

        // Restore the server to the backup (the brew is gone, the bag is whole again, every session ended).
        let hook = proxyControl("/__proxy/hook?name=restore")["hook"] as? [String: Any]
        XCTAssertEqual(hook?["rc"] as? Int, 0, "restore hook ran: \(String(describing: hook))")
        try deskLogin(emailA, passA)
        let (_, restored) = try desk("GET", "/bags/\(bagID)")
        XCTAssertEqual(restored["remaining_weight_mg"] as? Int, 250_000, "the backup predates the brew")

        // The phone notices, asks to sign in again, bootstraps, and flags the brew as missing on the server.
        syncNow(app)
        openAccount(app)
        XCTAssertTrue(app.staticTexts["beanlog.sessionEnded"].waitForExistence(timeout: 20))
        let email = app.textFields["beanlog.email"]
        scrollTo(email, in: app)
        email.tap(); email.typeText(emailA)
        let pw = app.secureTextFields["beanlog.password"]
        scrollTo(pw, in: app)
        pw.tap(); pw.typeText(passA)
        let go = app.buttons["beanlog.signIn"]
        scrollTo(go, in: app)
        go.tap()
        declineSavePassword(app)
        let banner = app.staticTexts["restore.banner"]
        XCTAssertTrue(banner.waitForExistence(timeout: 30) || element(app, containing: "tidak ada di sana").waitForExistence(timeout: 5), "restore banner")
        shot(app, "r01-restore-banner")
        let open = app.buttons["restore.open"]
        scrollTo(open, in: app)
        open.tap()
        XCTAssertTrue(app.staticTexts["restore.missingBrew"].waitForExistence(timeout: 10))
        shot(app, "r02-restore-review")
        let resend = app.buttons["restore.resend"]
        XCTAssertTrue(resend.waitForExistence(timeout: 5))
        resend.tap()
        sleep(3)
        shot(app, "r03-after-resend")

        // The brew was never invented or duplicated: one brew, one deduction, nothing without the user's choice.
        let (_, after) = try desk("GET", "/bags/\(bagID)")
        XCTAssertEqual(after["remaining_weight_mg"] as? Int, 230_000, "resend deducts once")
        let (_, brews) = try desk("GET", "/brews?coffee_id=\(coffeeID)")
        XCTAssertEqual((brews["items"] as? [[String: Any]])?.count, 1)
    }

    // MARK: 7. in-app account deletion (needs the backend's DELETE /api/v1/account; skipped until it exists)

    func testDeleteAccountFromTheApp() throws {
        let email = env["BEANLOG_E2E_EMAIL3"] ?? ""
        let pass = env["BEANLOG_E2E_PASSWORD3"] ?? ""
        try XCTSkipIf(email.isEmpty || pass.isEmpty, "needs a third synthetic account (_EMAIL3/_PASSWORD3)")
        // Probe the backend: without a bearer, an existing route answers 401/403, a missing one 404/405.
        var probe = URLRequest(url: URL(string: direct + "/api/v1/account")!)
        probe.httpMethod = "DELETE"
        probe.setValue("1", forHTTPHeaderField: "X-BeanLog-CSRF")
        var code = 0
        let done = expectation(description: "probe")
        desktop.dataTask(with: probe) { _, r, _ in code = (r as? HTTPURLResponse)?.statusCode ?? 0; done.fulfill() }.resume()
        wait(for: [done], timeout: 10)
        try XCTSkipIf(code == 404 || code == 405, "backend has no DELETE /api/v1/account yet (status \(code))")

        try deskLogin(email, pass)
        let coffee = "Delete Kopi \(run)"
        _ = try makeCoffeeWithBag(coffee)
        var app = launch(reset: true)
        signInAndClose(app, email, pass)
        useBag(app, coffee: coffee)
        goTab(app, "Pagi")
        openAccount(app)
        let del = app.buttons["beta.deleteAccount"]
        scrollTo(del, in: app)
        del.tap()
        XCTAssertTrue(app.staticTexts["delete.warning"].waitForExistence(timeout: 5))
        shot(app, "d01-delete-screen")
        // Wrong password: nothing is deleted, in our own words.
        let pw = app.secureTextFields["delete.password"]
        pw.tap(); pw.typeText("Wrong-Password-12345")
        app.buttons["delete.confirm"].tap()
        app.buttons["delete.confirm.yes"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["delete.error"].waitForExistence(timeout: 15), "wrong password refused")
        XCTAssertTrue(element(app, containing: "Password salah").exists)
        // The typed password is still there as dots (not a blank field).
        XCTAssertFalse((pw.value as? String ?? "").isEmpty, "password field keeps its dots")
        XCTAssertNotEqual(pw.value as? String, "Password akun", "not showing the placeholder")
        shot(app, "d02-wrong-password")
        // Right password: account and local data are gone.
        pw.tap(); pw.press(forDuration: 1.0)
        if app.menuItems["Select All"].waitForExistence(timeout: 2) { app.menuItems["Select All"].tap() }
        pw.typeText(pass)
        app.buttons["delete.confirm"].tap()
        app.buttons["delete.confirm.yes"].firstMatch.tap()
        let signedOut = app.textFields["beanlog.email"]
        XCTAssertTrue(signedOut.waitForExistence(timeout: 30) || app.buttons["account.close"].waitForExistence(timeout: 5), "back to signed-out state")
        shot(app, "d03-after-delete")
        // The server no longer accepts the credentials.
        deskBearer = nil
        let (st, _) = try desk("POST", "/auth/login", ["email": email, "password": pass, "client": "mobile", "device_label": "x"], expect: 400...499)
        XCTAssertTrue((400...499).contains(st), "login after deletion fails (\(st))")
        app.terminate()
        app = launch()
        openAccount(app)
        XCTAssertTrue(app.textFields["beanlog.email"].waitForExistence(timeout: 10) || app.buttons["beanlog.signIn"].exists, "nothing left of the account on the phone")
        XCTAssertFalse(element(app, containing: email).exists)
    }
}
