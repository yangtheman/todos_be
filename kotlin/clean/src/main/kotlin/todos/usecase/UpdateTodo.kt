package todos.usecase

import java.time.Instant

/** Applies a partial patch: only non-null input fields change. */
class UpdateTodo(
    private val repository: TodoRepository,
    private val now: () -> Instant,
) {
    fun execute(input: UpdateTodoInput): TodoOutput {
        var todo = repository.findById(input.id) ?: throw TodoNotFoundException(input.id)
        // Todo is immutable, so a validation failure here leaves the stored todo untouched.
        input.title?.let { todo = todo.withTitle(it) }
        input.description?.let { todo = todo.withDescription(it) }
        input.completed?.let { todo = todo.copy(completed = it) }
        todo = todo.copy(updatedAt = now())
        repository.update(todo)
        return todo.toOutput()
    }
}
