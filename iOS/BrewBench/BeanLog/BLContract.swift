import Foundation

// BeanLog sync contract v1 (BeanLog `docs/contracts/sync-v1/`, `docs/sync.md`). Every id is a
// public UUID in lowercase canonical form; quantities are integer milligrams and seconds;
// `rev` is the server revision and the only value that orders changes.

enum BLContract {
    static let version = 1
    static let engineFamily = "brewbench-engine"
    static let maxOperationsPerBatch = 50
    /// Meta feature: reviews carry Brew Bench's own 1-5 `rating_5` (Phase 7E servers).
    static let featureRating5 = "review_rating_5"
    static let maxPageSize = 500
    /// Request limits approved by the owner (Phase 7D): 1 MiB sync, 8 MiB import.
    static let maxSyncRequestBytes = 1 << 20
    static let maxImportRequestBytes = 8 << 20
}

// MARK: - Auth

struct BLLoginRequest: Encodable {
    let email: String
    let password: String
    let client = "mobile"
    let deviceLabel: String
    enum CodingKeys: String, CodingKey { case email, password, client, deviceLabel = "device_label" }
}

struct BLRefreshRequest: Encodable {
    let refreshToken: String
    enum CodingKeys: String, CodingKey { case refreshToken = "refresh_token" }
}

struct BLAccount: Codable, Hashable {
    let publicID: String
    let email: String
    let displayName: String?
    enum CodingKeys: String, CodingKey { case publicID = "public_id", email, displayName = "display_name" }
}

struct BLWorkspaceInfo: Codable, Hashable {
    let publicID: String
    let name: String
    enum CodingKeys: String, CodingKey { case publicID = "public_id", name }
}

struct BLSessionInfo: Codable, Hashable {
    let publicID: String
    enum CodingKeys: String, CodingKey { case publicID = "public_id" }
}

struct BLTokenResult: Decodable {
    let account: BLAccount
    let workspace: BLWorkspaceInfo
    let session: BLSessionInfo
    let accessExpiresAt: Date
    let refreshExpiresAt: Date
    let tokenType: String?
    let accessToken: String?
    let refreshToken: String?
    enum CodingKeys: String, CodingKey {
        case account, workspace, session
        case accessExpiresAt = "access_expires_at", refreshExpiresAt = "refresh_expires_at"
        case tokenType = "token_type", accessToken = "access_token", refreshToken = "refresh_token"
    }
}

struct BLErrorBody: Decodable {
    let code: String?
    let detail: String?
    var errors: [Field]? = nil
    /// 410 `cursor_expired` reason (Phase 7E servers).
    var reason: String? = nil

    struct Field: Decodable { let field: String?; let code: String? }

    /// Indices of batch operations a validation error names (`operations[3].payload...`).
    var operationIndices: [Int] {
        let found = (errors ?? []).compactMap { f -> Int? in
            guard let field = f.field, field.hasPrefix("operations[") else { return nil }
            return Int(field.dropFirst("operations[".count).prefix { $0.isNumber })
        }
        return Array(Set(found)).sorted()
    }
}

// MARK: - Meta

struct BLTemplateSummary: Codable, Hashable {
    let templateID: String
    let name: String
    let method: String
    let kind: String
    enum CodingKeys: String, CodingKey { case templateID = "template_id", name, method, kind }
}

struct BLMeta: Decodable {
    let contractVersion: Int
    let workspaceID: String
    let serverRev: Int
    let serverTime: Date
    let maxPageSize: Int
    let maxOperationsPerBatch: Int
    let maxRequestBytes: Int
    let tombstoneRetentionDays: Int
    let recipeEngine: String
    let recipeEngineVersion: Int
    let templates: [BLTemplateSummary]
    /// Optional features (Phase 7E servers); absent on older servers.
    let features: [String]?
    enum CodingKeys: String, CodingKey {
        case contractVersion = "contract_version", workspaceID = "workspace_id", serverRev = "server_rev"
        case serverTime = "server_time", maxPageSize = "max_page_size", maxOperationsPerBatch = "max_operations_per_batch"
        case maxRequestBytes = "max_request_bytes", tombstoneRetentionDays = "tombstone_retention_days"
        case recipeEngine = "recipe_engine", recipeEngineVersion = "recipe_engine_version", templates, features
    }
}

// MARK: - Feed

struct BLChange: Decodable {
    let rev: Int
    let type: String
    let id: String
    let deleted: Bool
    let data: JSONValue?
}

struct BLChangePage: Decodable {
    let changes: [BLChange]
    let nextCursor: String
    let hasMore: Bool
    let bootstrap: Bool
    let serverRev: Int
    enum CodingKeys: String, CodingKey {
        case changes, nextCursor = "next_cursor", hasMore = "has_more", bootstrap, serverRev = "server_rev"
    }
}

struct BLRoasterData: Decodable {
    let id: String, rev: Int, name: String
    let country: String?, city: String?
    let archivedAt: Date?
    enum CodingKeys: String, CodingKey { case id, rev, name, country, city, archivedAt = "archived_at" }
}

