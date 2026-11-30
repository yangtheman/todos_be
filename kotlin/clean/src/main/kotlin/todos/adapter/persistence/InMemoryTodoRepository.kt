package todos.adapter.persistence

import todos.entity.Todo
import todos.usecase.TodoRepository

/**
 * Implements the use-case port with a sorted map. Ktor serves requests on several
 * threads, so every access goes through one lock.
 */
class InMemoryTodoRepository : TodoRepository {
    private val lock = Any()
    private val todos = sortedMapOf<Long, Todo>()
    private var lastId = 0L

    override fun findAll(): List<Todo> = synchronized(lock) { todos.values.toList() }

    override fun findById(id: Long): Todo? = synchronized(lock) { todos[id] }

    override fun add(todo: Todo): Todo = synchronized(lock) {
        lastId += 1
        val stored = todo.copy(id = lastId)
        todos[stored.id] = stored
        stored
    }

    override fun update(todo: Todo) {
        synchronized(lock) { todos[todo.id] = todo }
    }

    override fun delete(id: Long): Boolean = synchronized(lock) { todos.remove(id) != null }
}
