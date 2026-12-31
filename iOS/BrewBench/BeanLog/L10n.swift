import Foundation

/// Copy for BeanLog-connected mode. Indonesian today; every string sits behind this boundary
/// so English can be added later (String Catalog) without touching the views.
enum L10n {
    enum BeanLog {
        static let title = "BeanLog"
        static let connectTitle = "Sambungkan ke BeanLog"
        static let connectHint = "Mode terpisah dari data lokal dan server lama. Masuk tidak mengunggah data yang sudah ada di HP ini."
        static let serverField = "Alamat BeanLog (https://...)"
        static let email = "Email"
        static let password = "Password"
        static let signIn = "Masuk ke BeanLog"
        static let signingIn = "Menyambungkan..."
        static let signOut = "Keluar dari BeanLog"
        static let syncNow = "Sinkron sekarang"
        static let syncing = "Sinkron..."
        static let connectedAs = "Tersambung sebagai"
        static let workspace = "Ruang kerja"
        static let server = "Server"
        static let neverSynced = "Belum pernah sinkron"
        static func lastSync(_ rel: String) -> String { "Sinkron terakhir \(rel)" }
        static func pending(_ n: Int) -> String { n == 1 ? "1 perubahan menunggu sinkron" : "\(n) perubahan menunggu sinkron" }
        static let allSynced = "Semua tersinkron"
        // Restore reconciliation (Phase 7E)
        static let restoreTitle = "Cek setelah pemulihan server"
        static func restoreBanner(_ n: Int) -> String {
            "\(n) catatan dari HP ini sudah pernah diterima BeanLog tapi sekarang tidak ada di sana. Server mungkin dipulihkan dari cadangan, atau catatannya dihapus di desktop. Belum ada yang dikirim ulang: lo yang pilih."
        }
        static func restoreReason(_ reason: String?) -> String {
            switch reason {
            case "epoch_changed": return "BeanLog melaporkan server dipulihkan atau di-reset."
            case "ahead_of_server": return "BeanLog melaporkan riwayat server mundur (data lebih lama dari yang pernah dilihat HP ini)."
            case "below_floor": return "Riwayat sinkron lama dipangkas di server."
            default: return "Sinkron dimulai ulang dari awal."
            }
        }
        static let restoreOpen = "Tinjau"
        static let restoreBrews = "Seduhan"
        static let restoreRegistrations = "Kopi dan bag yang didaftarkan dari HP ini"
        static let restoreResend = "Kirim ulang (potong stok)"
        static let restoreResendNoBag = "Kirim tanpa potong stok"
        static let restoreKeepLocal = "Simpan di HP saja"
        static let restoreReregister = "Daftarkan ulang"
        static let restoreDismiss = "Abaikan"
        static let restoreStockHint = "Pilih \"tanpa potong stok\" kalau stok bag ini sudah lo koreksi manual di desktop setelah pemulihan. Seduhan yang sama tidak bisa tercatat dua kali."
        static func restoreBagStock(_ grams: String) -> String { "Stok bag di BeanLog sekarang: \(grams)" }
        static let restoreBagGone = "Bag ini tidak ada di BeanLog. Daftarkan ulang bag di bawah, atau kirim tanpa potong stok."
        static let restoreCoffeeGone = "Kopi ini tidak ada di BeanLog. Daftarkan ulang kopinya dulu di bawah (kalau dari HP ini), atau simpan di HP saja."
        static let restoreDropped = "Grinder, brewer atau resep tersimpan seduhan ini tidak ada di BeanLog. Bagian itu dilewati saat dikirim ulang; yang lain tetap sama."
        static let restoreDependencyMissing = "Kopi atau bag seduhan ini belum ada di BeanLog."
        static let missingOnServer = "Tidak ditemukan di BeanLog"
        static let sessionEnded = "Sesi BeanLog berakhir. Data dan perubahan yang belum terkirim tetap aman di HP ini; masuk lagi dengan akun yang sama untuk melanjutkan."
        static let signOutWarning = "Perubahan yang belum terkirim tetap disimpan di HP ini, milik akun ini, dan dikirim saat lo masuk lagi ke akun yang sama."
        static func signOutPending(_ n: Int) -> String { "\(n) perubahan belum terkirim. Tetap disimpan dan dikirim saat lo masuk lagi ke akun yang sama." }
        static let forgetDevice = "Hapus data BeanLog dari HP ini"
        static let forgetConfirmUnknown = "Salinan ini tidak bisa dibuka, jadi jumlah perubahan yang belum terkirim tidak diketahui. Menghapusnya bisa menghilangkan perubahan itu. Data di server tidak berubah."
        static func forgetConfirm(_ n: Int) -> String {
            n == 0 ? "Salinan BeanLog di HP ini dihapus. Data di server tidak berubah."
                   : "\(n) perubahan belum terkirim akan HILANG. Data di server tidak berubah."
        }
        static let forgetYes = "Ya, hapus dari HP ini"
        static let cancel = "Batal"
        static let serverInvalid = "Alamat BeanLog tidak valid"
        static let serverInsecure = "BeanLog harus memakai https://"
        static let serverHasPath = "Tulis alamat server saja, tanpa path"
        static let storeOwnerMismatch = "Penyimpanan ruang kerja ini milik akun lain"
        static let contractUnsupported = "Versi BeanLog di server ini belum didukung app"
        static let otherAccountWorkspace = "Akun ini punya ruang kerja sendiri; data akun lain tidak dicampur."
        static let invalidCredentials = "Email atau password salah"
        static let throttled = "Terlalu banyak percobaan. Coba lagi nanti."
        static let networkDown = "Tidak bisa terhubung ke BeanLog. Cek koneksi lalu coba lagi; data di HP ini aman."
        static let serverTrouble = "BeanLog sedang bermasalah. Coba lagi nanti; data di HP ini aman."
        static let refusedGeneric = "BeanLog menolak permintaan ini. Coba lagi, atau kirim masukan kalau terus terjadi."
        static let inviteInvalid = "Kode undangan tidak valid, sudah dipakai, atau kedaluwarsa."
        static let passwordWrong = "Password salah."
        static let passwordTooShort = "Password terlalu pendek (minimal 12 karakter)."
        static let passwordTooCommon = "Password terlalu umum. Pilih yang lebih unik."
        static let passwordHasEmail = "Password tidak boleh memuat email."
        static let accountDisabled = "Akun ini dinonaktifkan. Hubungi pengelola beta."
        static let keychainFailed = "Sesi tidak bisa disimpan di Keychain HP ini, jadi lo belum masuk. Coba lagi, atau tutup lalu buka lagi app-nya."
        /// Only for a Keychain that is locked right now (`errSecInteractionNotAllowed`).
        static let keychainLocked = "HP lagi terkunci, jadi sesi belum bisa disimpan dan lo belum masuk. Buka kunci HP lalu coba lagi."
        static let signInFailedGeneric = "Gagal masuk ke BeanLog. Coba lagi, atau tutup lalu buka lagi app-nya."
        /// What the sign-in form shows for a thrown error: our own wording when the error has one, and generic copy for
        /// anything else (a file-system or SwiftData error must not put platform text in the form).
        static func shown(_ error: Error) -> String {
            if let own = (error as? LocalizedError)?.errorDescription, !own.isEmpty { return own }
            return signInFailedGeneric
        }
        static let recoveryInvalid = "Kode pemulihan tidak valid, sudah dipakai, atau kedaluwarsa. Minta kode baru ke pengelola beta."
        static let quickAccessConnected = "Kopi dan bag dari BeanLog dipilih di tab Beans."
        static let exportBusy = "Server sedang menyiapkan ekspor lain. Tunggu sebentar lalu coba lagi."
        static let exportTooLarge = "Datamu terlalu besar untuk satu file ekspor. Hubungi pengelola beta."
        static let notFoundHere = "Data ini tidak ditemukan di BeanLog."
        /// Localized wording for a server answer, by machine code first, then by status. Never the server text.
        static func message(status: Int, code: String?) -> String {
            switch code {
            case "invite_invalid": return inviteInvalid
            case "password_incorrect": return passwordWrong
            case "password_too_short": return passwordTooShort
            case "password_too_common": return passwordTooCommon
            case "password_contains_email": return passwordHasEmail
            case "recovery_invalid": return recoveryInvalid
            case "account_disabled": return accountDisabled
            case "export_busy": return exportBusy
            case "export_too_large": return exportTooLarge
            case "too_many_attempts", "feedback_limit": return throttled
            default: break
            }
            switch status {
            case 401: return invalidCredentials
            case 404: return notFoundHere
            case 429: return throttled
            case 500...: return serverTrouble
            default: return refusedGeneric
            }
        }
        static let offline = "Offline. Seduhan tetap tersimpan dan dikirim nanti."
        static let offlineBanner = "Offline"
        static func offlinePending(_ n: Int) -> String { n > 0 ? "Offline · \(n) menunggu sinkron" : "Offline · seduhan tetap tersimpan" }
        static func pendingBanner(_ n: Int) -> String { "\(n) menunggu sinkron" }
        static let foreignOrigin = "Permintaan ke server lain ditolak (token tidak dikirim)"
        static let tooLarge = "Data terlalu besar untuk dikirim sekaligus"
        static let unexpected = "Balasan BeanLog tidak dikenali"

