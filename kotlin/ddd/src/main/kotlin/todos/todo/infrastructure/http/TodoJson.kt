package todos.todo.infrastructure.http

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.builtins.ListSerializer
import kotlinx.serialization.json.Json
import todos.todo.domain.Todo

/** Wire format for a todo. Field names follow API.md, not Kotlin naming. */
@Serializable
data class TodoResponse(
    val id: Long,
    val title: String,
    val description: String,
    val completed: Boolean,
    @SerialName("created_at") val createdAt: String,
    @SerialName("updated_at") val updatedAt: String,
)

@Serializable
data class ErrorResponse(val error: String)

// Instant.toString() is ISO-8601 in UTC with a Z suffix, which is valid RFC 3339.
private fun Todo.toResponse() = TodoResponse(
    id = id.value,
    title = title.value,
    description = description.value,
    completed = completed,
    createdAt = createdAt.toString(),
    updatedAt = updatedAt.toString(),
)

internal fun todoJson(todo: Todo): String =
    Json.encodeToString(TodoResponse.serializer(), todo.toResponse())

internal fun todosJson(todos: List<Todo>): String =
    Json.encodeToString(ListSerializer(TodoResponse.serializer()), todos.map { it.toResponse() })

internal fun errorJson(message: String): String =
    Json.encodeToString(ErrorResponse.serializer(), ErrorResponse(message))
