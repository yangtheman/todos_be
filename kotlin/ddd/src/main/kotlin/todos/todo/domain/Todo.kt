package todos.todo.domain

import java.time.Instant

/**
 * Aggregate root. State changes only through the behavior methods below; every
 * property has a private setter. Each change records a domain event, which the
 * application service publishes after saving.
 */
class Todo private constructor(
    val id: TodoId,
    title: Title,
    description: Description,
    completed: Boolean,
    val createdAt: Instant,
    updatedAt: Instant,
) {
    var title: Title = title
        private set
    var description: Description = description
        private set
    var completed: Boolean = completed
        private set
    var updatedAt: Instant = updatedAt
        private set

    private val pendingEvents = mutableListOf<TodoEvent>()

    fun rename(newTitle: Title, at: Instant) {
        if (newTitle == title) return
        title = newTitle
        updatedAt = at
        pendingEvents += TodoRenamed(id, newTitle, at)
    }

    fun changeDescription(newDescription: Description, at: Instant) {
        if (newDescription == description) return
        description = newDescription
        updatedAt = at
    }

    fun complete(at: Instant) {
        if (completed) return
        completed = true
        updatedAt = at
        pendingEvents += TodoCompleted(id, at)
    }

    fun reopen(at: Instant) {
        if (!completed) return
        completed = false
        updatedAt = at
        pendingEvents += TodoReopened(id, at)
    }

    /** Records the deletion. The repository removes the stored aggregate. */
    fun delete(at: Instant) {
        pendingEvents += TodoDeleted(id, at)
    }

    /** Returns the events recorded since the last call and clears them. */
    fun pullEvents(): List<TodoEvent> {
        val events = pendingEvents.toList()
        pendingEvents.clear()
        return events
    }

    companion object {
        fun create(id: TodoId, title: Title, description: Description, at: Instant): Todo {
            val todo = Todo(id, title, description, completed = false, createdAt = at, updatedAt = at)
            todo.pendingEvents += TodoCreated(id, title, at)
            return todo
        }

        /** Rebuilds a stored aggregate. Records no events: nothing new happened. */
        fun reconstitute(
            id: TodoId,
            title: Title,
            description: Description,
            completed: Boolean,
            createdAt: Instant,
            updatedAt: Instant,
        ): Todo = Todo(id, title, description, completed, createdAt, updatedAt)
    }
}
