# Brew Bench

Hub seduh kopi pribadi: 24 resep V60, Hario Switch, dan espresso yang angkanya ikut menyesuaikan dosis, roast, dan rasio, plus mode brew dengan timer, jurnal, rak beans, dan sinkron antar perangkat.

> **Status jujur:** kode Swift (server dan iOS) ditulis tanpa compiler Swift, jadi belum pernah dikompilasi. Engine resep (JavaScript) sudah dites penuh. Jalankan CI atau build di Mac, lalu perbaiki error kompilasi yang muncul (kemungkinan kecil dan kecil-kecil). Lihat bagian "Langkah pertama".

## Isi repo

| Folder | Isi |
| --- | --- |
| `engine/` | Sumber kebenaran logika resep (`engine.js`) dan tes Node. Fixture `golden.json` dipakai tes iOS. |
| `Shared/` | Package Swift `BrewShared`: DTO dan format JSON yang dipakai server dan app. |
| `Server/` | API Vapor 4 + Fluent. Postgres lewat `DATABASE_URL`, kalau kosong pakai SQLite. |
| `iOS/` | App SwiftUI + SwiftData, iOS 17. Proyek dibuat dengan XcodeGen. |
| `.github/workflows/ci.yml` | Tes engine, server, dan app. |

Engine resep sengaja satu file JavaScript yang dijalankan lewat JavaScriptCore di iOS. Server menyajikannya di `GET /v1/engine`, jadi resep bisa diperbarui tanpa rilis app. Versi baru hanya dipakai kalau lebih tinggi dari versi bawaan dan lolos pemeriksaan di semua resep.

## Langkah pertama (Mac)

```sh
brew install xcodegen
cd iOS
xcodegen generate
open BrewBench.xcodeproj
```

1. Pilih target `BrewBench`, tab Signing, pilih Team lo.
2. Run di iPhone. App langsung bisa dipakai offline.
3. Kalau ada error kompilasi, kirim teks errornya, biasanya perbaikannya satu baris.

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

Naikkan `version` di engine kalau mau app yang sudah terpasang mengambil versi baru dari server.

## Deploy server

Image dibangun dari root repo: `docker build -f Server/Dockerfile .`. Jalankan di Fly.io, Railway, atau VPS apa saja dengan Postgres terkelola, pasang HTTPS di depannya (iOS menolak HTTP polos kecuali jaringan lokal), dan set `DATABASE_URL`.

## Roadmap

- Port engine ke Swift native, divalidasi dengan `golden.json`, supaya JavaScriptCore bisa dilepas.
- Sign in with Apple, dan reset password lewat email.
- Widget dan Live Activity untuk timer brew.
- Timbangan Bluetooth (Acaia, Felicita) untuk membaca gram langsung di mode brew.
- Foto bag beans dan statistik rasa per bean.