        // Shelf
        static let shelfKicker = "Rak BeanLog"
        static let shelfEmpty = "Belum ada kopi di BeanLog"
        static let shelfEmptyHint = "Daftarkan kopi di BeanLog desktop atau di sini, lalu sinkron."
        static let registerCoffee = "Daftar kopi"
        static let addBag = "Tambah bag"
        static let useBag = "Pakai bag ini"
        static let inUse = "Dipakai"
        static let release = "Lepas"
        static let archived = "Diarsipkan"
        static let unavailable = "Habis atau dibatalkan"
        static let syncedStock = "Stok tersinkron"
        static let pendingUse = "menunggu sinkron"
        static let estimate = "Perkiraan"
        static let estimateNote = "Perkiraan HP ini, belum dikonfirmasi server"
        static let notEnough = "Mungkin tidak cukup untuk seduhan berikutnya"
        static let restDays = "hari istirahat"
        static let roastedOn = "Roast"
        static let pendingRegistration = "Menunggu konfirmasi server"
        static let noBag = "Tanpa bag (stok tidak dicatat)"
        static let chooseBag = "Pilih bag di tab Beans"
        static let dependencyFailed = "Kopi atau bag yang didaftarkan bersama seduhan ini ditolak server, jadi seduhan ini belum terkirim. Tetap tersimpan di HP."
        static let missingDependency = "Kopi, bag, atau alat untuk seduhan ini tidak ada di BeanLog (mungkin dihapus di desktop). Kirim tanpa bag, atau cek di desktop."
        static let sendWithoutBag = "Kirim tanpa bag (stok tidak dipotong)"
        static let chooseCoffee = "Pilih kopi BeanLog dulu untuk menyimpan seduhan ini."
        static let noCoffeeYet = "Belum ada kopi di BeanLog. Daftarkan kopi di tab Beans; seduhan ini bisa dicatat setelahnya."
        static let savedRecipes = "Resep BeanLog"
        static let brewSaved = "Seduh resep ini"

