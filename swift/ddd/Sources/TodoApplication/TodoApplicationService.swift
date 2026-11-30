import Foundation
import TodoDomain

/// Where domain events go after a successful save.
public protocol EventPublisher: Sendable {
    func publish(_ events: [TodoEvent]) async
}

/// Partial update from a client. nil means the field was absent.
public struct TodoChanges: Sendable {
    public let title: String?
    public let description: String?
    public let completed: Bool?

    public init(title: String? = nil, description: String? = nil, completed: Bool? = nil) {
        self.title = title
        self.description = description
        self.completed = completed
    }
}

/// Application service: loads aggregates, calls domain behavior, saves, publishes events.
/// Holds no business rules itself.
public struct TodoApplicationService: Sendable {
    let repository: any TodoRepository
    let events: any EventPublisher

    public init(repository: any TodoRepository, events: any EventPublisher) {
        self.repository = repository
        self.events = events
    }

    public func list() async throws -> [Todo] {
        try await repository.findAll().sorted { $0.id < $1.id }
    }

    public func get(_ rawId: Int) async throws -> Todo {
        try await load(rawId)
    }

    public func create(title: String, description: String?) async throws -> Todo {
        // Build value objects first so invalid input never consumes an id.
        let title = try Title(title)
        let description = try description.map(Description.init) ?? .empty
        var todo = Todo.create(id: try await repository.nextId(), title: title, description: description)
        return try await commit(&todo)
    }

    /// Translates a partial patch into domain verbs: rename, changeDescription, complete, reopen.
    public func update(_ rawId: Int, _ changes: TodoChanges) async throws -> Todo {
        var todo = try await load(rawId)
        let title = try changes.title.map(Title.init)
        let description = try changes.description.map(Description.init)

        if let title { todo.rename(to: title) }
        if let description { todo.changeDescription(to: description) }
        switch changes.completed {
        case true?: todo.complete()
        case false?: todo.reopen()
        case nil: break
        }
        return try await commit(&todo)
    }

    public func delete(_ rawId: Int) async throws {
        let todo = try await load(rawId)
        try await repository.delete(todo.id)
        await events.publish([.deleted(todo.id, at: Date())])
    }

    private func load(_ rawId: Int) async throws -> Todo {
        // An id of 0 or less can't name an existing todo, so treat it as not found.
        guard let id = try? TodoId(rawId), let todo = try await repository.findById(id) else {
            throw TodoNotFound(id: rawId)
        }
        return todo
    }

    private func commit(_ todo: inout Todo) async throws -> Todo {
        let pending = todo.pullEvents()
        try await repository.save(todo)
        await events.publish(pending)
        return todo
    }
}

public struct TodoNotFound: Error, Equatable, Sendable {
    public let id: Int
}
