import Foundation

/// Logika murni untuk mode brew: langkah mana yang aktif pada detik tertentu.
struct BrewTimeline {
    let steps: [Step]

    init(steps: [Step]) { self.steps = steps }

    /// Indeks langkah aktif, nil kalau belum ada langkah yang waktunya tiba.
    func index(at elapsed: Double) -> Int? {
        var found: Int?
        for (i, s) in steps.enumerated() where s.t <= elapsed { found = i }
        return found
    }

    func next(after index: Int?) -> Step? {
        let n = (index ?? -1) + 1
        return n < steps.count ? steps[n] : nil
    }

    /// Selesai saat langkah terakhir ("Selesai") sudah tiba.
    func isDone(at elapsed: Double) -> Bool {
        guard let i = index(at: elapsed) else { return false }
        return i == steps.count - 1
    }

    /// Detik menuju langkah berikutnya; nil kalau tidak ada langkah lagi.
    func secondsToNext(at elapsed: Double) -> Double? {
        guard let n = next(after: index(at: elapsed)) else { return nil }
        let left = n.t - elapsed
        return left > 0 ? left : nil
    }

    /// 0 sampai 1: seberapa jauh di antara langkah aktif dan langkah berikutnya.
    func progress(at elapsed: Double) -> Double {
        guard let i = index(at: elapsed), let n = next(after: i) else { return 1 }
        let span = n.t - steps[i].t
        guard span > 0 else { return 1 }
        return min(1, max(0, (elapsed - steps[i].t) / span))
    }
}
