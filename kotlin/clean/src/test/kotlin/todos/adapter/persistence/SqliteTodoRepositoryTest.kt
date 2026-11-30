package todos.adapter.persistence

import java.nio.file.Files
import java.nio.file.Path
import kotlin.io.path.deleteIfExists
import kotlin.test.AfterTest
import kotlin.test.Test
import kotlin.test.assertEquals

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
    fun `data and the id counter survive reopening the file`() {
        SqliteTodoRepository(path).use { first ->
            first.add(todo("a"))
            first.delete(first.add(todo("b")).id)
        }

        SqliteTodoRepository(path).use { second ->
            assertEquals(listOf("a"), second.findAll().map { it.title })
            assertEquals(3, second.add(todo("c")).id)
        }
    }
}
