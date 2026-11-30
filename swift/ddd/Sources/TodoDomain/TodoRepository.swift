/// Repository for whole Todo aggregates. The interface belongs to the domain;
/// infrastructure supplies the implementation. Every method `throws` because a
/// real store (SQLite, Redis) can fail with I/O errors.
public protocol TodoRepository: Sendable {
    func nextId() async throws -> TodoId
    func findById(_ id: TodoId) async throws -> Todo?
    func findAll() async throws -> [Todo]
    func save(_ todo: Todo) async throws
    func delete(_ id: TodoId) async throws
}
