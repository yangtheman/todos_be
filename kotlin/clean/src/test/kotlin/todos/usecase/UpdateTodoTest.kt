package todos.usecase

import java.time.Instant
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertFalse
import kotlin.test.assertTrue
import todos.adapter.persistence.InMemoryTodoRepository
import todos.entity.Todo
import todos.entity.ValidationException

class UpdateTodoTest {
    private val created = Instant.parse("2026-11-26T10:00:00Z")
    private val later = Instant.parse("2026-11-26T11:00:00Z")
    private val repository = InMemoryTodoRepository()
    private val id = repository.add(Todo.create("Buy milk", "2% please", created)).id
    private val updateTodo = UpdateTodo(repository) { later }

    @Test
    fun `completing changes only completed and updatedAt`() {
        val output = updateTodo.execute(UpdateTodoInput(id = id, completed = true))

        assertTrue(output.completed)
        assertEquals("Buy milk", output.title)
        assertEquals("2% please", output.description)
        assertEquals(created, output.createdAt)
        assertEquals(later, output.updatedAt)
        assertTrue(repository.findById(id)!!.completed)
    }

    @Test
    fun `invalid field rejects the whole patch`() {
        assertFailsWith<ValidationException> {
            updateTodo.execute(UpdateTodoInput(id = id, title = " ", completed = true))
        }

        val stored = repository.findById(id)!!
        assertEquals("Buy milk", stored.title)
        assertFalse(stored.completed)
    }

    @Test
    fun `unknown id is not found`() {
        assertFailsWith<TodoNotFoundException> {
            updateTodo.execute(UpdateTodoInput(id = 999, completed = true))
        }
    }
}
