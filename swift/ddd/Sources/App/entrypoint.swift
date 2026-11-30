import TodoApplication
import TodoDomain
import TodoInfrastructure
import Vapor

/// Composition root: the only place that knows every concrete type.
@main
enum Entrypoint {
    static func main() async throws {
        var env = try Environment.detect()
        try LoggingSystem.bootstrap(from: &env)
        let app = try await Application.make(env)

        app.http.server.configuration.hostname = "127.0.0.1"
        app.http.server.configuration.port = Environment.get("PORT").flatMap(Int.init) ?? 9202
        app.middleware = Middlewares()
        app.middleware.use(ErrorResponseMiddleware())

        let storage: Storage
        do {
            storage = try await Storage.open(on: app.eventLoopGroup.any())
        } catch {
            app.logger.critical("storage: \(error)")
            try? await app.asyncShutdown()
            exit(1)
        }
        app.logger.info("storage: \(storage.name)")

        let service = TodoApplicationService(
            repository: storage.repository,
            events: LoggingEventPublisher(logger: app.logger)
        )
        try app.register(collection: TodoController(service: service))

        do {
            try await app.execute()
        } catch {
            app.logger.report(error: error)
            await storage.close()
            try? await app.asyncShutdown()
            throw error
        }
        await storage.close()
        try await app.asyncShutdown()
    }
}

/// Picks the TodoRepository implementation from STORAGE (memory, sqlite, redis).
/// This is the only switch on storage type in the program.
struct Storage {
    let name: String
    let repository: any TodoRepository
    let close: @Sendable () async -> Void

    struct ConfigError: Error, CustomStringConvertible {
        let description: String
    }

    static func open(on eventLoop: any EventLoop) async throws -> Storage {
        switch Environment.get("STORAGE") ?? "memory" {
        case "memory":
            return Storage(name: "memory", repository: InMemoryTodoRepository(), close: {})
        case "sqlite":
            let path = Environment.get("SQLITE_PATH") ?? "todos.db"
            return Storage(name: "sqlite (\(path))", repository: try SQLiteTodoRepository(path: path), close: {})
        case "redis":
            let url = Environment.get("REDIS_URL") ?? "redis://localhost:6380"
            let prefix = Environment.get("REDIS_PREFIX") ?? "todos:swift:ddd:"
            let redis = try await RedisTodoRepository.connect(url: url, prefix: prefix, on: eventLoop)
            return Storage(name: "redis (\(url), prefix \(prefix))", repository: redis, close: { await redis.close() })
        case let other:
            throw ConfigError(description: "unknown STORAGE \"\(other)\"; use memory, sqlite, or redis")
        }
    }
}
