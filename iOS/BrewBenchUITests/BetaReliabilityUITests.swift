import XCTest

/// Closed-beta reliability through the real app (BB-T3): recovery-code redemption and the lost-response retry.
/// Same environment as `BetaAcceptanceUITests`, plus (all synthetic, short-lived):
///   _EMAIL4 / _PASSWORD4        an account whose password is replaced through the recovery code
///   _EMAIL5 / _PASSWORD5        an account used only to show that an expired code is refused
///   _RECOVERY_VALID             a `blrc_` token for _EMAIL4 (issued by the operator CLI before the run)
///   _RECOVERY_EXPIRED           a token for _EMAIL5 issued with `--minutes 1`
///   _RECOVERY_EXPIRED_ISSUED    its issue time (Unix seconds); the test waits until it is really expired
///   _RECOVERY_WEAK              a token of a sixth account, only ever used with a too-short password (never spent)
final class BetaReliabilityUITests: LiveBetaUITestCase {
    private var emailD: String { env["BEANLOG_E2E_EMAIL4"] ?? "" }
    private var passD: String { env["BEANLOG_E2E_PASSWORD4"] ?? "" }
    private var validToken: String { env["BEANLOG_E2E_RECOVERY_VALID"] ?? "" }
    private var expiredToken: String { env["BEANLOG_E2E_RECOVERY_EXPIRED"] ?? "" }
    private var weakToken: String { env["BEANLOG_E2E_RECOVERY_WEAK"] ?? "" }
    private var expiredIssued: TimeInterval { TimeInterval(env["BEANLOG_E2E_RECOVERY_EXPIRED_ISSUED"] ?? "") ?? Date().timeIntervalSince1970 }

    private let codePlaceholder = "Kode pemulihan (blrc_...)"
    private let pwPlaceholder = "Password baru (min. 12 karakter)"

    // MARK: typing

