# Brew Bench × BeanLog Core (Phase 7D)

Brew Bench can connect to a BeanLog Core server (sync contract v1, `docs/sync.md` and
`docs/contracts/sync-v1/` in the BeanLog repository). This document describes the connected
mode, what it guarantees, how to run it on a simulator against an isolated BeanLog, and what
is left for Phase 7E.

## 1. Three modes, kept apart

| Mode | Data | Server | Enabled by |
|---|---|---|---|
| Standalone | legacy SwiftData store (`default.store`) | none | default |
| Legacy sync | same legacy store | Vapor (`/v1`) | Akun → Masuk (unchanged) |
| **BeanLog** | one store per BeanLog workspace | BeanLog Core | Akun → BeanLog → *Masuk ke BeanLog* |

- BeanLog mode is never switched on automatically. Signing in uploads nothing: the
  workspace store starts empty and is filled from the server's bootstrap. Existing local
  records move only through the explicit, previewed import (§8).
- The legacy store, the Vapor client, adaptive recipes, the guided timer, the five tabs, the
  NB design system and the Indonesian copy are unchanged. In BeanLog mode Beans and Jurnal get
  a *BeanLog / lokal* switch; the local shelf and journal stay reachable and untouched.
- Bundle id stays `com.kiigung.brewbench`. The existing on-device store is not migrated.

## 2. Storage

`Application Support/BeanLog/v1/<sha256(server, account, workspace)[0..32]>/workspace.store`,
plus `owner.json` (the key the directory belongs to; a mismatch refuses to open). The
registry of known workspaces and the active one is non-secret UserDefaults
(`beanlog.v1.workspaces`, `beanlog.v1.active`). Records use BeanLog public UUIDs.

Models (`iOS/BrewBench/BeanLog/BLModels.swift`):
- server cache: roasters, coffees, bags (`remainingMg` = server ledger balance), equipment,
  recipes and versions, brews and brew observations, favourites. Pending-local coffees,
  roasters and bags (registered on the phone, not yet confirmed) carry `isPendingLocal`;
- `BLLocalBrew`: a brew made on this phone (id = the server brew id), its exact parameters,
  template run, actual dose, device-only 1–5 stars, tags/note, sync state, server outcome,
  stock conflict, the review base and any review conflict;
- `BLOperation`: the outbox (§4); `BLSyncState`: cursor, device id, registry, selection.

**Offline policy.**
- Session revoked or expired on the server: the workspace stays open, brewing keeps working
  offline, nothing queued is lost; sync resumes after signing in again to the same account.
  Another account opens its own store.
- Explicit sign-out: server logout, tokens deleted, back to local mode. The workspace store
  stays on disk with its pending operations until the same account signs in again, or the
  user deletes it explicitly ("Hapus data BeanLog dari HP ini" states how many unsent
  changes would be lost).

## 3. Authentication

- `POST /api/v1/auth/login` with `client: "mobile"`; bearer access (15 min) + refresh token.
- Tokens only in the Keychain (`com.kiigung.brewbench.beanlog`, account = workspace
  directory name, `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`). Never in
  UserDefaults or logs; `BLTokens` descriptions omit them.
- `BLAuthSession` (actor) serialises rotation: one refresh task shared by all callers; a
  caller whose expired token was already replaced gets the new one without a request.
  Proactive refresh 30 s before expiry; one retry after `401 access_expired`; any other 401
  ends the session (tokens deleted, queued work kept).
- Requests are pinned to the session's origin (scheme, host, port); redirects are refused;
  every request carries `X-BeanLog-CSRF: 1`.
- Release transport: HTTPS only. DEBUG builds additionally accept `http://` for loopback
  hosts (127.0.0.1, ::1, localhost) for the isolated simulator setup; nothing else.

## 4. Outbox and sync

- **Atomic local writes** (`BLWriter`): the local record and its operation are saved in one
  `save()`; on failure the context rolls back and the caller keeps the draft. The save
  sheet says "Tersimpan di HP · Menunggu sinkron" only after that save succeeded. The old
  silent `try? context.save()` in the save sheet is replaced by a recoverable error with
  retry in both modes.
- **Operations**: op UUID generated once, workspace owner, typed JSON payload, sequence,
  dependencies (a brew on a coffee/bag registered offline depends on its registration),
  attempts, next attempt, error, result.
- **Push**: due operations in sequence order, ≤50 per batch, dependencies first.
  Outcomes: `applied`; `recorded_with_conflict` (stock could not cover it: kept as an
  observation for reconciliation); `conflict` (`already_exists` = it is ours; stale review
  base = review conflict); `rejected` (never retried; dependants blocked); `retry` (backoff
  5 s · 2ⁿ, at most 30 min, never sooner than `retry_after_s`). Transport failures keep
  everything pending with the same op ids, so a lost response is answered by the server's
  replay and nothing is applied twice. BeanLog validates the whole batch envelope before
  applying anything, so a batch refused as a request (422) is resent one operation at a
  time; only an operation refused on its own is rejected. The writer removes NUL from user
  text before queuing.
