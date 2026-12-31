import Vapor
import Fluent
import FluentPostgresDriver
import FluentSQLiteDriver
import BrewShared

public func configure(_ app: Application) async throws {
    // Tanggal JSON dalam milidetik, sama dengan app iOS.
    ContentConfiguration.global.use(encoder: BrewJSON.makeEncoder(), for: .json)
    ContentConfiguration.global.use(decoder: BrewJSON.makeDecoder(), for: .json)

    // Sync bisa mengirim banyak catatan sekaligus.
    app.routes.defaultMaxBodySize = "5mb"

    // Database: Postgres kalau DATABASE_URL ada, selain itu SQLite (dev dan test).
    if app.environment == .testing {
        app.databases.use(.sqlite(.memory), as: .sqlite)
    } else if let url = Environment.get("DATABASE_URL"), !url.isEmpty {
        app.databases.use(try .postgres(url: url), as: .psql)
    } else {
        app.databases.use(.sqlite(.file(Environment.get("SQLITE_PATH") ?? "brewbench.sqlite")), as: .sqlite)
    }

    app.migrations.add(CreateUser())
    app.migrations.add(CreateUserToken())
    app.migrations.add(CreateBean())
    app.migrations.add(CreateBrew())
    app.migrations.add(CreateFavorite())
    app.migrations.add(CreateCustomCatalogItem())
    try await app.autoMigrate()

    // Katalog: seed kurasi + coffeeDB (mati kecuali COFFEEDB_ENABLED=1 dan COFFEEDB_API_KEY diisi) + entri pengguna.
    let seed = try SeedCatalogProvider.load(directory: app.directory.workingDirectory)
    app.catalog = CatalogServices(seed: seed, providers: [
        UserCatalogProvider(),
        SeedCatalogProvider(seed: seed),
        CoffeeDBProvider(config: .fromEnvironment()),
    ])

    try routes(app)
}
