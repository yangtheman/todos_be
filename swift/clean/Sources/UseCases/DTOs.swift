import Foundation
import Entities

public struct TodoNotFound: Error, Equatable, Sendable {
    public let id: Int
}

public struct CreateTodoInput: Sendable {
    public let title: String
    public let description: String?
    public init(title: String, description: String?) {
        self.title = title
        self.description = description
    }
}

/// Partial update: nil means "field absent, leave unchanged".
public struct UpdateTodoInput: Sendable {
    public let title: String?
    public let description: String?
    public let completed: Bool?
    public init(title: String?, description: String?, completed: Bool?) {
        self.title = title
        self.description = description
        self.completed = completed
    }
}

public struct TodoOutput: Equatable, Sendable {
    public let id: Int
    public let title: String
    public let description: String
    public let completed: Bool
    public let createdAt: Date
    public let updatedAt: Date

    init(_ todo: Todo) {
        id = todo.id
        title = todo.title
        description = todo.description
        completed = todo.completed
        createdAt = todo.createdAt
        updatedAt = todo.updatedAt
    }
}
