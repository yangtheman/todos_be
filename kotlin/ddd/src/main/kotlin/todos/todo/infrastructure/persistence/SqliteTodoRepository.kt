package todos.todo.infrastructure.persistence

import java.sql.Connection
import java.sql.DriverManager
import java.sql.ResultSet
import java.time.Instant
import todos.todo.domain.Description
import todos.todo.domain.Title
import todos.todo.domain.Todo
import todos.todo.domain.TodoId
import todos.todo.domain.TodoRepository

/**
 * Stores Todo aggregates in one SQLite file with plain JDBC. A row holds the aggregate's
 * state: value objects are unwrapped to text, `completed` is 0/1, timestamps are RFC 3339
 * text. Loading rebuilds the aggregate with `Todo.reconstitute`.
 *
 * The domain asks for an id (`nextId`) before the first save, so ids come from a
 * separate `todo_ids` table: inserting a row there allocates the next AUTOINCREMENT
 * value, which SQLite never hands out again, even after the row is deleted.
 *
 * One connection is shared and guarded by a lock: Netty serves requests on several
 * threads, and a JDBC Connection is not safe to use from two threads at once.
 */
class SqliteTodoRepository(path: String) : TodoRepository, AutoCloseable {
    private val lock = Any()
    private val connection: Connection = DriverManager.getConnection("jdbc:sqlite:$path")

    init {
        connection.createStatement().use {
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
            it.executeUpdate("CREATE TABLE IF NOT EXISTS todo_ids (id INTEGER PRIMARY KEY AUTOINCREMENT)")
        }
    }

    override fun nextId(): TodoId = synchronized(lock) {
        val id = connection.prepareStatement("INSERT INTO todo_ids DEFAULT VALUES RETURNING id").use { stmt ->
            stmt.executeQuery().use { rows ->
                rows.next()
                rows.getLong(1)
            }
        }
        // The row has done its job; the sequence remembers the value.
        connection.prepareStatement("DELETE FROM todo_ids WHERE id = ?").use {
            it.setLong(1, id)
            it.executeUpdate()
        }
        TodoId(id)
    }

    override fun findById(id: TodoId): Todo? = synchronized(lock) {
        connection.prepareStatement("SELECT $COLUMNS FROM todos WHERE id = ?").use { stmt ->
            stmt.setLong(1, id.value)
            stmt.executeQuery().use { rows -> if (rows.next()) rows.toAggregate() else null }
        }
    }

    override fun findAll(): List<Todo> = synchronized(lock) {
        connection.prepareStatement("SELECT $COLUMNS FROM todos ORDER BY id").use { stmt ->
            stmt.executeQuery().use { rows ->
                buildList { while (rows.next()) add(rows.toAggregate()) }
            }
        }
    }

    /** Inserts a new aggregate or overwrites the stored one (upsert on id). */
    override fun save(todo: Todo) {
        synchronized(lock) {
            val sql = "INSERT INTO todos (id, title, description, completed, created_at, updated_at) " +
                "VALUES (?, ?, ?, ?, ?, ?) " +
                "ON CONFLICT(id) DO UPDATE SET title = excluded.title, description = excluded.description, " +
                "completed = excluded.completed, updated_at = excluded.updated_at"
            connection.prepareStatement(sql).use { stmt ->
                stmt.setLong(1, todo.id.value)
                stmt.setString(2, todo.title.value)
                stmt.setString(3, todo.description.value)
                stmt.setInt(4, if (todo.completed) 1 else 0)
                stmt.setString(5, todo.createdAt.toString())
                stmt.setString(6, todo.updatedAt.toString())
                stmt.executeUpdate()
            }
        }
    }

    override fun delete(id: TodoId) {
        synchronized(lock) {
            connection.prepareStatement("DELETE FROM todos WHERE id = ?").use {
                it.setLong(1, id.value)
                it.executeUpdate()
            }
        }
    }

    override fun close() = synchronized(lock) { connection.close() }

    private fun ResultSet.toAggregate(): Todo = Todo.reconstitute(
        id = TodoId(getLong("id")),
        title = Title.of(getString("title")),
        description = Description.of(getString("description")),
        completed = getInt("completed") != 0,
        createdAt = Instant.parse(getString("created_at")),
        updatedAt = Instant.parse(getString("updated_at")),
    )

    private companion object {
        const val COLUMNS = "id, title, description, completed, created_at, updated_at"
    }
}
