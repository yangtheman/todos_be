import Entities
import UseCases

/// Implements the TodoRepository port. An `actor` serializes access to its state,
/// so concurrent requests can't corrupt the dictionary or hand out the same id twice.
public actor InMemoryTodoRepository: TodoRepository {
    private var todos: [Int: Todo] = [:]
    private var lastId = 0

    public init() {}

    public func nextId() -> Int {
        lastId += 1
        return lastId
    }

    public func find(id: Int) -> Todo? { todos[id] }

    public func all() -> [Todo] { Array(todos.values) }

    public func save(_ todo: Todo) { todos[todo.id] = todo }

    public func delete(id: Int) -> Bool { todos.removeValue(forKey: id) != nil }
}
