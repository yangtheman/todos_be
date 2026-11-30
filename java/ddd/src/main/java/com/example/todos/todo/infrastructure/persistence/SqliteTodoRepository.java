package com.example.todos.todo.infrastructure.persistence;

import com.example.todos.todo.domain.Description;
import com.example.todos.todo.domain.Title;
import com.example.todos.todo.domain.Todo;
import com.example.todos.todo.domain.TodoId;
import com.example.todos.todo.domain.TodoRepository;

import java.sql.Connection;
import java.sql.DriverManager;
import java.sql.PreparedStatement;
import java.sql.ResultSet;
import java.sql.SQLException;
import java.sql.Statement;
import java.time.Instant;
import java.util.ArrayList;
import java.util.List;
import java.util.Optional;

/**
 * Stores Todo aggregates as rows in a SQLite file through plain JDBC. One
 * connection is shared and every method is synchronized, because a JDBC
 * Connection is not safe for concurrent use and SQLite allows one writer at a time.
 *
 * The repository hands out ids with nextId() before save(), so ids come from a
 * one-row counter table (todo_sequence) instead of the INSERT. The counter only
 * goes up, so ids are never reused, even after a restart.
 */
public final class SqliteTodoRepository implements TodoRepository, AutoCloseable {

    private static final String SELECT_COLUMNS =
            "SELECT id, title, description, completed, created_at, updated_at FROM todos";

    private final Connection connection;

    public SqliteTodoRepository(String path) {
        try {
            connection = DriverManager.getConnection("jdbc:sqlite:" + path);
            try (Statement st = connection.createStatement()) {
                st.executeUpdate("""
                        CREATE TABLE IF NOT EXISTS todos (
                          id          INTEGER PRIMARY KEY AUTOINCREMENT,
                          title       TEXT    NOT NULL,
                          description TEXT    NOT NULL DEFAULT '',
                          completed   INTEGER NOT NULL DEFAULT 0,
                          created_at  TEXT    NOT NULL,
                          updated_at  TEXT    NOT NULL
                        )""");
                st.executeUpdate("""
                        CREATE TABLE IF NOT EXISTS todo_sequence (
                          name    TEXT    PRIMARY KEY,
                          last_id INTEGER NOT NULL
                        )""");
                st.executeUpdate("INSERT OR IGNORE INTO todo_sequence (name, last_id) VALUES ('todos', 0)");
            }
        } catch (SQLException e) {
            throw new StorageException("cannot open SQLite database at " + path, e);
        }
    }

    @Override
    public synchronized TodoId nextId() {
        try (PreparedStatement ps = connection.prepareStatement(
                "UPDATE todo_sequence SET last_id = last_id + 1 WHERE name = 'todos' RETURNING last_id");
             ResultSet rs = ps.executeQuery()) {
            rs.next();
            return new TodoId(rs.getLong(1));
        } catch (SQLException e) {
            throw new StorageException("nextId failed", e);
        }
    }

    @Override
    public synchronized Optional<Todo> findById(TodoId id) {
        try (PreparedStatement ps = connection.prepareStatement(SELECT_COLUMNS + " WHERE id = ?")) {
            ps.setLong(1, id.value());
            try (ResultSet rs = ps.executeQuery()) {
                return rs.next() ? Optional.of(toAggregate(rs)) : Optional.empty();
            }
        } catch (SQLException e) {
            throw new StorageException("findById failed", e);
        }
    }

    @Override
    public synchronized List<Todo> findAll() {
        try (PreparedStatement ps = connection.prepareStatement(SELECT_COLUMNS + " ORDER BY id");
             ResultSet rs = ps.executeQuery()) {
            List<Todo> todos = new ArrayList<>();
            while (rs.next()) {
                todos.add(toAggregate(rs));
            }
            return todos;
        } catch (SQLException e) {
            throw new StorageException("findAll failed", e);
        }
    }

    @Override
    public synchronized void save(Todo todo) {
        try (PreparedStatement ps = connection.prepareStatement("""
                INSERT INTO todos (id, title, description, completed, created_at, updated_at)
                VALUES (?, ?, ?, ?, ?, ?)
                ON CONFLICT (id) DO UPDATE SET
                  title = excluded.title,
                  description = excluded.description,
                  completed = excluded.completed,
                  updated_at = excluded.updated_at""")) {
            ps.setLong(1, todo.id().value());
            ps.setString(2, todo.title().value());
            ps.setString(3, todo.description().value());
            ps.setInt(4, todo.isCompleted() ? 1 : 0);
            ps.setString(5, todo.createdAt().toString());
            ps.setString(6, todo.updatedAt().toString());
            ps.executeUpdate();
        } catch (SQLException e) {
            throw new StorageException("save failed", e);
        }
    }

    @Override
    public synchronized void delete(TodoId id) {
        try (PreparedStatement ps = connection.prepareStatement("DELETE FROM todos WHERE id = ?")) {
            ps.setLong(1, id.value());
            ps.executeUpdate();
        } catch (SQLException e) {
            throw new StorageException("delete failed", e);
        }
    }

    /** Spring calls this on shutdown because the bean is AutoCloseable. */
    @Override
    public synchronized void close() throws SQLException {
        connection.close();
    }

    // Row -> aggregate. reconstitute() rebuilds state without recording events;
    // the value objects re-check their rules on the way in.
    private static Todo toAggregate(ResultSet rs) throws SQLException {
        return Todo.reconstitute(
                new TodoId(rs.getLong("id")),
                new Title(rs.getString("title")),
                new Description(rs.getString("description")),
                rs.getInt("completed") != 0,
                Instant.parse(rs.getString("created_at")),
                Instant.parse(rs.getString("updated_at")));
    }
}
