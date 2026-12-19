# Brew Bench closed beta: TestFlight preparation

Status: **preparation only**. Nothing here has been uploaded, and no build from this repository has been
installed through TestFlight. Distribution signing needs the owner's paid Apple Developer membership and an
App Store Connect record (approval boundary). Placeholders in `[BRACKETS]` are owner inputs; no hostnames,
team ids or credentials belong in this file.

## 1. What was verified in the repository (simulator and unsigned builds only)

| Item | Evidence |
|---|---|
| Release compiles | `xcodebuild -configuration Release -sdk iphonesimulator CODE_SIGNING_ALLOWED=NO build` succeeds |
| Archive | `xcodebuild archive -destination generic/platform=iOS CODE_SIGNING_ALLOWED=NO` printed ARCHIVE SUCCEEDED (section 6) |
| Version numbers | `MARKETING_VERSION` / `CURRENT_PROJECT_VERSION` build settings reach `CFBundleShortVersionString` / `CFBundleVersion` |
| Export compliance | `ITSAppUsesNonExemptEncryption = false` (the app uses only HTTPS and the system Keychain) |
| ATS | Release Info.plist has **no** `NSAppTransportSecurity` key (HTTPS only). The loopback http exception is added by a Debug-only build phase |
| Privacy manifest | `PrivacyInfo.xcprivacy`: no tracking, no tracking domains, collected data declared as Email Address, User ID (the server-side account identifier) and Other User Content (all linked, app functionality, not tracking; User ID was added conservatively because the account's public id is kept with the workspace and the account is identified by it), one required-reason API: UserDefaults `CA92.1` (own-app access). A source search found no use of file-timestamp, boot-time or disk-space APIs. No third-party SDKs |
| Permission strings | None needed: no camera, photos, location, contacts, microphone or notifications are used |
| Icon | One 1024x1024 PNG, no alpha channel |
| Beta server | Fixed at build time (`BEANLOG_BETA_SERVER`), HTTPS enforced in Release, never typed by testers |
| Legacy Vapor sync, owner seed beans and display name | Absent in beta builds (UI test `testBetaModeHidesLegacySyncAndPersonalSeed`) |
| Account deletion in the app | Account, then Hapus akun (password required), wired to `DELETE /api/v1/account` (App Store guideline 5.1.1(v)) |
| Privacy notice | In-app summary plus an optional HTTPS link (`BEANLOG_PRIVACY_URL`) |

The required-reason list was checked against Apple's "Describing use of required reason API" page; re-check it
before each submission because Apple extends it.

## 2. Build commands (on the owner's Mac, with the owner's signing; never commit values)

```sh
cd iOS && xcodegen generate
xcodebuild -project BrewBench.xcodeproj -scheme BrewBench -configuration Release \
  -destination 'generic/platform=iOS' -archivePath build/BrewBench.xcarchive \
  'BEANLOG_BETA_SERVER=https:/$()/[BETA HOST]' \
  'BEANLOG_PRIVACY_URL=https:/$()/[PRIVACY URL HOST AND PATH]' \
  MARKETING_VERSION=1.0 CURRENT_PROJECT_VERSION=[NEXT BUILD NUMBER] \
  DEVELOPMENT_TEAM="$DEVELOPMENT_TEAM" archive
```
`$()` stops `//` from starting a comment. Each upload needs a higher `CURRENT_PROJECT_VERSION`.
Bundle id: `com.kiigung.brewbench` is the production id. **Owner decision:** keep it for TestFlight (so beta data
and the future App Store app share the id) or use a separate beta id; the `.dev` id belongs to the personal build.

## 3. Beta app description (App Store Connect, "Beta App Description")

> Brew Bench helps you brew better coffee: adaptive V60, Switch and espresso recipes with a step timer,
> a brew journal and a bag shelf. In this beta it connects to a private BeanLog account so your beans, bags,
> brews, ratings and notes sync with the BeanLog web app, including brews made offline. The beta is
> invitation only and can lose data. The interface is in Indonesian.

"What to test": sign in; pick a coffee and bag; brew with the timer; finish a brew with the phone offline and
see it sync later; check the bag weight drops once; rate and add a note; send feedback from Akun.

## 4. Review notes (App Review Information)

- The app needs an account on a private server; registration is by invitation only and happens on the web.
  A **reviewer account** is provided below. Sign-in: Akun (top right) then BeanLog, enter the e-mail and password.
- No in-app purchases, advertising, tracking or third-party SDKs.
- Account deletion: Akun, scroll to "Beta, privasi, dan akun", "Hapus akun", enter the password, confirm.
- Data export: same card, "Ekspor data gue".
- Contact: `[OWNER CONTACT E-MAIL AND PHONE]`.
- Sign-in credentials: `[REVIEWER E-MAIL]` / `[REVIEWER PASSWORD]` (enter in App Store Connect only).

### Reviewer account procedure (operator, on the server host)
1. Pick a synthetic address you control, for example `reviewer-[date]@[your domain]`.
2. `python -m app.identity.admin create-account --email <address> --password-stdin --name "App Review"`
   (type a long random password on stdin; it is never written to disk or this repository).
3. Sign in once on the web and add one roaster, one coffee and a 250 g bag so the reviewer can complete a brew.
4. Paste the address and password into App Store Connect "Sign-in required". Keep the account until the
   review finishes; then `delete-account` it or rotate the password with `reset-password`.
5. Never reuse a tester's or the owner's personal account.

## 5. External tester instructions

1. Install TestFlight from the App Store; open the invitation link you were sent; Install.
2. Create your BeanLog account in the browser at `[BETA ADDRESS]` with your invite code (once only).
3. Open Brew Bench: Akun, BeanLog, sign in. The server address is already filled in.
4. Add a roaster, coffee and bag on the web, brew in the app, and try one brew with airplane mode on.
5. Problems or ideas: Akun, Kirim masukan. Lost password: ask the operator for a one-time recovery code
   (Akun, BeanLog, "Punya kode pemulihan?"). To leave: Akun, Hapus akun.
Limits: beta can break and lose data; sync runs while the app is open; Indonesian UI.

## 6. Unsigned archive result (2026-12-17)

Command: `xcodebuild -scheme BrewBench -configuration Release -destination 'generic/platform=iOS' -archivePath ... 'BEANLOG_BETA_SERVER=https:/$()/beta.example.test' 'BEANLOG_PRIVACY_URL=https:/$()/example.test/privacy' CODE_SIGNING_ALLOWED=NO CODE_SIGN_IDENTITY="" archive`
-> **ARCHIVE SUCCEEDED**. Inspection of the archived `BrewBench.app`: `codesign` reports "not signed at all";
Info.plist has bundle id `com.kiigung.brewbench`, version 1.0 (1), `MinimumOSVersion 17.0`,
`ITSAppUsesNonExemptEncryption = 0`, `BLBetaServer`/`BLPrivacyURL` as passed (placeholders), and **no
`NSAppTransportSecurity` key**; `PrivacyInfo.xcprivacy` is bundled (UserDefaults CA92.1, collected data as in
section 1); the Debug-only fault hook (`InjectedSaveFailure`, `bbFailSaves`) and the loopback exception are absent.
An unsigned archive proves compilation and packaging only. It **cannot be uploaded or installed**, and was
never installed on any device.

## 7. Exact owner actions (nothing below was done)

1. Enrol in the Apple Developer Program (paid) and create the App Store Connect app record; choose the bundle id.
2. Decide and provision the public HTTPS beta host (BeanLog server, TLS ingress) and put its name in the build setting.
3. Publish the privacy notice (`docs/beta/privacy-and-terms.md` in the BeanLog repository, after your review) at a
   stable HTTPS URL; fill the owner placeholders in it; set `BEANLOG_PRIVACY_URL`.
4. In App Store Connect fill "App Privacy": data types Email Address, User ID and Other User Content (brews, notes,
   photos if used), linked to the user, for app functionality, not used for tracking; matches `PrivacyInfo.xcprivacy`.
5. Archive with your own signing, upload from Xcode or Transporter, wait for processing, answer the export
   compliance question (the plist key already answers it: no non-exempt encryption).
6. Create the reviewer account (section 4), fill review notes, add testers (external testing needs a Beta App Review).
7. Before inviting anyone, confirm the BeanLog server has the account deletion and recovery endpoints deployed
   (`docs/contracts/beta-account-api.md`), backups, and the `BEANLOG_FORWARDED_ALLOW_IPS` setting.
8. `Server/Package.resolved` is tracked and was resolved using the existing Swift 6.0 CI toolchain; no Swift 6.2 upgrade is part of this beta. See the H-5 note in `docs/beanlog-integration.md`.

## 8. Not verified

Installation through TestFlight, App Review acceptance, behaviour on a physical device after these changes,
the real beta host (TLS, ATS in production), background delivery of notifications (none are used).

## 9. Simulator acceptance (BB-T3, 2026-12-18)

Run on simulators created for the task (iPhone 15 on iOS 17.4, 18.2 and 26.3), against a disposable BeanLog (synthetic
accounts only, SQLite, loopback) behind `iOS/Tools/faultproxy.py`. Nothing here ran on a physical device or a real server.
Results of the final code (hermetic run on `2f42e4c`; live run on the commit after it, which only changes a test helper):

| OS | Hermetic (`xcodebuild test`, unsigned) | Live UI + `BeanLogLiveTests` (beta build, ad-hoc signed) |
|---|---|---|
| 17.4 | 159 passed, 0 failed, 27 skipped | 18 passed, 0 failed, 6 skipped |
| 18.2 | 159 passed, 0 failed, 27 skipped | 16 passed, 0 failed, 8 skipped (the weak-password and the valid-code recovery tests skip on the iOS strong-password symptom, below) |
| 26.3 | 159 passed, 0 failed, 27 skipped | 18 passed, 0 failed, 6 skipped |

The skipped hermetic and live tests are environment gates (no backend configured, phase-orchestrated `BeanLogLiveTests` 410 cursor and
restore R1-R3, the restore UI test needing the backup/restore hooks); the two extra live skips on 18.2 are the measured symptom below.
The earlier iOS 17.4 blocker (failed-save ghost insert) is fixed on this line: `testFailedSaveLeavesNothingBehind` and
`testPersistenceFailureNeitherAppliesPageNorAdvancesCursor` pass on 17.4. CI runs only the hermetic job, so none of the live results above are
produced by CI. Earlier runs of this line that were not green (a harness flake in the delete-account test on 26.3 and a `syncNow` wait that could not
succeed after a revoked session) were fixed in the test helpers, not in the app, and re-run green.

Covered through the real app (screens inspected): account deletion (secure entry, wrong password, empty field after reopening, account
leaves the saved-accounts list), recovery code (invalid and expired on every OS; too-short password and valid-then-sign-in where the password field can be
filled, spent code), account switching and cache isolation, sign-in, sign-out, revoked session, failed-save recovery, offline brew syncing once, timer across
termination, exactly-once bag deduction including a lost sync answer (with and without the app terminated before the retry), empty and error
states. Token rotation is exercised by `BeanLogLiveTests.testAccountsAndServersAreIsolatedAndRotationIsSerial` (no UI test: the access token lives 15 minutes).

Findings:
- **Fixed (product):** a refused Keychain write showed "The operation couldn't be completed. (BrewBench.BLKeychainStore.KeychainError error 0.)"
  on the sign-in form. It now shows Indonesian text; only a locked Keychain (-25308) says to unlock the phone, every other status (for example -34018,
  missing entitlements) gets a neutral message. Unknown errors on the sign-in form also get generic copy instead of the platform description.
- **Fixed (product), failed local sign-in cleanup:** when the login succeeds but the session cannot be stored, the workspace store that this sign-in created is
  removed (a store that already existed is never deleted), and the logout of the new server session is reported as confirmed only on a 2xx answer
  (`LogoutOutcome`; a transport error or non-2xx is "unconfirmed"). Unit tests cover the store directory state for both cases and 2xx / non-2xx / transport failure.
- **Follow-up, not built:** an unconfirmed logout is not retried. The device drops its tokens, so the server session stays until it expires or is revoked
  from the web. A persistent retry (queue the revocation, retry with the refresh token) is out of scope for the beta; the user-facing error is unchanged.
- **Test setup, not a defect:** a simulator build made with `CODE_SIGNING_ALLOWED=NO` has no entitlements and cannot use the Keychain, so sign-in
  fails there. Live UI runs need `CODE_SIGNING_ALLOWED=YES CODE_SIGN_IDENTITY=-` (ad-hoc). Hermetic tests use an in-memory store and are unaffected.
- **Test harness:** the iOS 26 password-manager card ("Save Password?" or "Update Password?") can arrive late, can come twice in a row and covers the app; it is
  dismissed until it is really gone (bounded, failing with its title) and only when its title and its "Not Now" button are both present, so other system prompts are
  not dismissed silently. `goTab` fails with the tab's name; `syncNow` and the sheet waits use state predicates; a tap on an element at the very bottom edge
  missed on iOS 17.4, so the scroll helper keeps targets off the home indicator. Fixed waits that remain are scenario durations or have no state to wait on.
- **Not a defect:** `XCUIApplication.screenshot()` redacts secure fields, so XCTest images of the delete-password field are blank. A `simctl io screenshot`
  of the same state shows the dots (the field value is dots-only and the clear text appears nowhere in the accessibility tree).
- **Automation limit, iOS 18.x (and sometimes 17.4):** after the first typed character the new-password recovery field can stay in iOS "Automatic Strong
  Password" state and XCUITest cannot enter a whole password (the app answers "too short", correctly). The recovery form is submitted only when the typed
  password is verified; a secure field that kept exactly one character of a longer password skips with the measured numbers, every other mismatch fails.
  The invalid/expired-code test runs on every OS.
- **Observation, not changed (follow-up for the product owner):** iOS treats the recovery-code field as a user name above the new-password field. It offers the
  previous recovery code as a "Suggested User Name", and on 26.3 it offered "Update Password?" for a credential whose user name was the recovery code. A one-time
  code in the Passwords app is confusing; consider `.textContentType(.oneTimeCode)` (or no content type) on the code field and re-check.
- **Observation, not changed:** Keychain read failures and a refresh-token save failure are still silent (the session just shows as ended).
- Account tokens and passwords used in the runs were synthetic and are not recorded here.

### 9.1 Review-fix addendum (2026-12-19)

The candidate head moved from `5f08bc8` to `1b3d7ca`. Nothing above was rewritten.

- **BB-T3 round 4:** R2 now checks that the recovery code field holds the exact whole code typed (`31e82aa`). R3 waits on the UI and the server after Resend, with a bounded wait instead of a fixed sleep (`1db625e`). The recovery tests passed on iOS 17.4 and 26.3. On 18.2 they skip on the known strong-password symptom. R3 was not executed because the restore test skips in this environment. A Codex static check returned APPROVE.
- **Lockfile:** `Server/Package.resolved` is authoritative in CI and the Dockerfile (`d18725c`) and in the agent notes (`1b3d7ca`). The `swift:6.0-jammy` resolve was unchanged; Shared 6/6, Server 18/18, release build and image OK.
