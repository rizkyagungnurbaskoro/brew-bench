import XCTest

/// Closed-beta reliability through the real app (BB-T3): recovery-code redemption and the lost-response retry.
/// Same environment as `BetaAcceptanceUITests`, plus (all synthetic, short-lived):
///   _EMAIL4 / _PASSWORD4        an account whose password is replaced through the recovery code
///   _EMAIL5 / _PASSWORD5        an account used only to show that an expired code is refused
///   _RECOVERY_VALID             a `blrc_` token for _EMAIL4 (issued by the operator CLI before the run)
///   _RECOVERY_EXPIRED           a token for _EMAIL5 issued with `--minutes 1`
///   _RECOVERY_EXPIRED_ISSUED    its issue time (Unix seconds); the test waits until it is really expired
final class BetaReliabilityUITests: LiveBetaUITestCase {
    private var emailD: String { env["BEANLOG_E2E_EMAIL4"] ?? "" }
    private var passD: String { env["BEANLOG_E2E_PASSWORD4"] ?? "" }
    private var validToken: String { env["BEANLOG_E2E_RECOVERY_VALID"] ?? "" }
    private var expiredToken: String { env["BEANLOG_E2E_RECOVERY_EXPIRED"] ?? "" }
    private var expiredIssued: TimeInterval { TimeInterval(env["BEANLOG_E2E_RECOVERY_EXPIRED_ISSUED"] ?? "") ?? Date().timeIntervalSince1970 }