- **Pull**: pages of the change feed; each page and its cursor are applied in one save
  (rollback on failure: the cursor never moves past unsaved data). Tombstones delete cached
  entities. `410 cursor_expired` (or `400 cursor_invalid`): the server cache is dropped
  (never local brews, pending registrations or the outbox) and bootstrapped again.
- **Order**: authoritative state always comes from the server's revisions; client
  timestamps are data (`brewed_at`), never ordering.
- **Triggers**: after each local write, when the network returns (`NWPathMonitor`), on
  foreground, every 60 s while operations are pending, and manually.

## 5. Brewing and stock

- Beans (BeanLog): coffees with roaster, process, notes, bags with roast date and rest, and
  **Stok tersinkron** = server balance. Unconfirmed local brews appear separately ("−18 g
  menunggu sinkron · Perkiraan …", "Perkiraan HP ini, belum dikonfirmasi server"). A bag
  registered on the phone shows "Menunggu konfirmasi server", never stock. Archived coffees
  and finished/cancelled bags are listed apart.
- The user picks the bag ("Pakai bag ini"); another bag is never chosen for them, also at
  save time. "Tanpa bag" records a brew without stock tracking.
- Save sheet (BeanLog): coffee, bag, actual dose, BeanLog grinder/brewer, the note that stars
  stay on the device. The brew records dose, timestamp, template id and engine version, the
  exact calculated parameters (template run), equipment, tags and note.
- States: *Tersimpan di HP · Menunggu sinkron* → *Tersinkron, stok terpotong* /
  *Tersinkron tanpa potong stok* / *Perlu rekonsiliasi stok* (shortfall shown, candidate bags
  from `bag-options`, guidance to the desktop *Brewing Lab → Mobile & import* resolution) /
  *Ditolak server* (date more than a day ahead: "Pakai waktu sekarang dan kirim lagi"
  resends with a new operation and the same brew id) / *Sudah direkonsiliasi*.
- The phone never invents purchases, never picks another bag and never shows stock below
  zero; deductions happen only on the server ledger.

## 6. Journal and reviews

- One list of brews made here and brews from BeanLog (desktop, import); a brew appears once
  (local and server copies share the id; a resolution's brew is shown as its observation).
- 1–5 stars stay on the device and are not converted to BeanLog's 1–10 enjoyment (BeanLog's
  own score is shown as "Nilai BeanLog n/10"). Unrated is "Belum dinilai".
- Review edits (tags, note) are queued with a per-field compare-and-set base (the server's
  last known values, chained across queued edits). A concurrent desktop edit returns
  `conflict`: nothing is overwritten; the phone keeps its text and offers *Pakai catatan
  saya* or *Pakai versi BeanLog* (the phone's text is then kept as "Catatan lama lo").
- Blind cupping is not exposed.

## 7. Recipe engine

- Connected mode runs only the bundled `engine.js` (`EngineStore.useBundledOnly`); the
  legacy Vapor `/v1/engine` download is skipped while connected and is never requested from
  BeanLog. Engine tests and the 96 golden cases are unchanged.
- A template run is attached only when the server's registry lists the template and the
  bundled engine's SHA-256 equals the registry's (`1e8516f7…3a88`); otherwise the brew is
  sent without template data and the save sheet says so. `BeanLogTemplateTests` checks all
  96 of BeanLog's golden cases against the runs the app builds.
- Saved BeanLog recipe versions (from the desktop) can be brewed in the same timer; they stay
  recipe versions (`recipe_version_id`), never converted into templates. Unsupported methods
  or step kinds are not shown.
- **Risk (legacy, unchanged):** in standalone/Vapor mode the app still adopts a newer
  `engine.js` served by the configured Vapor server (`/v1/engine`, validated by a health
  check, then executed in JavaScriptCore). Anyone controlling that server can change the
  executable recipe logic. Phase 7E should sign engine bundles or remove the download.

## 8. Migration plan (existing local history)

Account → BeanLog → *Pindahkan riwayat lokal ke BeanLog*:
1. builds the same JSON as the backup export from the legacy store (read-only);
2. *Cek dulu (dry run)*: BeanLog's `/imports/brewbench/validate` report, nothing written;
3. *Ya, impor sekarang*: atomic import. Original UUIDs, dates, 1–5 ratings, tags and notes
   are kept (the Brew Bench id is the import provenance `source.source_id`); beans create no
   bags and historical brews no deductions; re-importing creates nothing new. Cancelling
   before step 3 changes nothing anywhere.

Only synthetic fixtures were imported during this phase. No real device data was exported,
read or imported.

## 9. Running it (simulator, isolated BeanLog)

```sh
# BeanLog: isolated preview database (synthetic account) + backend on loopback
cd ~/Desktop/BeanLog/beanlog
BEANLOG_PREVIEW_DIR=/tmp/bl-e2e scripts/preview.sh setup
cd backend && BEANLOG_ENV=development BEANLOG_DATA_DIR=/tmp/bl-e2e \
  BEANLOG_DATABASE_URL=sqlite:////tmp/bl-e2e/beanlog.db \
  .venv/bin/python -m uvicorn app.main:app --host 127.0.0.1 --port 8071
# Brew Bench: dedicated simulator, debug build, server prefilled
cd ~/brew-bench/iOS && xcodegen generate
xcodebuild -project BrewBench.xcodeproj -scheme BrewBench \
  -destination 'platform=iOS Simulator,name=BrewBench 7D' -derivedDataPath /tmp/bb-dd build
xcrun simctl boot "BrewBench 7D"; open -a Simulator
xcrun simctl install "BrewBench 7D" /tmp/bb-dd/Build/Products/Debug-iphonesimulator/BrewBench.app
SIMCTL_CHILD_BEANLOG_DEV_SERVER=http://127.0.0.1:8071 \
  xcrun simctl launch "BrewBench 7D" com.kiigung.brewbench
```
Sign in with the synthetic account in `/tmp/bl-e2e/preview-account.txt`.
`-beanlogResetForTesting` (DEBUG only) forgets every BeanLog workspace on that simulator.

Tests:
- hermetic: `xcodebuild … test` (live and UI tests skip themselves);
- live E2E: `BeanLogLiveTests` with `TEST_RUNNER_BEANLOG_E2E_PROXY`, `_DIRECT`, `_EMAIL`,
  `_PASSWORD`, `_EMAIL2`, `_PASSWORD2`; the 410 test is orchestrated in two phases around
  `app.ops.sync_compact` (`BEANLOG_E2E_PHASE=A|B`, `BEANLOG_E2E_STATE`);
- UI round trip: `BrewBenchUITests` (same variables, optional `_SHOTS` directory).
A loopback fault proxy (offline, drop the next operations answer) sits between app and server.

## 10. Independent review (Phase 7D)

Three independent reviews (sync/outbox/persistence; auth/Keychain/isolation; inventory/
recipes/UX/legacy) of the first checkpoint. Material findings, all fixed with regression
tests (`BeanLogTests`) and re-verified live:
- a brew whose dependency was refused stayed "pending" forever → shown as not sent, with the
  reason; later brews on a refused registration are blocked too, not retried forever;
- `missing_dependency` retried forever (bag/coffee deleted on the desktop) → reported after
  8 attempts, with *Kirim tanpa bag*;
- review edits behind a refused or `already_exists` brew never reached the server → the
  resend carries the current review; `already_exists` satisfies dependants;
- a failing push stopped the pull and resent at once → the pull always runs; unexpected
  answers back off; 413 splits the batch; a 422 refuses exactly the operations it names
  (`operations[i]`), an unnamed 422 never becomes a permanent rejection; manual sync
  ignores backoff;
- a lost refresh answer led to refresh-token reuse (session revoked) → quick retries with
  the same token inside the server's 30 s grace, background-task assertion; a failed
  Keychain save is retried before the next request; sign-out during a refresh no longer
  brings tokens back;
- account switching: callbacks and sync reports are scoped to their workspace; the new
  workspace is prepared before the old one closes; switched-away and forgotten sessions are
  logged out on the server; one spelling per server address (default port, trailing dot);
- bags registered on the phone showed invented stock → no stock until the feed confirms it;
  finished bags and archived coffees are never preselected or sent;
- espresso yield was not sent → `water_mg` = yield; ratio follows the actual dose; saved
  recipes no longer record 0 °C, 0 clicks or a rounded dose;
- "use BeanLog's version" could drop the phone's text when only tags conflicted → the
  phone's note and tags are always kept; save sheet explains why a coffee is needed.

Accepted for Phase 7E (documented, not fixed): see below.

## 11. Limitations and Phase 7E

- Stars are device-only; BeanLog has no mobile 1–5 field for brews (schema change needed).
- Stock resolution happens on the desktop; the phone only explains and links.
- No background sync (BGTaskScheduler) yet; sync runs while the app is open.
- Equipment, recipes and coffees cannot be edited from the phone beyond registration and
  review edits; favourites and preferred recipes are not yet sent.
- Legacy Vapor engine download remains (§7); no signed engine bundles.
- Real-device connectivity (private network) and migration of real data are not done:
  they need the owner's decision (roadmap phases 5–6).
- The localisation boundary (`L10n.BeanLog`) holds the new strings; legacy screens still use
  inline Indonesian literals.
- After a server restore from backup (epoch rotation → 410), brews the server lost but this
  phone already saw as applied are not re-sent automatically; a post-rebootstrap check that
  re-queues them with their original op ids is needed.
- A review conflict whose current value the server omits (oversized) cannot show BeanLog's
  text; "keep mine" may conflict again until resolved on the desktop.
- Some server error details are shown as sent (English); map error codes to `L10n`.
- Token expiry uses the device clock (skew → extra rotations, never reuse).
- The outbox keeps finished operations (no pruning yet).