        // Brew states
        static let savedLocally = "Tersimpan di HP"
        static let pendingSync = "Menunggu sinkron"
        static let synced = "Tersinkron"
        static let syncedDeducted = "Tersinkron, stok terpotong"
        static let syncedNoBag = "Tersinkron tanpa potong stok"
        static let needsReconciliation = "Perlu rekonsiliasi stok"
        static let rejected = "Ditolak server"
        static let rejectedGeneric = "BeanLog menolak seduhan ini. Seduhan tetap tersimpan di HP; kirim masukan kalau lo butuh bantuan."
        static let resolved = "Sudah direkonsiliasi"
        static let reviewConflict = "Catatan berubah di perangkat lain"
        static let fromDesktop = "Dari BeanLog"
        static let importedHistory = "Riwayat impor"

        static let reconcileGuide = "Seduhan tetap tercatat, tapi stok bag tidak cukup jadi tidak dipotong. Selesaikan di BeanLog desktop: Brewing Lab → Mobile & import. Tidak ada yang dipotong otomatis dari bag lain."
        static let candidateBags = "Bag yang bisa dipilih di desktop"
        static let futureDated = "Waktu seduh lebih dari sehari di depan jam server. Perbaiki waktunya lalu kirim lagi."
        static let fixTime = "Pakai waktu sekarang dan kirim lagi"
        static let keepMine = "Pakai catatan saya"
        static let useTheirs = "Pakai versi BeanLog"
        static let localOnlyRating = "Bintang hanya disimpan di HP ini (BeanLog memakai skala 1–10 sendiri)."
        static let syncedRating = "Bintang ikut terkirim ke BeanLog sebagai nilai Brew Bench 1–5, terpisah dari skala 1–10 BeanLog (tidak pernah dikonversi)."
        static let starsLocalLabel = "Bintang (hanya di HP ini)"
        static let starsSyncedLabel = "Bintang Brew Bench (ikut ke BeanLog)"
        static func enjoyment(_ n: Int) -> String { "Nilai BeanLog \(n)/10" }