    /// Fails the test (loudly, with the reason) instead of typing into whatever happens to have focus.
    private func focus(_ field: XCUIElement, in app: XCUIApplication) -> Bool {
        scrollTo(field, in: app)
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
        guard field.frame.maxY <= app.frame.height * 0.5 else {
            XCTFail("could not scroll \(field.identifier) into the upper half of the screen (maxY \(field.frame.maxY))")
            return false
        }
        let generate = app.buttons["GenerateStrongPasswordButton"]
        let own = app.buttons["Choose My Own Password"]
        for _ in 0..<3 {
            field.tap()
            guard field.elementType == .secureTextField else {
                if waitUntil(field, "hasKeyboardFocus == true", timeout: 5) { return true }
                continue
            }
            // A new-password field offers iOS "Automatic Strong Password" (intended product behaviour). It swallows typed
            // text, so decline it: iOS 26 shows a sheet with a Close button, iOS 17/18 a "Choose My Own Password" key.
            let settled = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
                generate.exists || own.exists || self.hasKeyboardFocus(field)
            }, object: nil)
            _ = XCTWaiter.wait(for: [settled], timeout: 5)
            if generate.exists {
                // The sheet's own Close button (identifier "xmark", label "Close", above the Fill button), not another xmark.
                let close = app.buttons.matching(NSPredicate(format: "identifier == 'xmark' AND label == 'Close'")).firstMatch
                guard close.exists, close.frame.minY < generate.frame.minY else {
                    XCTFail("the Strong Password sheet has no Close button above its Fill button")
                    return false
                }
                close.tap()
                _ = waitUntil(generate, "exists == false", timeout: 4)
                if hasKeyboardFocus(field) { return true }
                continue
            }
            if own.exists { own.tap() }
            if hasKeyboardFocus(field) { return true }
        }
        XCTFail("\(field.identifier) never got keyboard focus")
        return false
    }

    /// What a typing attempt left in the field.
    private struct Typed {
        let expected: Int
        let shown: Int          // characters in the field (one dot each for a secure field); -1 when the field never got focus
        let secure: Bool
        let ok: Bool            // a secure field shows one dot per character; a plain field holds exactly the typed text
        /// The one symptom that may be skipped on: a secure field that kept exactly one character of a longer password
        /// (the iOS strong-password autofill state seen on iOS 18 simulators). Any other mismatch is a failure.
        var isStrongPasswordSymptom: Bool { secure && !ok && expected > 1 && shown == 1 }
    }

    /// Types into an empty field; never edits in place (a 48-character code fills the whole field, so a tap would land
    /// mid-text), each attempt starts from a freshly opened sheet instead.
    private func typeInto(_ field: XCUIElement, in app: XCUIApplication, _ text: String) -> Typed {
        let secure = field.elementType == .secureTextField
        guard focus(field, in: app) else { return Typed(expected: text.count, shown: -1, secure: secure, ok: false) }
        // iOS 17/18 pre-fill a highlighted strong password on focus and swallow typing; deleting it returns to normal entry.
        if secure { field.typeText(XCUIKeyboardKey.delete.rawValue) }
        field.typeText(text)
        var value = (field.value as? String) ?? ""
        if value == pwPlaceholder || value == codePlaceholder { value = "" }   // an empty field reports its placeholder
        // The whole text, never a prefix: a recovery code cut short would still be refused with the same message as an
        // expired one. The app applies no formatting to the code field, so the field must hold exactly what was typed;
        // if it ever cannot, the failure carries the measured length.
        let ok = secure ? value.count == text.count : value == text
        if !ok { print("TYPE-MISMATCH \(field.identifier): expected \(text.count) characters, field shows \(value.count)") }
        return Typed(expected: text.count, shown: value.count, secure: secure, ok: ok)
    }

    // MARK: recovery code

    private func freshRecoveryForm(_ app: XCUIApplication, reopen: Bool) {
        if reopen { closeSheet(app) }
        openAccount(app)
        let toggle = app.buttons["beanlog.recovery.toggle"]
        scrollTo(toggle, in: app)
        toggle.tap()
        XCTAssertTrue(app.textFields["beanlog.recovery.code"].waitForExistence(timeout: 5))
    }

    private enum PasswordCheck {
        case nonEmpty   // the password is not what the step tests (an invalid or expired code): it only has to enable the button
        case exact      // the step tests this very password: the field must show one dot per typed character
    }

    private enum Redeem {
        case submitted
        case notSubmitted(Typed)
    }

    /// Opens a fresh form, types the code and the password, and taps Redeem **only if both typing checks passed**. A code
    /// that was not typed completely fails the test right there. A password that failed an `.exact` check is returned to
    /// the caller (which skips on the one known symptom and fails otherwise); nothing is submitted in either case, so a
    /// valid recovery code is never spent by a half-typed request.
    private func redeemAttempt(_ app: XCUIApplication, token: String, password: String, check: PasswordCheck, reopen: Bool) -> Redeem {
        freshRecoveryForm(app, reopen: reopen)
        let code = typeInto(app.textFields["beanlog.recovery.code"], in: app, token)
        XCTAssertTrue(code.ok, "the recovery code was typed completely (\(code.shown) of \(code.expected) characters); nothing was submitted")
        let pw = typeInto(app.secureTextFields["beanlog.recovery.password"], in: app, password)
        switch check {
        case .nonEmpty:
            XCTAssertGreaterThan(pw.shown, 0, "the password field took no characters; nothing was submitted")
        case .exact:
            if !pw.ok { return .notSubmitted(pw) }
        }
        let redeem = app.buttons["beanlog.recovery.redeem"]
        scrollTo(redeem, in: app)
        redeem.tap()
        return .submitted
    }

    /// An `.exact` attempt that must have been submitted: the one known autofill symptom skips (with the measured
    /// numbers), every other mismatch fails.
    private func requireSubmitted(_ result: Redeem, _ what: String) throws {
        guard case .notSubmitted(let typed) = result else { return }
        if typed.isStrongPasswordSymptom {
            throw XCTSkip("\(what): the new-password field kept \(typed.shown) of \(typed.expected) typed characters (iOS strong-password autofill state, seen on iOS 18 simulators); nothing was submitted")
        }
        XCTFail("\(what): the password field shows \(typed.shown) of \(typed.expected) typed characters and that is not the known autofill symptom; nothing was submitted")
    }

    /// The previous attempt's error stays on screen until the next answer replaces it: wait for the expected text.
    private func expectError(_ app: XCUIApplication, _ fragment: String, _ why: String) {
        let e = app.staticTexts["beanlog.error"]
        XCTAssertTrue(waitUntil(e, "label CONTAINS '\(fragment)'", timeout: 20),
                      "\(why): expected \"\(fragment)\", saw \"\(e.exists ? e.label : "no error")\"")
    }

    /// Runs on every iOS version: an invalid code and an expired code are refused in our own words. The password is not
    /// what these steps test, so it only has to be non-empty; the code must have been typed completely.
    func testRecoveryRejectsInvalidAndExpiredCodes() throws {
        try XCTSkipIf(expiredToken.isEmpty, "needs the recovery token _RECOVERY_EXPIRED")
        let app = launch(reset: true)

        // Invalid code: our own words, nothing changed.
        try requireSubmitted(redeemAttempt(app, token: "blrc_" + String(repeating: "x", count: 43), password: "Recovered-\(run)-Brew-12345", check: .nonEmpty, reopen: false), "invalid code")
        expectError(app, "Kode pemulihan tidak valid", "invalid code")
        XCTAssertFalse(app.staticTexts["beanlog.recovery.done"].exists)
        shot(app, "rc01-invalid-code")

        // Expired code (issued with 1 minute on the same machine as the server; wait until it really is).
        let wait = expiredIssued + 70 - Date().timeIntervalSince1970
        if wait > 0 { sleep(UInt32(wait.rounded(.up))) }
        try requireSubmitted(redeemAttempt(app, token: expiredToken, password: "Recovered-\(run)-Brew-12345", check: .nonEmpty, reopen: true), "expired code")
        expectError(app, "Kode pemulihan tidak valid", "expired code is refused the same way")
        XCTAssertFalse(app.staticTexts["beanlog.recovery.done"].exists)
        shot(app, "rc02-expired-code")
    }

    /// A valid code with a too-short password is refused and the code is not spent. The server checks the code first, so
    /// this answer also proves the code was typed correctly. The five-character `short` must really have been entered
    /// before anything is submitted; where iOS 18's autofill state keeps only one character the test skips (measured).
    func testRecoveryRejectsAWeakPassword() throws {
        try XCTSkipIf(weakToken.isEmpty, "needs the recovery token _RECOVERY_WEAK")
        let app = launch(reset: true)
        try requireSubmitted(redeemAttempt(app, token: weakToken, password: "short", check: .exact, reopen: false), "weak password")
        expectError(app, "terlalu pendek", "weak password")
        XCTAssertFalse(app.staticTexts["beanlog.recovery.done"].exists)
        shot(app, "rc03-weak-password")
    }

    /// A valid code with a good password replaces the password; the code works once; then sign-in with the new password.
    /// Skipped only on the measured iOS strong-password symptom, never on an OS version, and never after submitting.
    func testRecoverySuccessAndSignInAfterwards() throws {
        try XCTSkipIf(emailD.isEmpty || validToken.isEmpty, "needs _EMAIL4/_PASSWORD4 and _RECOVERY_VALID")
        let newPassword = "Recovered-\(run)-\(UUID().uuidString.prefix(8))-Brew"
        let app = launch(reset: true)
        let code = app.textFields["beanlog.recovery.code"]
        let pw = app.secureTextFields["beanlog.recovery.password"]

        // Valid code, good password: done, the fields are cleared.
        try requireSubmitted(redeemAttempt(app, token: validToken, password: newPassword, check: .exact, reopen: false), "valid code")
        let done = app.staticTexts["beanlog.recovery.done"]
        XCTAssertTrue(done.waitForExistence(timeout: 15), "password replaced")
        XCTAssertFalse(app.staticTexts["beanlog.error"].exists, "no stale error next to the success text")
        XCTAssertEqual(code.value as? String, codePlaceholder, "code field cleared")
        XCTAssertEqual(pw.value as? String, pwPlaceholder, "password field cleared")
        shot(app, "rc04-recovered")

        // The code works once.
        try requireSubmitted(redeemAttempt(app, token: validToken, password: newPassword, check: .exact, reopen: true), "spent code")
        expectError(app, "Kode pemulihan tidak valid", "a spent code is refused")

        // The server: the old password is gone, the new one works.
        deskBearer = nil
        try desk("POST", "/auth/login", ["email": emailD, "password": passD, "client": "mobile", "device_label": "UI harness"], expect: 400...499)
        try deskLogin(emailD, newPassword)

        // Sign in from the app: the old password is refused, the recovered one works.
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
