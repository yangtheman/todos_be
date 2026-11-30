package todos.adapter.persistence

import java.time.Instant
import kotlin.test.AfterTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue
import todos.entity.Todo
import todos.usecase.TodoRepository

/**
 * Behavior every TodoRepository adapter must share. Each adapter test extends this and
 * supplies an empty store; JUnit runs the inherited tests once per subclass.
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

    protected fun todo(title: String) = Todo.create(title, "desc $title", created)

    @Test
    fun `add assigns ids from 1 and round-trips every field`() {
        val stored = repository.add(todo("Buy milk"))

        assertEquals(1, stored.id)
        assertEquals(stored, repository.findById(1))
    }

    @Test
    fun `findAll returns todos sorted by id`() {
        repeat(3) { repository.add(todo("t$it")) }

        assertEquals(listOf(1L, 2L, 3L), repository.findAll().map { it.id })
    }

    @Test
    fun `update replaces the stored todo`() {
        val stored = repository.add(todo("Buy milk"))
        val changed = stored.withTitle("Buy oat milk").copy(completed = true, updatedAt = created.plusSeconds(60))

        repository.update(changed)

        assertEquals(changed, repository.findById(stored.id))
    }

    @Test
    fun `delete reports whether a todo was removed`() {
        val stored = repository.add(todo("Buy milk"))

        assertTrue(repository.delete(stored.id))
        assertNull(repository.findById(stored.id))
        assertFalse(repository.delete(stored.id))
        assertEquals(emptyList(), repository.findAll())
    }

    @Test
    fun `ids are not reused after the newest todo is deleted`() {
        repository.add(todo("a"))
        val second = repository.add(todo("b"))
        repository.delete(second.id)

        assertEquals(3, repository.add(todo("c")).id)
    }
}
