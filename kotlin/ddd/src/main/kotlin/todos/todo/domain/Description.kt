package todos.todo.domain

/** Free text of at most 2000 characters; may be empty. */
@JvmInline
value class Description private constructor(val value: String) {
    companion object {
        const val MAX_LENGTH = 2000

        fun of(raw: String): Description {
            if (raw.codePointCount(0, raw.length) > MAX_LENGTH) {
                throw InvalidTodoException("description must be at most $MAX_LENGTH characters")
            }
            return Description(raw)
        }
    }
}
