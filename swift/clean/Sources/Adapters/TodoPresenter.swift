import Foundation
import UseCases
import Vapor

/// Presenter: converts a use-case output DTO into the JSON shape from API.md.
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

    init(_ output: TodoOutput) {
        id = output.id
        title = output.title
        description = output.description
        completed = output.completed
        createdAt = output.createdAt.formatted(.iso8601)
        updatedAt = output.updatedAt.formatted(.iso8601)
    }
}

struct ErrorJSON: Content {
    let error: String
}
