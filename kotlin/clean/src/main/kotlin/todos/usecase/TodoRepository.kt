package todos.usecase

import todos.entity.Todo

/**
 * Port owned by the use-case layer. Adapters implement it; use cases never see the
 * concrete class, so storage can change without touching this package.
 */
interface TodoRepository {
    /** All todos, sorted by id. */
    fun findAll(): List<Todo>

    fun findById(id: Long): Todo?

    /** Stores a new todo and returns it with its assigned id. */
    fun add(todo: Todo): Todo

    fun update(todo: Todo)

    /** Returns false when no todo had that id. */
    fun delete(id: Long): Boolean
}
