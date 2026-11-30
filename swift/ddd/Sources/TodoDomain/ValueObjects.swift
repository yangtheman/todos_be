import Foundation


/// Value objects: immutable, compared by value, and valid by construction.
/// A failing initializer means an invalid instance can never exist.

public struct TodoId: Hashable, Comparable, Sendable {
    public let value: Int

    public init(_ value: Int) throws {
        guard value > 0 else { throw DomainError.invalidId }
        self.value = value
    }

    public static func < (lhs: TodoId, rhs: TodoId) -> Bool { lhs.value < rhs.value }
}

public struct Title: Equatable, Sendable {
    public static let maxLength = 200
    public let value: String

    /// Trims surrounding whitespace, then requires 1...200 characters.
    public init(_ raw: String) throws {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw DomainError.blankTitle }
        guard trimmed.count <= Title.maxLength else { throw DomainError.titleTooLong }
        value = trimmed
    }
}

public struct Description: Equatable, Sendable {
    public static let maxLength = 2000
    public static let empty = try! Description("")
    public let value: String

    public init(_ raw: String) throws {
        guard raw.count <= Description.maxLength else { throw DomainError.descriptionTooLong }
        value = raw
    }
}