        // Save
        static let saveFailed = "Gagal menyimpan di HP. Isian lo tidak hilang; coba simpan lagi."
        static let retrySave = "Coba simpan lagi"
        static let actualDose = "Dosis sebenarnya (g)"
        static let equipment = "Alat (BeanLog)"
        static let notRecorded = "Tidak dicatat"
        static let unsupportedTemplate = "Template ini tidak dikenal server; seduhan dikirim tanpa data resep adaptif."

        // Import
        static let importTitle = "Pindahkan riwayat lokal ke BeanLog"
        static let importHint = "Riwayat di HP ini tidak pernah diunggah otomatis. Ini membuat salinan, mengecek dulu (dry run), lalu baru mengimpor setelah lo setuju. Tidak membuat bag dan tidak memotong stok."
        static let importCheck = "Cek dulu (dry run)"
        static let importConfirm = "Ya, impor sekarang"
        static let importDone = "Impor selesai"
        static let importNothing = "Tidak ada yang baru untuk diimpor"
    }

    /// Beta account, feedback, privacy and limits (Phase 8A).
    enum Beta {
        static let cardTitle = "Beta, privasi, dan akun"
        static let feedback = "Kirim masukan"
        static let privacy = "Privasi dan data"
        static let limits = "Batasan beta"
        static let exportData = "Ekspor data gue"
        static let deleteAccount = "Hapus akun"
        static let close = "Tutup"

        static let feedbackHint = "Tulis bug atau ide. Yang terkirim hanya teks lo, versi app, dan jenis perangkat. Jangan tulis password atau rahasia."
        static let feedbackNeedsAccount = "Masuk ke BeanLog dulu untuk mengirim masukan."
        static let feedbackKind = "Jenis"
        static let kindBug = "Bug"
        static let kindIdea = "Ide"
        static let kindOther = "Lainnya"
        static let feedbackPlaceholder = "Apa yang terjadi, atau apa idenya?"
        static let feedbackSend = "Kirim"
        static let feedbackSending = "Mengirim..."
        static let feedbackSent = "Terkirim. Makasih, masukan lo sampai ke pengelola beta."
        static let feedbackKeptOnFailure = "Masukan belum terkirim. Tulisan lo masih di sini; coba lagi saat online."

