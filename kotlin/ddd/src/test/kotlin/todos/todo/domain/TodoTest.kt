package todos.todo.domain

import java.time.Instant
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

class TodoTest {
    private val created = Instant.parse("2026-11-26T10:00:00Z")
    private val later = Instant.parse("2026-11-26T11:00:00Z")
    private val id = TodoId(1)

    private fun newTodo() = Todo.create(id, Title.of("Buy milk"), Description.of(""), created)

    @Test
    fun `create records TodoCreated`() {
        val todo = newTodo()

        assertEquals(listOf<TodoEvent>(TodoCreated(id, Title.of("Buy milk"), created)), todo.pullEvents())
        assertTrue(todo.pullEvents().isEmpty())
    }

    @Test
    fun `complete then reopen records both events`() {
        val todo = newTodo()
        todo.pullEvents()

        todo.complete(later)
        assertTrue(todo.completed)
        assertEquals(later, todo.updatedAt)

        todo.reopen(later)
        assertEquals(false, todo.completed)
        assertEquals(listOf(TodoCompleted(id, later), TodoReopened(id, later)), todo.pullEvents())
    }

    @Test
    fun `completing a completed todo changes nothing`() {
        val todo = newTodo()
        todo.complete(created)
        todo.pullEvents()

        todo.complete(later)

        assertEquals(created, todo.updatedAt)
        assertTrue(todo.pullEvents().isEmpty())
    }

    @Test
    fun `rename records TodoRenamed`() {
        val todo = newTodo()
        todo.pullEvents()

        todo.rename(Title.of("Buy oat milk"), later)

        assertEquals("Buy oat milk", todo.title.value)
        assertEquals(listOf<TodoEvent>(TodoRenamed(id, Title.of("Buy oat milk"), later)), todo.pullEvents())
    }
}
