package todos.todo.domain

import java.time.Instant

/** Something that happened to a Todo. `sealed` lets a `when` over events be exhaustive. */
sealed interface TodoEvent {
    val todoId: TodoId
    val occurredAt: Instant
}

data class TodoCreated(override val todoId: TodoId, val title: Title, override val occurredAt: Instant) : TodoEvent

data class TodoRenamed(override val todoId: TodoId, val title: Title, override val occurredAt: Instant) : TodoEvent

data class TodoCompleted(override val todoId: TodoId, override val occurredAt: Instant) : TodoEvent

data class TodoReopened(override val todoId: TodoId, override val occurredAt: Instant) : TodoEvent

data class TodoDeleted(override val todoId: TodoId, override val occurredAt: Instant) : TodoEvent