        static let privacyTitle = "Privasi dan data"
        static let privacyIntro = "Beta tertutup, hanya undangan, dijalankan pengelola pribadi. Ini ringkasan apa yang terjadi dengan data lo; teks lengkap ada di tautan bawah (kalau sudah diisi pengelola)."
        static let privacyStored = "Disimpan di server: email dan nama tampilan, password (hanya hash Argon2id), kopi, bag, seduhan, bintang, catatan, resep dan alat yang lo isi, foto (data lokasi/EXIF dihapus saat unggah), sesi masuk, serta log keamanan singkat tanpa password atau token."
        static let privacyOnPhone = "Di HP ini: salinan seduhan lo dan antrean perubahan yang belum terkirim. Token masuk disimpan di Keychain."
        static let privacyNot = "Tidak dikumpulkan: pelacak iklan, analitik, lokasi, kontak, SDK pihak ketiga. App tidak melacak lo."
        static let privacySeen = "Hanya lo yang melihatnya di app. Pengelola secara teknis bisa membaca database dan hanya melihatnya untuk memperbaiki masalah yang lo laporkan."
        static let privacyDelete = "Hapus akun: Akun, lalu Hapus akun. Akun dan semua isinya terhapus permanen dari server saat itu juga. Cadangan server yang dibuat sebelumnya menyimpan salinan sampai berputar habis (paling lama sekitar 3 bulan)."
        static let privacyExport = "Ekspor: tombol Ekspor data gue memberi satu file JSON berisi semua data akun lo."
        static let privacyLink = "Buka kebijakan privasi lengkap"
        static let privacyNoLink = "Kebijakan privasi lengkap belum dipublikasikan oleh pengelola."

        static let limitsTitle = "Batasan beta"
        static let limitsList = [
            "Bisa rusak dan bisa kehilangan data. Simpan sendiri catatan yang tidak boleh hilang.",
            "Server bisa mati atau di-restart tanpa kabar.",
            "Sinkron jalan saat app terbuka, belum di latar belakang. Seduhan tanpa sinyal menunggu di HP dan terkirim nanti.",
            "Lupa password: minta kode pemulihan sekali pakai ke pengelola (tidak ada email otomatis).",
            "Resep, rasio, kesegaran, dan stok adalah panduan, bukan nasihat.",
            "Tampilan berbahasa Indonesia; sebagian teks masih campur.",
        ]

        static let deleteTitle = "Hapus akun BeanLog"
        static let deleteWarning = "Ini permanen dan langsung berlaku di semua perangkat: akun, kopi, bag, seduhan, bintang, catatan, resep, foto, dan sesi masuk dihapus dari server. Cadangan lama menyimpan salinan sampai berputar habis. Salinan di HP ini juga dihapus."
        static func deletePending(_ n: Int) -> String { "\(n) perubahan yang belum terkirim akan hilang." }
        static let deletePassword = "Password akun"
        static let deleteConfirm = "Hapus akun saya selamanya"
        static let deleting = "Menghapus..."
        static let deleteExportFirst = "Mau simpan datanya dulu? Gunakan Ekspor data gue sebelum menghapus."
        static let deleteFailedKept = "Akun belum terhapus dan data di HP ini tidak diubah."
        static let deleteDone = "Akun dan data lo sudah dihapus."

        static let exporting = "Menyiapkan..."
        static let exportReady = "Bagikan file ekspor"
        static let exportFailed = "Ekspor gagal. Coba lagi saat online."

        static let recoveryToggle = "Punya kode pemulihan?"
        static let recoveryCode = "Kode pemulihan (blrc_...)"
        static let recoveryNewPassword = "Password baru (min. 12 karakter)"
        static let recoveryRedeem = "Pakai kode dan ganti password"
        static let recoveryDone = "Password sudah diganti. Masuk dengan password baru."
        static let recoveryHint = "Pengelola beta memverifikasi lo lalu memberi kode sekali pakai. Tidak ada email otomatis."

        static let deleteLocalLeftover = "Akun sudah terhapus di server, tapi salinan di HP belum bisa dihapus sepenuhnya. Hapus app untuk membersihkannya."
        static let otherServerIgnored = "Data BeanLog dari server lain di HP ini tidak dibuka oleh build beta."
        static let betaBuildNote = "Build beta: server BeanLog sudah terisi dan tidak bisa diganti."
    }
}
