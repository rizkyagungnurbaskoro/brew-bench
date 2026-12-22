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

/// Holds the recipe engine. Only the `engine.js` bundled inside the app is ever executed
/// (Phase 7E): no script is downloaded, cached or adopted at runtime, in any mode. A script
/// that an older build cached from a Vapor server's `/v1/engine` is deleted on launch,
/// never evaluated.
@MainActor
final class EngineStore: ObservableObject {
    @Published private(set) var engine: RecipeEngine
    @Published private(set) var learn: LearnContent?

    /// Where builds before Phase 7E cached a downloaded engine.
    nonisolated static var legacyCacheURL: URL? {
        try? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: false)
            .appendingPathComponent("engine.js")
    }

    /// The engine shipped inside the app (the only one).
    let bundled: RecipeEngine

    init(legacyCache: URL? = EngineStore.legacyCacheURL) {
        Self.removeLegacyCache(at: legacyCache)
        let bundled = RecipeEngine.bundled()
        self.bundled = bundled
        engine = bundled
        learn = bundled.learnContent()
    }

    /// Deletes a previously downloaded engine without reading or running it.
    static func removeLegacyCache(at url: URL?) {
        guard let url, FileManager.default.fileExists(atPath: url.path) else { return }
        try? FileManager.default.removeItem(at: url)
    }

    /// Satu resep harus bisa dibangun di semua kombinasi dasar (engine checks in tests).
    static func isHealthy(_ e: RecipeEngine) -> Bool {
        guard !e.recipes.isEmpty else { return false }
        for r in e.recipes {
            for roast in Roast.allCases {
                guard let m = e.build(id: r.id, dose: 20, roast: roast, strength: .pas, ratio: nil), !m.steps.isEmpty else { return false }
            }
        }
        return e.learnContent() != nil
    }
}
