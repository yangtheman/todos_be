import Foundation

/// A rule violation on a todo's fields.
public struct ValidationError: Error, Equatable, Sendable {
    public let message: String
    public init(_ message: String) { self.message = message }
}

/// The Todo entity and its enterprise rules. Knows nothing about HTTP, JSON, or storage.
public struct Todo: Equatable, Sendable {
    public static let maxTitleLength = 200
    public static let maxDescriptionLength = 2000

    public let id: Int
    public private(set) var title: String
    public private(set) var description: String
    public var completed: Bool
    public let createdAt: Date
    public var updatedAt: Date

    public init(id: Int, title: String, description: String = "", completed: Bool = false,
                createdAt: Date, updatedAt: Date) throws {
        self.id = id
        self.title = try Todo.validTitle(title)
        self.description = try Todo.validDescription(description)
        self.completed = completed
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    public mutating func setTitle(_ title: String) throws {
        self.title = try Todo.validTitle(title)
    }

    public mutating func setDescription(_ description: String) throws {
        self.description = try Todo.validDescription(description)
    }

    /// Trims the title and checks it is 1...200 characters.
    public static func validTitle(_ raw: String) throws -> String {
        let title = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { throw ValidationError("title must not be blank") }
        guard title.count <= maxTitleLength else {
            throw ValidationError("title must be at most \(maxTitleLength) characters")
        }
        return title
    }

    public static func validDescription(_ raw: String) throws -> String {
        guard raw.count <= maxDescriptionLength else {
            throw ValidationError("description must be at most \(maxDescriptionLength) characters")
        }
        return raw
    }
}
