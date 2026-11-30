package todos.entity

import java.time.Instant
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertFalse

class TodoTest {
    private val now = Instant.parse("2026-11-26T10:00:00Z")

    @Test
    fun `create trims the title and starts incomplete`() {
        val todo = Todo.create("  Buy milk  ", "2% please", now)

        assertEquals("Buy milk", todo.title)
        assertEquals("2% please", todo.description)
        assertFalse(todo.completed)
        assertEquals(now, todo.createdAt)
        assertEquals(now, todo.updatedAt)
    }

    @Test
    fun `blank title is rejected`() {
        assertFailsWith<ValidationException> { Todo.create("   ", "", now) }
    }

    @Test
    fun `title length limit is 200 characters`() {
        assertEquals(200, Todo.create("a".repeat(200), "", now).title.length)
        assertFailsWith<ValidationException> { Todo.create("a".repeat(201), "", now) }
    }

    @Test
    fun `description length limit is 2000 characters`() {
        Todo.create("t", "d".repeat(2000), now)
        assertFailsWith<ValidationException> { Todo.create("t", "d".repeat(2001), now) }
    }

    @Test
    fun `withTitle validates and trims`() {
        val todo = Todo.create("Buy milk", "", now)

        assertEquals("Buy oat milk", todo.withTitle(" Buy oat milk ").title)
        assertFailsWith<ValidationException> { todo.withTitle("") }
    }
}
