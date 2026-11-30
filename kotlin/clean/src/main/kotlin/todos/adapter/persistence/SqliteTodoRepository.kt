package todos.adapter.persistence

import java.sql.Connection
import java.sql.DriverManager
import java.sql.ResultSet
import java.time.Instant
import todos.entity.Todo
import todos.usecase.TodoRepository

/**
 * Implements the use-case port over one SQLite file with plain JDBC. Each row maps to a
 * Todo: `completed` is stored as 0/1 and timestamps as RFC 3339 text.
 *
 * One connection is shared and guarded by a lock: Netty serves requests on several
 * threads, and a JDBC Connection is not safe to use from two threads at once.
 */
class SqliteTodoRepository(path: String) : TodoRepository, AutoCloseable {
    private val lock = Any()
    private val connection: Connection = DriverManager.getConnection("jdbc:sqlite:$path")

    init {
        connection.createStatement().use {
            // AUTOINCREMENT keeps ids from being reused after the highest row is deleted.
            it.executeUpdate(
                """
                CREATE TABLE IF NOT EXISTS todos (
                  id          INTEGER PRIMARY KEY AUTOINCREMENT,
                  title       TEXT    NOT NULL,
                  description TEXT    NOT NULL DEFAULT '',
                  completed   INTEGER NOT NULL DEFAULT 0,
                  created_at  TEXT    NOT NULL,
                  updated_at  TEXT    NOT NULL
                )
                """.trimIndent(),
            )
        }
    }

    override fun findAll(): List<Todo> = synchronized(lock) {
        connection.prepareStatement("SELECT $COLUMNS FROM todos ORDER BY id").use { stmt ->
            stmt.executeQuery().use { rows ->
                buildList { while (rows.next()) add(rows.toTodo()) }
            }
        }
    }

    override fun findById(id: Long): Todo? = synchronized(lock) {
        connection.prepareStatement("SELECT $COLUMNS FROM todos WHERE id = ?").use { stmt ->
            stmt.setLong(1, id)
            stmt.executeQuery().use { rows -> if (rows.next()) rows.toTodo() else null }
        }
    }

    override fun add(todo: Todo): Todo = synchronized(lock) {
        val sql = "INSERT INTO todos (title, description, completed, created_at, updated_at) " +
            "VALUES (?, ?, ?, ?, ?) RETURNING id"
        connection.prepareStatement(sql).use { stmt ->
            stmt.bindFields(todo)
            stmt.executeQuery().use { rows ->
                rows.next()
                todo.copy(id = rows.getLong(1))
            }
        }
    }

    override fun update(todo: Todo) {
        synchronized(lock) {
            val sql = "UPDATE todos SET title = ?, description = ?, completed = ?, created_at = ?, " +
                "updated_at = ? WHERE id = ?"
            connection.prepareStatement(sql).use { stmt ->
                stmt.bindFields(todo)
                stmt.setLong(6, todo.id)
                stmt.executeUpdate()
            }
        }
    }

    override fun delete(id: Long): Boolean = synchronized(lock) {
        connection.prepareStatement("DELETE FROM todos WHERE id = ?").use { stmt ->
            stmt.setLong(1, id)
            stmt.executeUpdate() > 0
        }
    }

    override fun close() = synchronized(lock) { connection.close() }

    /** Binds parameters 1-5 in the column order used by INSERT and UPDATE. */
    private fun java.sql.PreparedStatement.bindFields(todo: Todo) {
        setString(1, todo.title)
        setString(2, todo.description)
        setInt(3, if (todo.completed) 1 else 0)
        setString(4, todo.createdAt.toString())
        setString(5, todo.updatedAt.toString())
    }

    // Builds the entity directly instead of through Todo.create: the row was validated
    // when it was written, and create would reset id, completed and timestamps.
    private fun ResultSet.toTodo() = Todo(
        id = getLong("id"),
        title = getString("title"),
        description = getString("description"),
        completed = getInt("completed") != 0,
        createdAt = Instant.parse(getString("created_at")),
        updatedAt = Instant.parse(getString("updated_at")),
    )

    private companion object {
        const val COLUMNS = "id, title, description, completed, created_at, updated_at"
    }
}
