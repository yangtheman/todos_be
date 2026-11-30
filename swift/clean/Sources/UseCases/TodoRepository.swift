import Entities

/// Port owned by the use-case layer. Adapters implement it; use cases depend only on this protocol.
/// Every method `throws` because a real store (SQLite, Redis) can fail with I/O errors.
public protocol TodoRepository: Sendable {
    func nextId() async throws -> Int
    func find(id: Int) async throws -> Todo?
    func all() async throws -> [Todo]
    func save(_ todo: Todo) async throws
    /// Returns false when no todo had that id.
    func delete(id: Int) async throws -> Bool
}
