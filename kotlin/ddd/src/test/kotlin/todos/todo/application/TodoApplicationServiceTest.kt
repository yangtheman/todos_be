package todos.todo.application

import java.time.Instant
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertFalse
import kotlin.test.assertTrue
import todos.todo.domain.InvalidTodoException
import todos.todo.domain.TodoCompleted
import todos.todo.domain.TodoCreated
import todos.todo.domain.TodoEvent
import todos.todo.domain.TodoId
import todos.todo.domain.TodoNotFoundException
import todos.todo.infrastructure.persistence.InMemoryTodoRepository

class TodoApplicationServiceTest {
    private val now = Instant.parse("2026-11-26T10:00:00Z")
    private val repository = InMemoryTodoRepository()
    private val published = mutableListOf<TodoEvent>()
    private val service = TodoApplicationService(repository, { published += it }, { now })

    @Test
    fun `create saves the todo and publishes TodoCreated`() {
        val todo = service.createTodo(CreateTodoCommand(title = "  Buy milk  "))

        assertEquals(1L, todo.id.value)
        assertEquals("Buy milk", repository.findById(TodoId(1))!!.title.value)
        assertTrue(published.single() is TodoCreated)
    }

    @Test
    fun `rejected create does not consume an id`() {
        assertFailsWith<InvalidTodoException> { service.createTodo(CreateTodoCommand(title = " ")) }

        assertEquals(1L, service.createTodo(CreateTodoCommand(title = "Walk dog")).id.value)
    }

    @Test
    fun `patch completed true becomes complete`() {
        val id = service.createTodo(CreateTodoCommand(title = "Buy milk")).id.value
        published.clear()

        val todo = service.updateTodo(UpdateTodoCommand(id = id, completed = true))

        assertTrue(todo.completed)
        assertTrue(repository.findById(TodoId(id))!!.completed)
        assertEquals(listOf<TodoEvent>(TodoCompleted(TodoId(id), now)), published)
    }

    @Test
    fun `invalid field rejects the whole patch`() {
        val id = service.createTodo(CreateTodoCommand(title = "Buy milk")).id.value

        assertFailsWith<InvalidTodoException> {
            service.updateTodo(UpdateTodoCommand(id = id, title = "", completed = true))
        }

        assertFalse(repository.findById(TodoId(id))!!.completed)
    }

    @Test
    fun `unknown id is not found`() {
        assertFailsWith<TodoNotFoundException> { service.deleteTodo(999) }
    }
}
