package todos.todo.domain

/** Loads and stores whole Todo aggregates. Lives in the domain; infrastructure implements it. */
interface TodoRepository {
    /** Reserves a new id. Ids are never reused. */
    fun nextId(): TodoId

    fun findById(id: TodoId): Todo?

    /** All todos, sorted by id. */
    fun findAll(): List<Todo>

    fun save(todo: Todo)

    fun delete(id: TodoId)
}
