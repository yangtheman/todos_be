package todos.todo.application

import java.time.Instant
import todos.todo.domain.Description
import todos.todo.domain.Title
import todos.todo.domain.Todo
import todos.todo.domain.TodoId
import todos.todo.domain.TodoNotFoundException
import todos.todo.domain.TodoRepository

/**
 * Coordinates each operation: load the aggregate, call its behavior, save it, then
 * publish the events it recorded. Holds no business rules of its own.
 */
class TodoApplicationService(
    private val repository: TodoRepository,
    private val publisher: TodoEventPublisher,
    private val now: () -> Instant,
) {
    fun listTodos(): List<Todo> = repository.findAll()

    fun getTodo(id: Long): Todo = load(TodoId(id))

    fun createTodo(command: CreateTodoCommand): Todo {
        // Build value objects first so a rejected request never consumes an id.
        val title = Title.of(command.title)
        val description = Description.of(command.description)
        val todo = Todo.create(repository.nextId(), title, description, now())
        return commit(todo)
    }

    /** Translates a partial patch into domain verbs: rename, changeDescription, complete, reopen. */
    fun updateTodo(command: UpdateTodoCommand): Todo {
        val todo = load(TodoId(command.id))
        // Validate every field before changing anything, so a bad field rejects the whole patch.
        val title = command.title?.let { Title.of(it) }
        val description = command.description?.let { Description.of(it) }
        val at = now()

        if (title != null) todo.rename(title, at)
        if (description != null) todo.changeDescription(description, at)
        when (command.completed) {
            true -> todo.complete(at)
            false -> todo.reopen(at)
            null -> {}
        }
        return commit(todo)
    }

    fun deleteTodo(id: Long) {
        val todo = load(TodoId(id))
        todo.delete(now())
        repository.delete(todo.id)
        publisher.publish(todo.pullEvents())
    }

    private fun load(id: TodoId): Todo = repository.findById(id) ?: throw TodoNotFoundException(id)

    private fun commit(todo: Todo): Todo {
        repository.save(todo)
        publisher.publish(todo.pullEvents())
        return todo
    }
}
