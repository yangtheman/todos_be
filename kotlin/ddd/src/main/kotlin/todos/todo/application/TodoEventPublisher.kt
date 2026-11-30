package todos.todo.application

import todos.todo.domain.TodoEvent

/** Where the application service sends domain events after a successful save. */
fun interface TodoEventPublisher {
    fun publish(events: List<TodoEvent>)
}
