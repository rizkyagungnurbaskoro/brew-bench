import XCTest

/// Closed-beta acceptance through the real app (Phase 8A). Run against a **beta build**
/// (`BEANLOG_BETA_SERVER` pointing at the loopback fault proxy) and a disposable BeanLog with
/// synthetic accounts. Skipped unless configured:
///   TEST_RUNNER_BEANLOG_E2E_PROXY, _DIRECT, _EMAIL, _PASSWORD (account A), _EMAIL2, _PASSWORD2 (account B),
///   _EXPECT_BETA=1 for the beta-mode test, optional _SHOTS (PNG directory), _HOOKS=1 when the proxy
///   can back up and restore the instance (`BB_PROXY_HOOK_BACKUP` / `_RESTORE` in faultproxy.py).
final class BetaAcceptanceUITests: LiveBetaUITestCase {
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
        XCTAssertTrue(element(app, containing: "Rak masih kosong").waitForExistence(timeout: 5), "the empty shelf state is shown")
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
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5), "the keyboard is up for the note")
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
        XCTAssertTrue(waitFor(timeout: 30) { !self.element(app, containing: "Menunggu sinkron").exists }, "nothing is left waiting to sync")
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
        // The resend is accepted locally at once (the brew leaves the missing list: its button goes away); the push to the
        // server runs in the background, so poll the bag until the one deduction shows instead of sleeping a fixed 3 s.
        XCTAssertTrue(waitUntil(resend, "exists == false", timeout: 10), "the resend was accepted: the brew left the missing list")
        shot(app, "r03-after-resend")
        let pushDeadline = Date().addingTimeInterval(60)
        while Date() < pushDeadline {
            let (_, now) = try desk("GET", "/bags/\(bagID)")
            if now["remaining_weight_mg"] as? Int == 230_000 { break }
            sleep(1)   // poll interval of a server-state wait, not a fixed delay
        }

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
        // Account A is signed in and out first, so it is a *saved* account on this phone when C is deleted.
        signInAndClose(app, emailA, passA)
        openAccount(app)
        let signOutA = app.buttons["beanlog.signOut"]
        scrollTo(signOutA, in: app)
        signOutA.tap()
        app.buttons["beanlog.signOut.confirm"].firstMatch.tap()
        XCTAssertTrue(app.textFields["beanlog.email"].waitForExistence(timeout: 15), "signed out of A")
        closeSheet(app)
        signInAndClose(app, email, pass)
        useBag(app, coffee: coffee)
        goTab(app, "Pagi")
        openAccount(app)
        // While C is active the saved list shows A (the other account) and never C.
        XCTAssertTrue(element(app, containing: emailA).waitForExistence(timeout: 5), "A is listed under 'Tersimpan di HP ini'")
        XCTAssertFalse(element(app, containing: email).exists, "the active account is not in the saved list")
        let del = app.buttons["beta.deleteAccount"]
        scrollTo(del, in: app)
        del.tap()
        XCTAssertTrue(app.staticTexts["delete.warning"].waitForExistence(timeout: 5))
        shot(app, "d01-delete-screen")
        // Secure entry: the field is a secure text field and shows dots, never the typed text.
        let pw = app.secureTextFields["delete.password"]
        let wrong = "Wrong-Password-12345"
        pw.tap(); pw.typeText(wrong)
        let dots = pw.value as? String ?? ""
        XCTAssertFalse(dots.isEmpty, "password field shows dots")
        XCTAssertTrue(dots.allSatisfy { $0 == "\u{2022}" }, "only dots, no clear text: \(dots)")
        XCTAssertFalse(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", wrong, wrong)).firstMatch.exists, "typed password is nowhere in the accessibility tree")
        // Note: XCUIApplication.screenshot() redacts the content of secure fields, so this image shows an empty field even
        // though the dots are drawn on screen (confirmed with `simctl io screenshot`); the value assertion above is the check.
        shot(app, "d01b-password-dots")
        // Wrong password: nothing is deleted, in our own words.
        app.buttons["delete.confirm"].tap()
        app.buttons["delete.confirm.yes"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["delete.error"].waitForExistence(timeout: 15), "wrong password refused")
        XCTAssertTrue(element(app, containing: "Password salah").exists)
        // The typed password is still there as dots (not a blank field).
        XCTAssertFalse((pw.value as? String ?? "").isEmpty, "password field keeps its dots")
        XCTAssertNotEqual(pw.value as? String, "Password akun", "not showing the placeholder")
        // No autofill leak: iOS never offers to save this as a password.
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        XCTAssertFalse(springboard.buttons["Save Password"].exists || app.buttons["Save Password"].exists, "no save-password offer")
        shot(app, "d02-wrong-password")
        // Closing and reopening the sheet starts with an empty field: nothing is remembered.
        app.buttons["beta.sheet.close"].tap()
        XCTAssertTrue(del.waitForExistence(timeout: 5))
        scrollTo(del, in: app)
        del.tap()
        let reopened = app.secureTextFields["delete.password"]
        XCTAssertTrue(reopened.waitForExistence(timeout: 5))
        XCTAssertEqual(reopened.value as? String, "Password akun", "the field is empty again (placeholder only)")
        XCTAssertFalse(app.staticTexts["delete.error"].exists, "no stale error")
        // Right password: account and local data are gone.
        reopened.tap(); reopened.typeText(pass)
        app.buttons["delete.confirm"].tap()
        app.buttons["delete.confirm.yes"].firstMatch.tap()
        let signedOut = app.textFields["beanlog.email"]
        XCTAssertTrue(signedOut.waitForExistence(timeout: 30) || app.buttons["account.close"].waitForExistence(timeout: 5), "back to signed-out state")
        shot(app, "d03-after-delete")
        // The saved-accounts list: C is gone, A is still there.
        XCTAssertTrue(element(app, containing: emailA).waitForExistence(timeout: 5), "A is still saved on the phone")
        XCTAssertFalse(element(app, containing: email).exists, "the deleted account is not listed any more")
        shot(app, "d04-saved-accounts-after-delete")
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
