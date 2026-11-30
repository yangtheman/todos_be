package todos.todo.application

data class CreateTodoCommand(val title: String, val description: String = "")

/** A null field was absent from the request and stays unchanged. */
data class UpdateTodoCommand(
    val id: Long,
    val title: String? = null,
    val description: String? = null,
    val completed: Boolean? = null,
)
