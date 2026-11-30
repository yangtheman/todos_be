import Entities
import Foundation
import NIOPosix
import Testing
import UseCases
@testable import Adapters

/// Whole seconds, because SQLite and Redis store RFC 3339 timestamps without fractions.
private let now = Date(timeIntervalSince1970: 1_795_000_000)

private func makeTodo(id: Int, title: String = "Buy milk") throws -> Todo {
    try Todo(id: id, title: title, description: "2% please", createdAt: now, updatedAt: now)
}

/// The same contract checks run against every repository implementation.
private func checkContract(_ repository: any TodoRepository) async throws {
    let first = try await repository.nextId()
    let second = try await repository.nextId()
    #expect(second > first)

    var todo = try makeTodo(id: second)
    try await repository.save(todo)
    try await repository.save(try makeTodo(id: first, title: "Walk dog"))
    #expect(try await repository.find(id: second) == todo)
    #expect(try await repository.all().map(\.id) == [first, second])

    todo.completed = true
    try todo.setTitle("Buy oat milk")
    try await repository.save(todo)
    #expect(try await repository.find(id: second) == todo)

    #expect(try await repository.delete(id: second))
    #expect(try await repository.delete(id: second) == false)
    #expect(try await repository.find(id: second) == nil)
    #expect(try await repository.nextId() > second)
}

@Suite struct SQLiteTodoRepositoryTests {
    let path = FileManager.default.temporaryDirectory
        .appendingPathComponent("todos-\(UUID().uuidString).db").path

    @Test func satisfiesRepositoryContract() async throws {
        defer { try? FileManager.default.removeItem(atPath: path) }
        try await checkContract(try SQLiteTodoRepository(path: path))
    }

    @Test func dataAndIdCounterSurviveReopen() async throws {
        defer { try? FileManager.default.removeItem(atPath: path) }
        let id: Int
        do {
            let repository = try SQLiteTodoRepository(path: path)
            id = try await repository.nextId()
            try await repository.save(try makeTodo(id: id))
            _ = try await repository.delete(id: id)
        }
        let reopened = try SQLiteTodoRepository(path: path)
        #expect(try await reopened.nextId() == id + 1)
    }
}

@Suite(.enabled(if: redisReachable(), "Redis not reachable on localhost:6380"))
struct RedisTodoRepositoryTests {
    @Test func satisfiesRepositoryContract() async throws {
        let repository = try await RedisTodoRepository.connect(
            url: "redis://localhost:6380", prefix: "todos:swift:clean:test:\(UUID().uuidString):",
            on: MultiThreadedEventLoopGroup.singleton.any())
        do {
            try await checkContract(repository)
        } catch {
            try await repository.deleteAllKeys()
            throw error
        }
        try await repository.deleteAllKeys()
        await repository.close()
    }
}

/// Plain TCP connect, so the Redis suite skips itself instead of failing when Redis is down.
private func redisReachable() -> Bool {
    let fd = socket(AF_INET, SOCK_STREAM, 0)
    guard fd >= 0 else { return false }
    defer { close(fd) }
    var addr = sockaddr_in()
    addr.sin_family = sa_family_t(AF_INET)
    addr.sin_port = in_port_t(6380).bigEndian
    addr.sin_addr.s_addr = inet_addr("127.0.0.1")
    return withUnsafePointer(to: &addr) {
        $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
            connect(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) == 0
        }
    }
}