struct BLPreferredRecipe: Decodable {
    let recipeID: String
    let recipeVersionID: String?
    enum CodingKeys: String, CodingKey { case recipeID = "recipe_id", recipeVersionID = "recipe_version_id" }
}

struct BLCoffeeData: Decodable {
    let id: String, rev: Int, name: String
    let roasterID: String?
    let country: String?, region: String?, farm: String?, producer: String?, variety: String?, process: String?
    let roastLevel: String?
    let personalNotes: String?
    let enjoymentRating: Int?
    let isFavorite: Bool
    let defaultRestDays: Int?
    let tastingNotes: [String]
    let preferredRecipe: BLPreferredRecipe?
    let archivedAt: Date?
    let updatedAt: Date
    enum CodingKeys: String, CodingKey {
        case id, rev, name, roasterID = "roaster_id", country, region, farm, producer, variety, process
        case roastLevel = "roast_level", personalNotes = "personal_notes", enjoymentRating = "enjoyment_rating"
        case isFavorite = "is_favorite", defaultRestDays = "default_rest_days", tastingNotes = "tasting_notes"
        case preferredRecipe = "preferred_recipe", archivedAt = "archived_at", updatedAt = "updated_at"
    }
}

struct BLBagData: Decodable {
    let id: String, rev: Int
    let coffeeID: String
    let status: String
    let purchasedWeightMg: Int
    let remainingMg: Int
    let purchasedOn: String?, roastDate: String?, openedOn: String?
    let restDays: Int?
    let notes: String?
    let finishedAt: Date?, cancelledAt: Date?
    enum CodingKeys: String, CodingKey {
        case id, rev, coffeeID = "coffee_id", status, purchasedWeightMg = "purchased_weight_mg", remainingMg = "remaining_mg"
        case purchasedOn = "purchased_on", roastDate = "roast_date", openedOn = "opened_on", restDays = "rest_days", notes
        case finishedAt = "finished_at", cancelledAt = "cancelled_at"
    }
}

struct BLEquipmentData: Decodable {
    let id: String, rev: Int, category: String, name: String
    let brand: String?, model: String?
    let archivedAt: Date?
    enum CodingKeys: String, CodingKey { case id, rev, category, name, brand, model, archivedAt = "archived_at" }
}

struct BLRecipeData: Decodable {
    let id: String, rev: Int, name: String, method: String
    let coffeeID: String?
    let origin: String
    let description: String?
    let currentVersionID: String?
    let archivedAt: Date?
    enum CodingKeys: String, CodingKey {
        case id, rev, name, method, coffeeID = "coffee_id", origin, description
        case currentVersionID = "current_version_id", archivedAt = "archived_at"
    }
}

/// A saved BeanLog recipe step (`bloom|pour|stir|swirl|wait|press|drawdown|other`).
struct BLRecipeStep: Codable, Hashable {
    let position: Int
    let kind: String
    let startS: Int?
    let waterTargetMg: Int?
    let instruction: String?
    enum CodingKeys: String, CodingKey {
        case position, kind, startS = "start_s", waterTargetMg = "water_target_mg", instruction
    }
}

struct BLRecipeVersionData: Decodable {
    let id: String, rev: Int
    let recipeID: String
    let versionNumber: Int
    let doseMg: Int, waterMg: Int
    let waterTempC: Int?
    let grindSetting: String?
    let targetTimeS: Int?
    let brewerName: String?, grinderName: String?
    let notes: String?
    let steps: [BLRecipeStep]
    enum CodingKeys: String, CodingKey {
        case id, rev, recipeID = "recipe_id", versionNumber = "version_number", doseMg = "dose_mg", waterMg = "water_mg"
        case waterTempC = "water_temp_c", grindSetting = "grind_setting", targetTimeS = "target_time_s"
        case brewerName = "brewer_name", grinderName = "grinder_name", notes, steps
    }
}

struct BLQuickReview: Decodable {
    let enjoyment: Int?
    let observedNotes: [String]
    let notes: String?
    /// Brew Bench 1-5 stars as BeanLog stores them (Phase 7E); never derived from enjoyment.
    let rating5: Int?
    enum CodingKeys: String, CodingKey { case enjoyment, observedNotes = "observed_notes", notes, rating5 = "rating_5" }
}

struct BLTemplateRunData: Decodable {
    let templateID: String
    let templateKnown: Bool
    let engineVersion: Int
    enum CodingKeys: String, CodingKey { case templateID = "template_id", templateKnown = "template_known", engineVersion = "engine_version" }
}

struct BLBrewData: Decodable {
    let id: String, rev: Int, status: String
    let coffeeID: String, bagID: String
    let recipeVersionID: String?
    let method: String
    let doseMg: Int?, waterMg: Int?, waterTempC: Int?
    let grindSetting: String?
    let brewTimeS: Int?
    let brewedAt: Date
    let review: BLQuickReview?
    let templateRun: BLTemplateRunData?
    enum CodingKeys: String, CodingKey {
        case id, rev, status, coffeeID = "coffee_id", bagID = "bag_id", recipeVersionID = "recipe_version_id", method
        case doseMg = "dose_mg", waterMg = "water_mg", waterTempC = "water_temp_c", grindSetting = "grind_setting"
        case brewTimeS = "brew_time_s", brewedAt = "brewed_at", review, templateRun = "template_run"
    }
}

