package todos.todo.domain

/** A value that breaks a Todo invariant. */
class InvalidTodoException(message: String) : RuntimeException(message)

class TodoNotFoundException(id: TodoId) : RuntimeException("todo ${id.value} not found")
