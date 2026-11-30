import Foundation
import TodoDomain
import Vapor

/// Wire format for a Todo aggregate (API.md resource shape).
struct TodoJSON: Content {
    let id: Int
    let title: String
    let description: String
    let completed: Bool
    let createdAt: String
    let updatedAt: String

    enum CodingKeys: String, CodingKey {
        case id, title, description, completed
        case createdAt = "created_at"
        case updatedAt = "updated_at"
    }

    init(_ todo: Todo) {
        id = todo.id.value
        title = todo.title.value
        description = todo.description.value
        completed = todo.isCompleted
        createdAt = todo.createdAt.formatted(.iso8601)
        updatedAt = todo.updatedAt.formatted(.iso8601)
    }
}

struct ErrorJSON: Content {
    let error: String
}
