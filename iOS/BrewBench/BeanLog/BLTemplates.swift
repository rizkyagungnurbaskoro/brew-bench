import Foundation
import CryptoKit

/// Adaptive-template data for BeanLog (`docs/sync.md` §8). The calculation itself always
/// runs in the **bundled** engine.js on the device; BeanLog stores the run as declarative
/// data and never sends executable code, and connected mode never downloads any.
enum BLTemplates {
    /// SHA-256 of the engine.js the BeanLog registry v1 was generated from (Brew Bench
    /// 8bf76a9). The bundled file must match it for template runs to be reported as
    /// `brewbench-engine` version 1 results.
    static let registryEngineSHA256 = "1e8516f7b7602b4c093b74bee1a26bdc5ee8e3827df01e89292294edc6b73a88"

    /// Hash of the bundled engine, computed once.
    static let bundledSHA: String? = bundledEngineSHA256()

    static func bundledEngineSHA256(bundle: Bundle = .main) -> String? {
        guard let url = bundle.url(forResource: "engine", withExtension: "js"), let data = try? Data(contentsOf: url) else { return nil }
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    enum Compatibility: Equatable {
        case supported
        /// The server's registry does not know this template id: the brew is sent without a
        /// template run (never with guessed data).
        case unknownTemplate
        /// The bundled engine is not the one the registry was built from.
        case engineMismatch
    }

    static func compatibility(templateID: String, registryIDs: [String], engineSHA: String?) -> Compatibility {
        guard engineSHA == registryEngineSHA256 else { return .engineMismatch }
        guard registryIDs.contains(templateID) else { return .unknownTemplate }
        return .supported
    }

    /// `{template_id, engine_version, inputs, calculated}` in contract units, from the exact
    /// engine output. Verified against BeanLog's 96 golden cases (`BeanLogContractTests`).
    static func run(model: BrewModel, engineVersion: Int, doseG: Int, roast: Roast, strength: Strength?,
                    ratioOverride: Double?) -> JSONValue {
        let steps: [JSONValue] = model.steps.map { s in
            .object(["kind": .string(stepKind(s.kind)), "t_s": .int(Int(s.t.rounded())),
                     "to_mg": s.to.map { .int(Int(($0 * 1000).rounded())) } ?? .null])
        }
        var calculated: [String: JSONValue] = [
            "water_temp_c": model.temp > 0 ? .int(Int(model.temp.rounded())) : .null,
            "water_mg": model.hot > 0 ? .int(Int((model.hot * 1000).rounded())) : .null,
            "finish_s": model.finish > 0 ? .int(Int(model.finish.rounded())) : .null,
            "grind_clicks": .int(model.clicks),
            "steps": .array(steps),
        ]
        if model.clicks < 0 { calculated["grind_clicks"] = .null }
        return .object([
            "template_id": .string(model.id),
            "engine_version": .int(engineVersion),
            "inputs": .object([
                "dose_mg": .int(doseG * 1000),
                "roast": .string(roast.rawValue),
                "strength": strength.map { .string($0.rawValue) } ?? .null,
                "ratio_milli": ratioOverride.map { .int(Int(($0 * 1000).rounded())) } ?? .null,
            ]),
            "calculated": .object(calculated),
        ])
    }

    private static func stepKind(_ k: String) -> String {
        switch k { case "pour", "wait": return k; default: return "action" }
    }

    /// Contract `method` for a template (registry first, engine summary as fallback).
    static func method(for recipe: RecipeSummary, registryMethod: String?) -> String {
        if let m = registryMethod { return m }
        if recipe.isEspresso { return "espresso" }
        return recipe.dripper.lowercased().contains("switch") ? "other" : "pour_over"
    }
}

/// A saved BeanLog recipe version rendered for the guided timer. Saved recipes stay BeanLog
/// recipe versions (never converted into templates); only supported data is used.
enum BLSavedRecipe {
    static let supportedMethods: Set<String> = ["pour_over", "immersion", "aeropress", "espresso", "cold_brew", "other"]
    static let supportedStepKinds: Set<String> = ["bloom", "pour", "stir", "swirl", "wait", "press", "drawdown", "other"]

    static func isSupported(_ recipe: BLRecipe, _ version: BLRecipeVersion?) -> Bool {
        guard recipe.archivedAt == nil, let version, supportedMethods.contains(recipe.method), version.doseMg > 0,
              version.waterMg > 0 else { return false }
        return version.steps.allSatisfy { supportedStepKinds.contains($0.kind) }
    }

    static func title(_ kind: String) -> String {
        switch kind {
        case "bloom": return "Bloom"
        case "pour": return "Tuang"
        case "stir": return "Aduk"
        case "swirl": return "Swirl"
        case "wait": return "Tunggu"
        case "press": return "Tekan"
        case "drawdown": return "Drawdown"
        default: return "Langkah"
        }
    }

    /// Engine-shaped JSON for `RecipeSummary` and `BrewModel` (decoded with their own
    /// tolerant decoders), so BrewView can run the saved recipe unchanged.
    static func summaryAndModel(_ recipe: BLRecipe, _ version: BLRecipeVersion) -> (RecipeSummary, BrewModel)? {
        let espresso = recipe.method == "espresso"
        let doseG = Double(version.doseMg) / 1000
        let waterG = Double(version.waterMg) / 1000
        let ratio = doseG > 0 ? waterG / doseG : 0
        let sorted = version.steps.sorted { $0.position < $1.position }
        var steps: [[String: Any]] = sorted.map { s in
            let pour = ["bloom", "pour"].contains(s.kind)
            var step: [String: Any] = ["kind": pour ? "pour" : (s.kind == "wait" ? "wait" : "action"),
                                       "t": Double(s.startS ?? 0), "title": title(s.kind), "note": s.instruction ?? ""]
            if pour, let to = s.waterTargetMg { step["to"] = Double(to) / 1000 }
            return step
        }
        if steps.isEmpty {
            steps = [["kind": "pour", "t": 0.0, "to": waterG, "title": "Tuang", "note": version.notes ?? ""]]
        }
        let finish = Double(version.targetTimeS ?? 0)
        if finish > 0 { steps.append(["kind": "action", "t": finish, "title": "Selesai", "note": ""]) }
        let id = "beanlog:\(version.id)"
        let summary: [String: Any] = ["id": id, "name": recipe.name, "kind": espresso ? "espresso" : "filter",
                                      "dripper": espresso ? "" : "V60", "baseRatio": ratio, "fixedRatio": true]
        let model: [String: Any] = ["id": id, "name": recipe.name, "mode": espresso ? "espresso" : "filter",
                                    "dripper": espresso ? "" : "V60", "temp": Double(version.waterTempC ?? 0), "hot": waterG,
                                    "finish": finish, "finishText": finish > 0 ? fmtClock(finish) : "", "clicks": 0,
                                    "steps": steps, "tagline": recipe.summary ?? "", "about": version.notes ?? ""]
        guard let sData = try? JSONSerialization.data(withJSONObject: summary),
              let mData = try? JSONSerialization.data(withJSONObject: model),
              let s = try? JSONDecoder().decode(RecipeSummary.self, from: sData),
              let m = try? JSONDecoder().decode(BrewModel.self, from: mData) else { return nil }
        return (s, m)
    }
}