    /// Types into an empty field. (Fields are never edited in place: a 48-character code fills the whole field, so a
    /// tap lands mid-text and leaves leftovers. Each attempt starts from a freshly opened sheet instead.)
    private func typeInto(_ field: XCUIElement, in app: XCUIApplication, _ text: String) {
        scrollTo(field, in: app)
        for _ in 0..<3 {
            // Keep the field in the upper half of the screen, clear of the keyboard and its QuickType bar.
            var drags = 0
            while field.frame.maxY > app.frame.height * 0.5, drags < 6 {
                if app.keyboards.firstMatch.exists {
                    // A flick on the keyboard does nothing: drag the content from its right margin (no buttons there).
                    app.coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: 0.4))
                        .press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: 0.1)))
                } else {
                    app.swipeUp()
                }
                drags += 1
            }
            field.tap()
            // A new-password field offers iOS "Automatic Strong Password" (intended product behaviour). It swallows
            // typed text, so decline it: iOS 26 shows a sheet with a Close button, iOS 17/18 a "Choose My Own Password" key.
            guard field.elementType == .secureTextField else { break }
            if app.buttons["GenerateStrongPasswordButton"].waitForExistence(timeout: 2) {
                app.buttons.matching(identifier: "xmark").firstMatch.tap()
                _ = app.buttons["GenerateStrongPasswordButton"].waitForNonExistence(timeout: 4)
                // Closing the sheet leaves the field focused; only tap again when the keyboard is gone.
                if app.keyboards.firstMatch.waitForExistence(timeout: 2) { break }
                continue
            }
            let own = app.buttons["Choose My Own Password"]
            if own.waitForExistence(timeout: 3) { own.tap() }
            break
        }
        // iOS 17/18 pre-fill a highlighted strong password on focus and swallow typing; deleting it returns to normal entry.
        guard field.elementType == .secureTextField else { field.typeText(text); return }
        field.typeText(XCUIKeyboardKey.delete.rawValue)
        // iOS 18 can drop focus after the first character of a new password: type one, let iOS settle, focus the end, type the rest.
        field.typeText(String(text.prefix(1)))
        sleep(2)
        field.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        field.typeText(String(text.dropFirst()))
    }

    // MARK: recovery code: invalid, expired, weak password, valid, reuse, then sign-in

    func testRecoveryCodeInvalidExpiredValidAndSignInAfterwards() throws {
        try XCTSkipIf(emailD.isEmpty || validToken.isEmpty || expiredToken.isEmpty, "needs _EMAIL4/_PASSWORD4 and the recovery tokens")
        let newPassword = "Recovered-\(run)-\(UUID().uuidString.prefix(8))-Brew"
        let app = launch(reset: true)
        let code = app.textFields["beanlog.recovery.code"]
        let pw = app.secureTextFields["beanlog.recovery.password"]
        let redeem = app.buttons["beanlog.recovery.redeem"]
        let codePlaceholder = "Kode pemulihan (blrc_...)", pwPlaceholder = "Password baru (min. 12 karakter)"
        var sheetOpened = false

        /// A freshly opened account sheet with the recovery section expanded and empty.
        func freshRecoveryForm() {
            if sheetOpened { closeSheet(app) }
            openAccount(app)
            sheetOpened = true
            let toggle = app.buttons["beanlog.recovery.toggle"]
            scrollTo(toggle, in: app)
            toggle.tap()
            XCTAssertTrue(code.waitForExistence(timeout: 5))
        }
        func attempt(_ token: String, _ password: String) {
            freshRecoveryForm()
            scrollTo(code, in: app)
            typeInto(code, in: app, token)
            scrollTo(pw, in: app)
            typeInto(pw, in: app, password)
            scrollTo(redeem, in: app)
            redeem.tap()
        }
        func expectError(_ fragment: String, _ why: String) {
            let e = app.staticTexts["beanlog.error"]
            let match = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS %@", fragment), object: e)
            let ok = XCTWaiter.wait(for: [match], timeout: 20) == .completed
            XCTAssertTrue(ok, "\(why): expected \"\(fragment)\", saw \"\(e.exists ? e.label : "no error")\"")
        }

        // 1. Invalid code: our own words, nothing changed.
        attempt("blrc_" + String(repeating: "x", count: 43), newPassword)
        expectError("Kode pemulihan tidak valid", "invalid code")
        XCTAssertFalse(app.staticTexts["beanlog.recovery.done"].exists)
        shot(app, "rc01-invalid-code")

        // 2. Expired code (issued with 1 minute; wait until it really is).
        let wait = expiredIssued + 70 - Date().timeIntervalSince1970
        if wait > 0 { sleep(UInt32(wait.rounded(.up))) }
        attempt(expiredToken, newPassword)
        expectError("Kode pemulihan tidak valid", "expired code is refused the same way")
        XCTAssertFalse(app.staticTexts["beanlog.recovery.done"].exists)
        shot(app, "rc02-expired-code")

        // 3. Valid code, too-short password: refused and the code is not spent.
        attempt(validToken, "short")
        expectError("terlalu pendek", "weak password")
        XCTAssertFalse(app.staticTexts["beanlog.recovery.done"].exists)
        shot(app, "rc03-weak-password")

        // iOS 18 simulators keep the new-password field in the "Automatic Strong Password" state after the first typed
        // character, so XCUITest cannot enter a whole password there (seen on 18.2: the field keeps one character and the
        // app correctly answers "too short"). Steps 1-3 above ran; the success path is verified on iOS 17.4 and 26.3.
        if ProcessInfo.processInfo.operatingSystemVersion.majorVersion == 18 {
            throw XCTSkip("iOS 18: XCUITest cannot type into a new-password field (strong-password autofill); invalid/expired/weak steps passed")
        }

        // 4. Valid code, good password: done, the fields are cleared.
        attempt(validToken, newPassword)
        let done = app.staticTexts["beanlog.recovery.done"]
        XCTAssertTrue(done.waitForExistence(timeout: 15), "password replaced")
        XCTAssertFalse(app.staticTexts["beanlog.error"].exists, "no stale error next to the success text")
        XCTAssertEqual(code.value as? String, codePlaceholder, "code field cleared")
        XCTAssertEqual(pw.value as? String, pwPlaceholder, "password field cleared")
        shot(app, "rc04-recovered")

        // 5. The code works once.
        attempt(validToken, newPassword)
        expectError("Kode pemulihan tidak valid", "a spent code is refused")

        // 6. The server: the old password is gone, the new one works.
        deskBearer = nil
        try desk("POST", "/auth/login", ["email": emailD, "password": passD, "client": "mobile", "device_label": "UI harness"], expect: 400...499)
        try deskLogin(emailD, newPassword)

        // 7. Sign in from the app: the old password is refused, the recovered one works.
        func signInForm(_ password: String) {
            closeSheet(app)
            openAccount(app)
            let email = app.textFields["beanlog.email"]
            scrollTo(email, in: app)
            email.tap(); email.typeText(emailD)
            let field = app.secureTextFields["beanlog.password"]
            scrollTo(field, in: app)
            field.tap(); field.typeText(password)
            let go = app.buttons["beanlog.signIn"]
            scrollTo(go, in: app)
            go.tap()
        }
        signInForm(passD)
        XCTAssertTrue(app.staticTexts["beanlog.error"].waitForExistence(timeout: 15), "old password refused in the app")
        shot(app, "rc05-old-password-refused")
        XCTAssertFalse(app.staticTexts["beanlog.account"].exists)
        signInForm(newPassword)
        XCTAssertTrue(app.staticTexts["beanlog.account"].waitForExistence(timeout: 25), "signed in with the recovered password")
        declineSavePassword(app)
        shot(app, "rc06-signed-in-after-recovery")
    }

    // MARK: interrupted sync: the server applies the operations, the phone never hears the answer

    func testLostSyncResponseNeverDuplicatesOrDeductsTwice() throws {
        try deskLogin(emailA, passA)
        let coffee = "Lost Kopi \(run)"
        let (coffeeID, bagID) = try makeCoffeeWithBag(coffee)
        var app = launch(reset: true)
        signInAndClose(app, emailA, passA)
        useBag(app, coffee: coffee)

        // Brew offline, then come back online but lose the answer to the first push.
        proxyControl("/__proxy/offline?on=1")
        brewToSaveSheet(app, seconds: 3)
        app.buttons["save.submit"].tap()
        XCTAssertTrue(app.staticTexts["save.savedLocally"].waitForExistence(timeout: 10))
        app.buttons["Nanti saja"].tap()
        let before = proxyControl("/__proxy/stats")["dropped"] as? Int ?? 0
        proxyControl("/__proxy/drop_ops?n=1")
        proxyControl("/__proxy/offline?on=0")
        syncNow(app)
        let dropped = waitUntil(30) { (self.proxyControl("/__proxy/stats")["dropped"] as? Int ?? 0) > before }
        XCTAssertTrue(dropped, "the proxy dropped the answer of a push")
        shot(app, "lr01-after-dropped-answer")

        // The retry with the same operation id is answered by the server's replay: one brew, one deduction.
        goTab(app, "Jurnal")
        XCTAssertTrue(element(app, containing: "Tersinkron, stok terpotong").waitForExistence(timeout: 60), "retry settles the brew")
        shot(app, "lr02-retry-synced")
        var (_, bag) = try desk("GET", "/bags/\(bagID)")
        XCTAssertEqual(bag["remaining_weight_mg"] as? Int, 230_000, "a lost answer deducts once, not twice")
        var (_, brews) = try desk("GET", "/brews?coffee_id=\(coffeeID)")
        XCTAssertEqual((brews["items"] as? [[String: Any]])?.count, 1, "no duplicate brew")

        // Second brew: the answer is lost and the app is terminated before it can retry.
        proxyControl("/__proxy/offline?on=1")
        brewToSaveSheet(app, seconds: 3)
        app.buttons["save.submit"].tap()
        XCTAssertTrue(app.staticTexts["save.savedLocally"].waitForExistence(timeout: 10))
        app.buttons["Nanti saja"].tap()
        let before2 = proxyControl("/__proxy/stats")["dropped"] as? Int ?? 0
        proxyControl("/__proxy/drop_ops?n=1")
        proxyControl("/__proxy/offline?on=0")
        syncNow(app)
        XCTAssertTrue(waitUntil(30) { (self.proxyControl("/__proxy/stats")["dropped"] as? Int ?? 0) > before2 }, "second answer dropped")
        app.terminate()
        app = launch()
        goTab(app, "Jurnal")
        syncNow(app)
        goTab(app, "Jurnal")
        XCTAssertTrue(waitUntil(60) { !self.element(app, containing: "Menunggu sinkron").exists }, "nothing stays pending")
        (_, bag) = try desk("GET", "/bags/\(bagID)")
        XCTAssertEqual(bag["remaining_weight_mg"] as? Int, 210_000, "two brews, two deductions in total")
        (_, brews) = try desk("GET", "/brews?coffee_id=\(coffeeID)")
        XCTAssertEqual((brews["items"] as? [[String: Any]])?.count, 2, "two brews in total, no duplicate")
        let (_, events) = try desk("GET", "/bags/\(bagID)/events")
        let consumption = ((events["items"] as? [[String: Any]]) ?? []).filter { ($0["event_type"] as? String) == "consumption" }
        XCTAssertEqual(consumption.count, 2, "exactly two consumption events")
        shot(app, "lr03-after-termination-and-retry")
    }

    private func waitUntil(_ seconds: TimeInterval, _ condition: () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(seconds)
        while Date() < deadline {
            if condition() { return true }
            sleep(1)
        }
        return condition()
    }
}
