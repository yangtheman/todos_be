package todos.entity

import java.time.Instant

/** Input that breaks a Todo rule. Outer layers map it to a 400. */
class ValidationException(message: String) : RuntimeException(message)

/**
 * The Todo entity and its rules. It imports nothing from HTTP, JSON, or storage.
 *
 * Immutable: each change returns a new copy, so a failed validation never leaves a
 * half-updated Todo behind. An id of 0 means "not stored yet"; the repository assigns
 * the real id.
 */
data class Todo(
    val id: Long,
    val title: String,
    val description: String,
    val completed: Boolean,
    val createdAt: Instant,
    val updatedAt: Instant,
) {
    fun withTitle(title: String): Todo = copy(title = validTitle(title))

    fun withDescription(description: String): Todo = copy(description = validDescription(description))

    companion object {
        const val MAX_TITLE_LENGTH = 200
        const val MAX_DESCRIPTION_LENGTH = 2000

        fun create(title: String, description: String, now: Instant): Todo =
            Todo(
                id = 0,
                title = validTitle(title),
                description = validDescription(description),
                completed = false,
                createdAt = now,
                updatedAt = now,
            )

        /** Trims the title and checks its length. Returns the trimmed value. */
        fun validTitle(raw: String): String {
            val title = raw.trim()
            if (title.isEmpty()) throw ValidationException("title must not be blank")
            // String.length counts UTF-16 units; codePointCount counts characters.
            if (title.codePointCount(0, title.length) > MAX_TITLE_LENGTH) {
                throw ValidationException("title must be at most $MAX_TITLE_LENGTH characters")
            }
            return title
        }

        fun validDescription(raw: String): String {
            if (raw.codePointCount(0, raw.length) > MAX_DESCRIPTION_LENGTH) {
                throw ValidationException("description must be at most $MAX_DESCRIPTION_LENGTH characters")
            }
            return raw
        }
    }
}
