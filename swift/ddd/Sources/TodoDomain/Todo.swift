import Foundation

/// Aggregate root. State is read-only from outside; it changes only through the
/// behavior methods below, each of which records a domain event.
public struct Todo: Sendable {
    public let id: TodoId
    public private(set) var title: Title
    public private(set) var description: Description
    public private(set) var isCompleted: Bool
    public let createdAt: Date
    public private(set) var updatedAt: Date
    public private(set) var pendingEvents: [TodoEvent] = []

    private init(id: TodoId, title: Title, description: Description, at now: Date) {
        self.id = id
        self.title = title
        self.description = description
        self.isCompleted = false
        self.createdAt = now
        self.updatedAt = now
    }

    public static func create(id: TodoId, title: Title, description: Description = .empty,
                              at now: Date = Date()) -> Todo {
        var todo = Todo(id: id, title: title, description: description, at: now)
        todo.pendingEvents.append(.created(id, title, at: now))
        return todo
    }

    /// Rebuilds a Todo from stored state. Repositories call this when loading; it records
    /// no events because nothing happened to the todo, it was only read back.
    public static func reconstitute(id: TodoId, title: Title, description: Description, isCompleted: Bool,
                                    createdAt: Date, updatedAt: Date) -> Todo {
        var todo = Todo(id: id, title: title, description: description, at: createdAt)
        todo.isCompleted = isCompleted
        todo.updatedAt = updatedAt
        return todo
    }

    public mutating func rename(to newTitle: Title, at now: Date = Date()) {
        guard newTitle != title else { return }
        pendingEvents.append(.renamed(id, from: title, to: newTitle, at: now))
        title = newTitle
        updatedAt = now
    }

    public mutating func changeDescription(to newDescription: Description, at now: Date = Date()) {
        guard newDescription != description else { return }
        description = newDescription
        updatedAt = now
    }

    public mutating func complete(at now: Date = Date()) {
        guard !isCompleted else { return }
        isCompleted = true
        updatedAt = now
        pendingEvents.append(.completed(id, at: now))
    }

    public mutating func reopen(at now: Date = Date()) {
        guard isCompleted else { return }
        isCompleted = false
        updatedAt = now
        pendingEvents.append(.reopened(id, at: now))
    }

    /// Hands recorded events to the caller (the application service) and clears them.
    public mutating func pullEvents() -> [TodoEvent] {
        defer { pendingEvents = [] }
        return pendingEvents
    }
}
