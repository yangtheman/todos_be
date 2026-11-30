package todos.todo.domain

/**
 * A trimmed, non-blank title of at most 200 characters. The constructor is private,
 * so `of` is the only way to get a Title and an invalid one cannot exist.
 */
@JvmInline
value class Title private constructor(val value: String) {
    companion object {
        const val MAX_LENGTH = 200

        fun of(raw: String): Title {
            val trimmed = raw.trim()
            if (trimmed.isEmpty()) throw InvalidTodoException("title must not be blank")
            // String.length counts UTF-16 units; codePointCount counts characters.
            if (trimmed.codePointCount(0, trimmed.length) > MAX_LENGTH) {
                throw InvalidTodoException("title must be at most $MAX_LENGTH characters")
            }
            return Title(trimmed)
        }
    }
}
