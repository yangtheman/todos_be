package todos.todo.domain

/**
 * Identity of a Todo. A value class wraps a Long with its own type at compile time
 * but is stored as a plain Long at runtime, so it costs nothing.
 */
@JvmInline
value class TodoId(val value: Long) {
    init {
        if (value < 1) throw InvalidTodoException("id must be a positive integer")
    }
}
