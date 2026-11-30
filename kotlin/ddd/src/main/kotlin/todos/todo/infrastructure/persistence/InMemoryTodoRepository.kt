package todos.todo.infrastructure.persistence

import java.time.Instant
import todos.todo.domain.Description
import todos.todo.domain.Title
import todos.todo.domain.Todo
import todos.todo.domain.TodoId
import todos.todo.domain.TodoRepository

/**
 * Stores plain snapshots, not live aggregates, so a caller mutating a loaded Todo
 * changes nothing until it calls save. One lock guards all access because Ktor
 * serves requests on several threads.
 */
class InMemoryTodoRepository : TodoRepository {
    private data class Record(
        val id: Long,
        val title: String,
        val description: String,
        val completed: Boolean,
        val createdAt: Instant,
        val updatedAt: Instant,
    )

    private val lock = Any()
    private val records = sortedMapOf<Long, Record>()
    private var lastId = 0L

    override fun nextId(): TodoId = synchronized(lock) {
        lastId += 1
        TodoId(lastId)
    }

    override fun findById(id: TodoId): Todo? = synchronized(lock) { records[id.value] }?.toAggregate()

    override fun findAll(): List<Todo> = synchronized(lock) { records.values.toList() }.map { it.toAggregate() }

    override fun save(todo: Todo) {
        synchronized(lock) { records[todo.id.value] = todo.toRecord() }
    }

    override fun delete(id: TodoId) {
        synchronized(lock) { records.remove(id.value) }
    }

    private fun Record.toAggregate(): Todo = Todo.reconstitute(
        id = TodoId(id),
        title = Title.of(title),
        description = Description.of(description),
        completed = completed,
        createdAt = createdAt,
        updatedAt = updatedAt,
    )

    private fun Todo.toRecord() = Record(
        id = id.value,
        title = title.value,
        description = description.value,
        completed = completed,
        createdAt = createdAt,
        updatedAt = updatedAt,
    )
}
