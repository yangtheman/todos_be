package todos.todo.infrastructure.persistence

import java.nio.file.Files
import java.nio.file.Path
import kotlin.io.path.deleteIfExists
import kotlin.test.AfterTest
import kotlin.test.Test
import kotlin.test.assertEquals
import todos.todo.domain.TodoId

class SqliteTodoRepositoryTest : TodoRepositoryContract() {
    private val dir: Path = Files.createTempDirectory("todos-sqlite-test")
    private val path = dir.resolve("todos.db").toString()

    override fun openEmpty() = SqliteTodoRepository(path)

    @AfterTest
    fun deleteFile() {
        Files.list(dir).use { files -> files.forEach { it.deleteIfExists() } }
        dir.deleteIfExists()
    }

    @Test
    fun `data and the id sequence survive reopening the file`() {
        SqliteTodoRepository(path).use { first ->
            first.saveNew("a")
            first.delete(first.saveNew("b").id)
        }

        SqliteTodoRepository(path).use { second ->
            assertEquals(listOf("a"), second.findAll().map { it.title.value })
            assertEquals(TodoId(3), second.nextId())
        }
    }
}
