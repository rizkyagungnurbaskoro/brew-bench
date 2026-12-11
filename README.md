# Brew Bench

Hub seduh kopi pribadi: 24 resep V60, Hario Switch, dan espresso yang angkanya ikut menyesuaikan dosis, roast, dan rasio, plus mode brew dengan timer, jurnal, rak beans, dan sinkron antar perangkat.

> **Status:** CI hijau di tiga job: engine (Node), server (Swift 6.0, Linux), dan app iOS (build + tes di simulator). Yang belum pernah dilakukan: dijalankan di perangkat nyata dan dipakai harian, jadi tampilan dan alur tetap perlu dicoba langsung dan disesuaikan.

## Isi repo

| Folder | Isi |
| --- | --- |
| `engine/` | Sumber kebenaran logika resep (`engine.js`) dan tes Node. Fixture `golden.json` dipakai tes iOS. |
| `Shared/` | Package Swift `BrewShared`: DTO dan format JSON yang dipakai server dan app. |
| `Server/` | API Vapor 4 + Fluent. Postgres lewat `DATABASE_URL`, kalau kosong pakai SQLite. |
| `iOS/` | App SwiftUI + SwiftData, iOS 17. Proyek dibuat dengan XcodeGen. |
| `.github/workflows/ci.yml` | Tes engine, server, dan app. |

Engine resep sengaja satu file JavaScript yang dijalankan lewat JavaScriptCore di iOS. Yang dijalankan hanya `engine.js` yang dibundel di app (sejak Fase 7E tidak ada skrip unduhan yang dieksekusi; `GET /v1/engine` masih disajikan server tapi tidak dipakai app). Mengubah resep berarti merilis app baru.

## BeanLog (mode tersambung)

Selain mode lokal dan sinkron Vapor, app bisa tersambung ke BeanLog Core (kontrak sinkron v1): Akun → BeanLog → *Masuk ke BeanLog*. Mode ini tidak pernah aktif sendiri, tidak mengunggah data lokal saat masuk, memakai penyimpanan terpisah per akun/ruang kerja, dan hanya menjalankan `engine.js` bawaan. Detail, cara menjalankan di simulator dengan BeanLog terisolasi, dan batasannya: [`docs/beanlog-integration.md`](docs/beanlog-integration.md).

## Menjalankan app (Mac)

```sh
brew install xcodegen
cd iOS
xcodegen generate
open BrewBench.xcodeproj
```

1. Pilih target `BrewBench`, tab Signing, pilih Team lo.
2. Run di iPhone. App langsung bisa dipakai offline.
3. Kalau ada yang aneh di layar atau alur, catat dan perbaiki per layar.

## Menjalankan server

Dengan Docker (Postgres + API):

```sh
docker compose up --build
curl http://localhost:8080/v1/health
```

Tanpa Docker (SQLite, untuk dev):

```sh
cd Server
swift run App serve --hostname 0.0.0.0 --port 8080
```

Di app: Pagi, ikon akun, isi alamat server (misal `http://IP-Mac-lo:8080` di jaringan rumah), lalu daftar. Semua data lokal naik ke server pada login pertama.

Variabel lingkungan server: `DATABASE_URL` (Postgres), `PORT`, `LOG_LEVEL`.

## API ringkas (`/v1`)

| Method | Path | Fungsi |
| --- | --- | --- |
| POST | `/auth/register`, `/auth/login` | Email + password, balasan berisi token Bearer (90 hari). |
| POST | `/auth/logout` | Cabut token. |
| GET / DELETE | `/me` | Profil / hapus akun beserta data. |
| POST | `/sync` | Kirim perubahan lokal, terima perubahan server sejak `since`. |
| GET | `/export` | Semua data milik akun. |
| GET | `/engine` | Skrip engine resep dan versinya. |
| GET | `/health` | Cek hidup. |
| GET | `/catalog/version` | Versi katalog, jumlah entri, penyedia yang aktif. |
| GET | `/catalog/gear?type=&q=&page=&per=` | Alat (grinder, dripper, switch, scale, kettle, machine). ETag, maks 100 per halaman. |
| GET | `/catalog/beans?q=&origin=&process=&roast=` | Bean dari penyedia yang aktif, plus atribusi wajib. |
| POST | `/catalog/custom/sync` | Alat dan detail bean buatan pengguna, privat per akun (last-write-wins, soft delete). |

Katalog (`/v1/catalog`, dibatasi 120 permintaan per menit per IP) menggabungkan beberapa penyedia: seed kurasi
(`Server/Resources/catalog_seed.json`), entri buatan pengguna, dan coffeeDB untuk bean. Adapter coffeeDB **mati secara
default**; nyalakan dengan `COFFEEDB_ENABLED=1` dan `COFFEEDB_API_KEY=...` hanya setelah syaratnya cocok dengan pemakaian
lo (gratis untuk non-komersial dengan kredit, tanpa redistribusi dataset). Kunci tidak pernah dikirim ke app.

Seed katalog dibundel juga di app supaya picker jalan offline. Setelah mengubahnya, salin ke kedua tempat:

```sh
cp Server/Resources/catalog_seed.json iOS/BrewBench/Resources/catalog_seed.json
```

Sinkron memakai last-write-wins per baris berdasarkan `updatedAt`. Penghapusan adalah soft delete (`deletedAt`) supaya ikut tersebar ke perangkat lain.

## Tes

```sh
node engine/test.js                      # engine: 3.276 model, kontrak JSON, fixture golden
cd Shared && swift test
cd Server && swift test
cd iOS && xcodegen generate && xcodebuild test -scheme BrewBench -destination 'platform=iOS Simulator,name=iPhone 15'
```

Setelah mengubah `engine/engine.js`, salin ke dua tempat (CI mengecek kembarannya sama persis):

```sh
cp engine/engine.js Server/Resources/engine.js
cp engine/engine.js iOS/BrewBench/Resources/engine.js
node engine/test.js && cp engine/golden.json iOS/BrewBenchTests/Resources/golden.json
```

Mengubah engine butuh rilis app baru; app tidak mengambil engine dari server.

Mode BeanLog mengunci hash `engine.js` yang dipakai registry template BeanLog (`BLTemplates.registryEngineSHA256`). Kalau engine berubah, seduhan tetap terkirim tapi tanpa data template sampai registry BeanLog ikut diperbarui; tes `BeanLogTemplateTests` akan gagal sebagai pengingat.

## Deploy server

Image dibangun dari root repo: `docker build -f Server/Dockerfile .`. Jalankan di Fly.io, Railway, atau VPS apa saja dengan Postgres terkelola, pasang HTTPS di depannya (iOS menolak HTTP polos kecuali jaringan lokal), dan set `DATABASE_URL`.

## Roadmap

- Port engine ke Swift native, divalidasi dengan `golden.json`, supaya JavaScriptCore bisa dilepas.
- Sign in with Apple, dan reset password lewat email.
- Widget dan Live Activity untuk timer brew.
- Timbangan Bluetooth (Acaia, Felicita) untuk membaca gram langsung di mode brew.
- Foto bag beans dan statistik rasa per bean.
