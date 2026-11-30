using System.Globalization;
using Microsoft.Data.Sqlite;
using Todos.Application;
using Todos.Domain;

namespace Todos.Infrastructure;

// Adapter implementing the ITodoRepository port with a SQLite file.
// Each call opens a pooled connection, because a SqliteConnection must not be
// shared between threads and the repository is a singleton.
public sealed class SqliteTodoRepository : ITodoRepository
{
    // The todos table is the schema from API.md. NextId runs before the row is
    // inserted, so ids come from todo_sequence, a one-row counter that only grows.
    // It starts from the highest id already used, so an existing file keeps its ids.
    // Separate statements, because sqlite_sequence only exists once the todos
    // table has been created.
    private static readonly string[] Schema =
    [
        """
        CREATE TABLE IF NOT EXISTS todos (
          id          INTEGER PRIMARY KEY AUTOINCREMENT,
          title       TEXT    NOT NULL,
          description TEXT    NOT NULL DEFAULT '',
          completed   INTEGER NOT NULL DEFAULT 0,
          created_at  TEXT    NOT NULL,
          updated_at  TEXT    NOT NULL
        )
        """,
        """
        CREATE TABLE IF NOT EXISTS todo_sequence (
          name  TEXT    PRIMARY KEY,
          value INTEGER NOT NULL
        )
        """,
        """
        INSERT OR IGNORE INTO todo_sequence (name, value) VALUES (
          'todos',
          max(
            coalesce((SELECT seq FROM sqlite_sequence WHERE name = 'todos'), 0),
            coalesce((SELECT max(id) FROM todos), 0)
          )
        )
        """,
    ];

    private const string Columns = "id, title, description, completed, created_at, updated_at";

    private readonly string _connectionString;

    public SqliteTodoRepository(string path)
    {
        _connectionString = new SqliteConnectionStringBuilder
        {
            DataSource = path,
            Mode = SqliteOpenMode.ReadWriteCreate,
        }.ToString();

        using var connection = Open();
        foreach (var statement in Schema)
        {
            using var command = connection.CreateCommand();
            command.CommandText = statement;
            command.ExecuteNonQuery();
        }
    }

    public long NextId()
    {
        using var connection = Open();
        using var command = connection.CreateCommand();
        // One statement, so two concurrent callers can't get the same value.
        command.CommandText = "UPDATE todo_sequence SET value = value + 1 WHERE name = 'todos' RETURNING value";
        return Convert.ToInt64(command.ExecuteScalar(), CultureInfo.InvariantCulture);
    }

    public Todo? FindById(long id)
    {
        using var connection = Open();
        using var command = connection.CreateCommand();
        command.CommandText = $"SELECT {Columns} FROM todos WHERE id = $id";
        command.Parameters.AddWithValue("$id", id);
        using var reader = command.ExecuteReader();
        return reader.Read() ? ToEntity(reader) : null;
    }

    public IReadOnlyList<Todo> FindAll()
    {
        using var connection = Open();
        using var command = connection.CreateCommand();
        command.CommandText = $"SELECT {Columns} FROM todos ORDER BY id";
        using var reader = command.ExecuteReader();
        var todos = new List<Todo>();
        while (reader.Read())
        {
            todos.Add(ToEntity(reader));
        }
        return todos;
    }

    // Insert or overwrite, so Save works for both new and updated todos.
    public void Save(Todo todo)
    {
        using var connection = Open();
        using var command = connection.CreateCommand();
        command.CommandText = $"""
            INSERT INTO todos ({Columns})
            VALUES ($id, $title, $description, $completed, $created_at, $updated_at)
            ON CONFLICT (id) DO UPDATE SET
              title       = excluded.title,
              description = excluded.description,
              completed   = excluded.completed,
              updated_at  = excluded.updated_at
            """;
        command.Parameters.AddWithValue("$id", todo.Id);
        command.Parameters.AddWithValue("$title", todo.Title);
        command.Parameters.AddWithValue("$description", todo.Description);
        command.Parameters.AddWithValue("$completed", todo.Completed ? 1 : 0);
        command.Parameters.AddWithValue("$created_at", StoredTimestamp.Format(todo.CreatedAt));
        command.Parameters.AddWithValue("$updated_at", StoredTimestamp.Format(todo.UpdatedAt));
        command.ExecuteNonQuery();
    }

    public bool Delete(long id)
    {
        using var connection = Open();
        using var command = connection.CreateCommand();
        command.CommandText = "DELETE FROM todos WHERE id = $id";
        command.Parameters.AddWithValue("$id", id);
        return command.ExecuteNonQuery() > 0;
    }

    private SqliteConnection Open()
    {
        var connection = new SqliteConnection(_connectionString);
        connection.Open();
        return connection;
    }

    // Row -> entity. Column order matches Columns.
    private static Todo ToEntity(SqliteDataReader reader) =>
        new(reader.GetInt64(0), reader.GetString(1), reader.GetString(2), StoredTimestamp.Parse(reader.GetString(4)))
        {
            Completed = reader.GetInt64(3) != 0,
            UpdatedAt = StoredTimestamp.Parse(reader.GetString(5)),
        };
}
