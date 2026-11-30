package todos.adapter.http

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.builtins.ListSerializer
import kotlinx.serialization.json.Json
import todos.usecase.TodoOutput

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
private fun TodoOutput.toResponse() = TodoResponse(
    id = id,
    title = title,
    description = description,
    completed = completed,
    createdAt = createdAt.toString(),
    updatedAt = updatedAt.toString(),
)

internal fun presentTodo(todo: TodoOutput): String =
    Json.encodeToString(TodoResponse.serializer(), todo.toResponse())

internal fun presentTodos(todos: List<TodoOutput>): String =
    Json.encodeToString(ListSerializer(TodoResponse.serializer()), todos.map { it.toResponse() })

internal fun presentError(message: String): String =
    Json.encodeToString(ErrorResponse.serializer(), ErrorResponse(message))
