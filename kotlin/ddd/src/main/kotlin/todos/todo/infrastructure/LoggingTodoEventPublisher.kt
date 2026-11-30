package todos.todo.infrastructure

import org.slf4j.LoggerFactory
import todos.todo.application.TodoEventPublisher
import todos.todo.domain.TodoEvent

/** Publishes domain events by logging them. A message broker would replace this class. */
class LoggingTodoEventPublisher : TodoEventPublisher {
    private val log = LoggerFactory.getLogger(LoggingTodoEventPublisher::class.java)

    override fun publish(events: List<TodoEvent>) {
        events.forEach { log.info("domain event: {}", it) }
    }
}
