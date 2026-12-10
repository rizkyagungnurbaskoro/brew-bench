import Foundation
import JavaScriptCore

/// Membungkus engine.js lewat JavaScriptCore. Semua perhitungan resep terjadi di sana,
/// hasilnya identik dengan versi web yang sudah diuji. Gunakan hanya dari main thread.
@MainActor
final class RecipeEngine {
    private let context: JSContext
    private let engineObject: JSValue
    let version: Int
    let recipes: [RecipeSummary]

    enum EngineError: Error { case scriptFailed(String), badResponse }

    init(script: String) throws {
        guard let ctx = JSContext() else { throw EngineError.scriptFailed("JSContext gagal dibuat") }
        var jsError: String?
        ctx.exceptionHandler = { _, exception in jsError = exception?.toString() }
        ctx.evaluateScript(script)
        if let jsError { throw EngineError.scriptFailed(jsError) }
        guard let obj = ctx.objectForKeyedSubscript("BrewEngine"), !obj.isUndefined else {
            throw EngineError.scriptFailed("BrewEngine tidak ada di script")
        }
        context = ctx
        engineObject = obj
        version = Int(obj.objectForKeyedSubscript("version")?.toInt32() ?? 1)

        guard let json = obj.invokeMethod("recipes", withArguments: [])?.toString(),
              let data = json.data(using: .utf8) else { throw EngineError.badResponse }
        recipes = try JSONDecoder().decode([RecipeSummary].self, from: data)
    }

    static func bundled() -> RecipeEngine {
        guard let url = Bundle.main.url(forResource: "engine", withExtension: "js"),
              let script = try? String(contentsOf: url, encoding: .utf8),
              let engine = try? RecipeEngine(script: script) else {
            fatalError("engine.js tidak ada di bundle app atau rusak")
        }
        return engine
    }

    func recipe(_ id: String) -> RecipeSummary? { recipes.first(where: { $0.id == id }) }

    /// `ratio` nil berarti otomatis (ikut resep dan kekuatan).
    func build(id: String, dose: Double, roast: Roast, strength: Strength, ratio: Double?) -> BrewModel? {
        let ratioArg: Any = ratio ?? NSNull()
        guard let json = engineObject.invokeMethod("build", withArguments: [id, dose, roast.rawValue, strength.rawValue, ratioArg])?.toString(),
              let data = json.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(BrewModel.self, from: data)
    }

    func learnContent() -> LearnContent? {
        guard let json = engineObject.invokeMethod("content", withArguments: [])?.toString(),
              let data = json.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(LearnContent.self, from: data)
    }
}

/// Memegang engine yang aktif. Memakai versi unduhan dari server kalau lebih baru dan valid.
@MainActor
final class EngineStore: ObservableObject {
    @Published private(set) var engine: RecipeEngine
    @Published private(set) var learn: LearnContent?

    private static var cacheURL: URL? {
        try? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            .appendingPathComponent("engine.js")
    }

    /// The engine shipped inside the app. BeanLog-connected mode uses only this one.
    let bundled: RecipeEngine
    /// The engine standalone and legacy (Vapor) mode use: a newer downloaded one if valid.
    private var preferred: RecipeEngine
    /// True in BeanLog-connected mode: no downloaded script is ever executed (legacy Vapor
    /// can serve `/v1/engine`; that existing executable-update path stays for Vapor only).
    @Published private(set) var bundledOnly = false

    init() {
        let bundled = RecipeEngine.bundled()
        var chosen = bundled
        if let url = Self.cacheURL,
           let script = try? String(contentsOf: url, encoding: .utf8),
           let cached = try? RecipeEngine(script: script),
           cached.version > bundled.version,
           Self.isHealthy(cached) {
            chosen = cached
        }
        self.bundled = bundled
        preferred = chosen
        engine = chosen
        learn = chosen.learnContent()
    }

    func useBundledOnly(_ on: Bool) {
        guard on != bundledOnly else { return }
        bundledOnly = on
        engine = on ? bundled : preferred
        learn = engine.learnContent()
    }

    /// Satu resep harus bisa dibangun di semua kombinasi dasar sebelum engine baru dipakai.
    static func isHealthy(_ e: RecipeEngine) -> Bool {
        guard !e.recipes.isEmpty else { return false }
        for r in e.recipes {
            for roast in Roast.allCases {
                guard let m = e.build(id: r.id, dose: 20, roast: roast, strength: .pas, ratio: nil), !m.steps.isEmpty else { return false }
            }
        }
        return e.learnContent() != nil
    }

    /// Dipanggil setelah mengunduh dari server. Mengembalikan true kalau engine diganti.
    @discardableResult
    func adopt(script: String) -> Bool {
        guard let candidate = try? RecipeEngine(script: script),
              candidate.version > preferred.version,
              Self.isHealthy(candidate) else { return false }
        if let url = Self.cacheURL { try? script.write(to: url, atomically: true, encoding: .utf8) }
        preferred = candidate
        guard !bundledOnly else { return true }
        engine = candidate
        learn = candidate.learnContent()
        return true
    }
}
