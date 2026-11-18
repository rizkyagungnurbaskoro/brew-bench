import Fluent

struct CreateUser: AsyncMigration {
    func prepare(on db: Database) async throws {
        try await db.schema("users")
            .id()
            .field("email", .string, .required)
            .field("password_hash", .string, .required)
            .field("created_at", .datetime)
            .unique(on: "email")
            .create()
    }
    func revert(on db: Database) async throws { try await db.schema("users").delete() }
}

struct CreateUserToken: AsyncMigration {
    func prepare(on db: Database) async throws {
        try await db.schema("user_tokens")
            .id()
            .field("user_id", .uuid, .required, .references("users", "id", onDelete: .cascade))
            .field("token_hash", .string, .required)
            .field("expires_at", .datetime, .required)
            .field("created_at", .datetime)
            .unique(on: "token_hash")
            .create()
    }
    func revert(on db: Database) async throws { try await db.schema("user_tokens").delete() }
}

struct CreateBean: AsyncMigration {
    func prepare(on db: Database) async throws {
        try await db.schema("beans")
            .field("id", .uuid, .identifier(auto: false))
            .field("user_id", .uuid, .required, .references("users", "id", onDelete: .cascade))
            .field("name", .string, .required)
            .field("short", .string, .required)
            .field("roaster", .string, .required)
            .field("roast", .string, .required)
            .field("roast_date", .string)
            .field("notes", .json, .required)
            .field("about", .string, .required)
            .field("recipe_ids", .json, .required)
            .field("tip", .string, .required)
            .field("updated_at", .datetime, .required)
            .field("deleted_at", .datetime)
            .field("server_updated_at", .datetime, .required)
            .create()
    }
    func revert(on db: Database) async throws { try await db.schema("beans").delete() }
}

struct CreateBrew: AsyncMigration {
    func prepare(on db: Database) async throws {
        try await db.schema("brews")
            .field("id", .uuid, .identifier(auto: false))
            .field("user_id", .uuid, .required, .references("users", "id", onDelete: .cascade))
            .field("recipe_id", .string, .required)
            .field("recipe_name", .string, .required)
            .field("dose", .double, .required)
            .field("roast", .string, .required)
            .field("ratio", .double, .required)
            .field("clicks", .int, .required)
            .field("seconds", .int, .required)
            .field("bean_id", .uuid)
            .field("bean_name", .string, .required)
            .field("rating", .int, .required)
            .field("tags", .json, .required)
            .field("note", .string, .required)
            .field("brewed_at", .datetime, .required)
            .field("updated_at", .datetime, .required)
            .field("deleted_at", .datetime)
            .field("server_updated_at", .datetime, .required)
            .create()
    }
    func revert(on db: Database) async throws { try await db.schema("brews").delete() }
}

struct CreateFavorite: AsyncMigration {
    func prepare(on db: Database) async throws {
        try await db.schema("favorites")
            .id()
            .field("user_id", .uuid, .required, .references("users", "id", onDelete: .cascade))
            .field("recipe_id", .string, .required)
            .field("is_favorite", .bool, .required)
            .field("updated_at", .datetime, .required)
            .field("server_updated_at", .datetime, .required)
            .unique(on: "user_id", "recipe_id")
            .create()
    }
    func revert(on db: Database) async throws { try await db.schema("favorites").delete() }
}
