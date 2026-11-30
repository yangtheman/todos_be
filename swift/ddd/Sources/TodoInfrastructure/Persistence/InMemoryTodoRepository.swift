import TodoDomain

/// In-memory implementation of the domain's TodoRepository. An `actor` serializes
/// access, so concurrent requests can't race on the dictionary or the id counter.
public actor InMemoryTodoRepository: TodoRepository {
    private var todos: [TodoId: Todo] = [:]
    private var lastId = 0

    public init() {}

    public func nextId() -> TodoId {
        lastId += 1
        return try! TodoId(lastId) // lastId starts at 1, so always valid
    }

    public func findById(_ id: TodoId) -> Todo? { todos[id] }

    public func findAll() -> [Todo] { Array(todos.values) }

    public func save(_ todo: Todo) { todos[todo.id] = todo }

    public func delete(_ id: TodoId) { todos[id] = nil }
}
