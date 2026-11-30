package todos.todo.domain

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith

class ValueObjectsTest {
    @Test
    fun `title is trimmed`() {
        assertEquals("Buy milk", Title.of("  Buy milk  ").value)
    }

    @Test
    fun `blank title is rejected`() {
        assertFailsWith<InvalidTodoException> { Title.of("   ") }
    }

    @Test
    fun `title length limit is 200 characters`() {
        Title.of("a".repeat(200))
        assertFailsWith<InvalidTodoException> { Title.of("a".repeat(201)) }
    }

    @Test
    fun `description length limit is 2000 characters`() {
        assertEquals("", Description.of("").value)
        Description.of("d".repeat(2000))
        assertFailsWith<InvalidTodoException> { Description.of("d".repeat(2001)) }
    }

    @Test
    fun `todo id must be positive`() {
        assertEquals(1L, TodoId(1).value)
        assertFailsWith<InvalidTodoException> { TodoId(0) }
    }
}
