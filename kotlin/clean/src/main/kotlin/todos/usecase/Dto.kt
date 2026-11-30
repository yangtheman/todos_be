package todos.usecase

import java.time.Instant
import todos.entity.Todo

data class CreateTodoInput(val title: String, val description: String = "")

/** A null field was absent from the request and stays unchanged. */
data class UpdateTodoInput(
    val id: Long,
    val title: String? = null,
    val description: String? = null,
    val completed: Boolean? = null,
)

data class TodoOutput(
    val id: Long,
    val title: String,
    val description: String,
    val completed: Boolean,
    val createdAt: Instant,
    val updatedAt: Instant,
)

class TodoNotFoundException(id: Long) : RuntimeException("todo $id not found")

internal fun Todo.toOutput() = TodoOutput(id, title, description, completed, createdAt, updatedAt)
