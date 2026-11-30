package todos.todo.infrastructure.persistence

import java.time.Instant
import kotlin.test.AfterTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull
import kotlin.test.assertTrue
import todos.todo.domain.Description
import todos.todo.domain.Title
import todos.todo.domain.Todo
import todos.todo.domain.TodoId
import todos.todo.domain.TodoRepository

/**
 * Behavior every TodoRepository implementation must share. Each adapter test extends
 * this and supplies an empty store; JUnit runs the inherited tests once per subclass.
 */
abstract class TodoRepositoryContract {
    protected val created: Instant = Instant.parse("2026-11-26T10:00:00.123Z")
    private val opened = mutableListOf<TodoRepository>()

    /** A repository over an empty store. */
    protected abstract fun openEmpty(): TodoRepository

    protected val repository by lazy { openEmpty().also { opened += it } }

    @AfterTest
    fun closeRepositories() {
        opened.forEach { (it as? AutoCloseable)?.close() }
    }

    /** Creates and saves a todo with a freshly reserved id. */
    protected fun TodoRepository.saveNew(title: String): Todo =
        Todo.create(nextId(), Title.of(title), Description.of("desc $title"), created).also { save(it) }

    private fun Todo.state() = listOf(id, title, description, completed, createdAt, updatedAt)

    @Test
    fun `nextId starts at 1 and save round-trips every field`() {
        val todo = repository.saveNew("Buy milk")

        assertEquals(TodoId(1), todo.id)
        assertEquals(todo.state(), repository.findById(TodoId(1))!!.state())
    }

    @Test
    fun `findAll returns todos sorted by id`() {
        repeat(3) { repository.saveNew("t$it") }

        assertEquals(listOf(1L, 2L, 3L), repository.findAll().map { it.id.value })
    }

    @Test
    fun `save overwrites a stored aggregate`() {
        val todo = repository.saveNew("Buy milk")
        val later = created.plusSeconds(60)
        todo.rename(Title.of("Buy oat milk"), later)
        todo.complete(later)

        repository.save(todo)

        val loaded = repository.findById(todo.id)!!
        assertEquals(todo.state(), loaded.state())
        assertTrue(loaded.pullEvents().isEmpty(), "a loaded aggregate carries no events")
    }

    @Test
    fun `delete removes the aggregate`() {
        val todo = repository.saveNew("Buy milk")

        repository.delete(todo.id)

        assertNull(repository.findById(todo.id))
        assertEquals(emptyList(), repository.findAll())
    }

    @Test
    fun `ids are not reused after the newest todo is deleted`() {
        repository.saveNew("a")
        repository.delete(repository.saveNew("b").id)

        assertEquals(TodoId(3), repository.nextId())
    }
}