struct BLObservationData: Decodable {
    let id: String, rev: Int
    let origin: String
    let stockStatus: String
    let coffeeID: String?, coffeeName: String?, bagID: String?
    let recipeVersionID: String?
    let templateID: String?, templateName: String?
    let method: String?
    let doseMg: Int?, waterMg: Int?, ratioMilli: Int?, waterTempC: Int?, brewTimeS: Int?, grindClicks: Int?
    let grindSetting: String?
    let brewedAt: Date
    let rating5: Int?
    let enjoyment: Int?
    let tags: [String]
    let note: String?
    let stockConflict: String?
    let resolvedBrewID: String?
    let resolutionReason: String?
    /// Import provenance `{system, kind, source_id, batch_id}`: the original Brew Bench id.
    let source: JSONValue?
    enum CodingKeys: String, CodingKey {
        case id, rev, origin, stockStatus = "stock_status", coffeeID = "coffee_id", coffeeName = "coffee_name", bagID = "bag_id"
        case recipeVersionID = "recipe_version_id", templateID = "template_id", templateName = "template_name", method
        case doseMg = "dose_mg", waterMg = "water_mg", ratioMilli = "ratio_milli", waterTempC = "water_temp_c"
        case brewTimeS = "brew_time_s", grindClicks = "grind_clicks", grindSetting = "grind_setting", brewedAt = "brewed_at"
        case rating5 = "rating_5", enjoyment, tags, note, stockConflict = "stock_conflict"
        case resolvedBrewID = "resolved_brew_id", resolutionReason = "resolution_reason", source
    }
}

struct BLFavoriteData: Decodable {
    let id: String, rev: Int
    let templateID: String?, recipeID: String?
    enum CodingKeys: String, CodingKey { case id, rev, templateID = "template_id", recipeID = "recipe_id" }
}

// MARK: - Operations

struct BLOperationEnvelope: Encodable {
    let opID: String
    let type: String
    let payload: JSONValue
    enum CodingKeys: String, CodingKey { case opID = "op_id", type, payload }
}

struct BLOperationBatch: Encodable {
    let deviceID: String
    let deviceLabel: String?
    let operations: [BLOperationEnvelope]
    enum CodingKeys: String, CodingKey { case deviceID = "device_id", deviceLabel = "device_label", operations }
}

enum BLOutcome: String, Codable {
    case applied, recordedWithConflict = "recorded_with_conflict", conflict, rejected, retry
}

struct BLEntityRef: Codable, Hashable {
    let type: String
    let id: String
    let rev: Int?
}

struct BLOperationError: Codable, Hashable {
    let code: String
    let detail: String
    let fields: [JSONValue]?

    /// Field-level codes (`date_in_future`, `equipment_category` ...).
    var fieldCodes: [String] { (fields ?? []).compactMap { $0["code"]?.stringValue } }
}

struct BLOperationResult: Decodable {
    let opID: String
    let type: String
    let outcome: BLOutcome
    let replayed: Bool
    let entity: BLEntityRef?
    let conflict: JSONValue?
    let error: BLOperationError?
    let retryAfterS: Int?
    enum CodingKeys: String, CodingKey {
        case opID = "op_id", type, outcome, replayed, entity, conflict, error, retryAfterS = "retry_after_s"
    }
}

extension BLOperationResult {
    /// A local stand-in for an operation the server refused as a request (422 on its own).
    static func refused(_ op: BLOperation, code: String, detail: String?) -> BLOperationResult {
        BLOperationResult(opID: op.opID, type: op.type, outcome: .rejected, replayed: false, entity: nil, conflict: nil,
                          error: BLOperationError(code: code, detail: detail ?? "", fields: nil), retryAfterS: nil)
    }
}

struct BLOperationBatchResult: Decodable {
    let results: [BLOperationResult]
    let serverRev: Int
    enum CodingKeys: String, CodingKey { case results, serverRev = "server_rev" }
}

struct BLAck: Encodable {
    let deviceID: String
    let cursor: String
    enum CodingKeys: String, CodingKey { case deviceID = "device_id", cursor }
}

// MARK: - Brew observations (desktop resolution workflow, read-only on mobile)

struct BLBagOption: Decodable, Hashable, Identifiable {
    let id: String
    let status: String
    let remainingMg: Int
    let purchasedWeightMg: Int
    let roastDate: String?
    let purchasedOn: String?
    let canCover: Bool
    enum CodingKeys: String, CodingKey {
        case id, status, remainingMg = "remaining_mg", purchasedWeightMg = "purchased_weight_mg"
        case roastDate = "roast_date", purchasedOn = "purchased_on", canCover = "can_cover"
    }
}
