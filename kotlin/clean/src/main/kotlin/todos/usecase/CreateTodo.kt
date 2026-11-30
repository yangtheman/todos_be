package todos.usecase

import java.time.Instant
import todos.entity.Todo

class CreateTodo(
    private val repository: TodoRepository,
    private val now: () -> Instant,
) {
    fun execute(input: CreateTodoInput): TodoOutput {
        // Validate before storing so a rejected request never consumes an id.
        val todo = Todo.create(input.title, input.description, now())
        return repository.add(todo).toOutput()
    }
}
