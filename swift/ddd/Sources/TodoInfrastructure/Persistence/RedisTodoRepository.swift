import Foundation
import NIOCore
import RediStack
import TodoDomain

public struct RedisStoreError: Error, CustomStringConvertible {
    public let description: String
}

/// The domain's TodoRepository backed by Redis through RediStack. Key layout (API.md):
///   <prefix>next_id    counter, INCR allocates an id
///   <prefix>todo:<id>  the todo as JSON, same shape as the API resource
///   <prefix>ids        sorted set, member and score = id
/// An `actor` so the non-Sendable connection pool is only touched from one place.
public actor RedisTodoRepository: TodoRepository {
    private let pool: RedisConnectionPool
    private let prefix: String

    /// Connects to `url` (e.g. redis://localhost:6380) and sends PING so a bad URL fails at startup.
    public static func connect(url: String, prefix: String, on eventLoop: any EventLoop) async throws -> RedisTodoRepository {
        guard let parsed = URL(string: url), parsed.scheme == "redis", let host = parsed.host, !host.isEmpty else {
            throw RedisStoreError(description: "REDIS_URL must look like redis://host:port, got \(url)")
        }
        let address = try SocketAddress.makeAddressResolvingHost(host, port: parsed.port ?? 6379)
        let database = Int(parsed.lastPathComponent)
        let pool = RedisConnectionPool(
            configuration: .init(
                initialServerConnectionAddresses: [address],
                maximumConnectionCount: .maximumActiveConnections(4),
                connectionFactoryConfiguration: .init(connectionInitialDatabase: database,
                                                      connectionPassword: parsed.password),
                connectionRetryTimeout: .seconds(5)),
            boundEventLoop: eventLoop)
        let repository = RedisTodoRepository(pool: pool, prefix: prefix)
        try await repository.ping()
        return repository
    }

    private init(pool: RedisConnectionPool, prefix: String) {
        self.pool = pool
        self.prefix = prefix
    }

    public func close() async {
        let promise = pool.eventLoop.makePromise(of: Void.self)
        pool.close(promise: promise)
        try? await promise.futureResult.get()
    }

    public func nextId() async throws -> TodoId {
        guard let id = try await send("INCR", [key("next_id")], { $0.int }) else {
            throw RedisStoreError(description: "INCR \(key("next_id")) returned a non-integer")
        }
        return try TodoId(id)
    }

    public func findById(_ id: TodoId) async throws -> Todo? {
        guard let json = try await send("GET", [key("todo:\(id.value)")], { $0.string }) else { return nil }
        return try Self.decode(json)
    }

    public func findAll() async throws -> [Todo] {
        let ids = try await send("ZRANGE", [key("ids"), "0", "-1"]) { $0.array?.compactMap(\.string) ?? [] }
        guard !ids.isEmpty else { return [] }
        let values = try await send("MGET", ids.map { key("todo:\($0)") }) { $0.array?.map(\.string) ?? [] }
        return try values.compactMap { $0 }.map(Self.decode)
    }

    /// SET and ZADD run in one Lua script so a crash can't leave the JSON without its index entry.
    public func save(_ todo: Todo) async throws {
        let script = "redis.call('SET', KEYS[1], ARGV[1]); redis.call('ZADD', KEYS[2], ARGV[2], ARGV[2])"
        _ = try await send("EVAL", [script, "2", key("todo:\(todo.id.value)"), key("ids"),
                                    try Self.encode(todo), String(todo.id.value)]) { _ in () }
    }

    public func delete(_ id: TodoId) async throws {
        let script = "redis.call('ZREM', KEYS[2], ARGV[1]); redis.call('DEL', KEYS[1])"
        _ = try await send("EVAL", [script, "2", key("todo:\(id.value)"), key("ids"), String(id.value)]) { _ in () }
    }

    /// Test helper: deletes every key under this repository's prefix.
    func deleteAllKeys() async throws {
        let script = "for _, k in ipairs(redis.call('KEYS', ARGV[1])) do redis.call('DEL', k) end"
        _ = try await send("EVAL", [script, "0", prefix + "*"]) { _ in () }
    }

    // MARK: - Helpers

    private func ping() async throws {
        _ = try await send("PING", []) { _ in () }
    }

    private func key(_ suffix: String) -> String { prefix + suffix }

    /// Sends a command and converts the reply on the event loop. RESPValue isn't Sendable,
    /// so only the converted (Sendable) result crosses back into this actor.
    private func send<T: Sendable>(_ command: String, _ args: [String],
                                   _ convert: @escaping @Sendable (RESPValue) -> T) async throws -> T {
        try await pool.send(command: command, with: args.map { RESPValue(from: $0) }).map(convert).get()
    }

    // MARK: - JSON mapping

    /// Stored JSON shape: identical to the API resource.
    private struct Record: Codable {
        let id: Int
        let title: String
        let description: String
        let completed: Bool
        let created_at: String
        let updated_at: String
    }

    private static func encode(_ todo: Todo) throws -> String {
        let record = Record(id: todo.id.value, title: todo.title.value, description: todo.description.value,
                            completed: todo.isCompleted, created_at: todo.createdAt.formatted(.iso8601),
                            updated_at: todo.updatedAt.formatted(.iso8601))
        return String(decoding: try JSONEncoder().encode(record), as: UTF8.self)
    }

    private static func decode(_ json: String) throws -> Todo {
        let r = try JSONDecoder().decode(Record.self, from: Data(json.utf8))
        return Todo.reconstitute(id: try TodoId(r.id), title: try Title(r.title),
                                 description: try Description(r.description), isCompleted: r.completed,
                                 createdAt: try Date(r.created_at, strategy: .iso8601),
                                 updatedAt: try Date(r.updated_at, strategy: .iso8601))
    }
}
