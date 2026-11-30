defmodule TodosDdd.Todo.Infrastructure.SqliteTodoRepository do
  @moduledoc """
  TodoRepository on a SQLite file through `Exqlite.Sqlite3`.

  A SQLite connection is a single handle that must not be used by two processes
  at once, so this GenServer owns it and every callback is a `GenServer.call`.

  The `todos` table is the one in API.md. Because the domain asks for an id
  (`next_id/0`) before the aggregate exists, ids come from a one-row
  `todo_id_sequence` table instead of the row insert; the counter only grows,
  so ids are never reused, even across restarts. `save/1` is an upsert.

  Rows are mapped to the aggregate with `Todo.reconstitute/6`, which records
  no events: loading a stored todo is not a creation.

  SQL errors raise inside the GenServer. The supervisor restarts it with a fresh
  connection, and the calling request fails with a 500.
  """

  use GenServer

  @behaviour TodosDdd.Todo.Domain.TodoRepository

  alias Exqlite.Sqlite3
  alias TodosDdd.Todo.Domain.{Description, Title, Todo, TodoId}

  @schema """
  CREATE TABLE IF NOT EXISTS todos (
    id          INTEGER PRIMARY KEY AUTOINCREMENT,
    title       TEXT    NOT NULL,
    description TEXT    NOT NULL DEFAULT '',
    completed   INTEGER NOT NULL DEFAULT 0,
    created_at  TEXT    NOT NULL,
    updated_at  TEXT    NOT NULL
  );
  CREATE TABLE IF NOT EXISTS todo_id_sequence (
    name  TEXT    PRIMARY KEY,
    value INTEGER NOT NULL
  );
  """

  @columns "id, title, description, completed, created_at, updated_at"

  def start_link(opts), do: GenServer.start_link(__MODULE__, opts, name: __MODULE__)

  @impl TodosDdd.Todo.Domain.TodoRepository
  def next_id, do: GenServer.call(__MODULE__, :next_id)

  @impl TodosDdd.Todo.Domain.TodoRepository
  def find_by_id(%TodoId{} = id), do: GenServer.call(__MODULE__, {:find_by_id, id})

  @impl TodosDdd.Todo.Domain.TodoRepository
  def find_all, do: GenServer.call(__MODULE__, :find_all)

  @impl TodosDdd.Todo.Domain.TodoRepository
  def save(%Todo{} = todo), do: GenServer.call(__MODULE__, {:save, todo})

  @impl TodosDdd.Todo.Domain.TodoRepository
  def delete(%TodoId{} = id), do: GenServer.call(__MODULE__, {:delete, id})

  @impl GenServer
  def init(opts) do
    {:ok, conn} = Sqlite3.open(Keyword.fetch!(opts, :path))
    :ok = Sqlite3.execute(conn, @schema)
    {:ok, conn}
  end

  @impl GenServer
  def handle_call(:next_id, _from, conn) do
    [[id]] =
      query!(
        conn,
        """
        INSERT INTO todo_id_sequence (name, value) VALUES ('todos', 1)
        ON CONFLICT (name) DO UPDATE SET value = value + 1
        RETURNING value
        """,
        []
      )

    {:reply, %TodoId{value: id}, conn}
  end

  def handle_call({:find_by_id, %TodoId{value: id}}, _from, conn) do
    reply =
      case query!(conn, "SELECT #{@columns} FROM todos WHERE id = ?1", [id]) do
        [row] -> {:ok, to_aggregate(row)}
        [] -> {:error, :not_found}
      end

    {:reply, reply, conn}
  end

  def handle_call(:find_all, _from, conn) do
    rows = query!(conn, "SELECT #{@columns} FROM todos ORDER BY id", [])
    {:reply, Enum.map(rows, &to_aggregate/1), conn}
  end

  def handle_call({:save, todo}, _from, conn) do
    query!(
      conn,
      """
      INSERT INTO todos (#{@columns}) VALUES (?1, ?2, ?3, ?4, ?5, ?6)
      ON CONFLICT (id) DO UPDATE SET
        title = excluded.title,
        description = excluded.description,
        completed = excluded.completed,
        updated_at = excluded.updated_at
      """,
      to_row(todo)
    )

    {:reply, :ok, conn}
  end

  def handle_call({:delete, %TodoId{value: id}}, _from, conn) do
    query!(conn, "DELETE FROM todos WHERE id = ?1", [id])
    {:reply, :ok, conn}
  end

  # Prepares, binds, reads every row, and releases the statement. Raises on any SQLite error.
  defp query!(conn, sql, args) do
    {:ok, stmt} = Sqlite3.prepare(conn, sql)

    try do
      :ok = Sqlite3.bind(stmt, args)
      {:ok, rows} = Sqlite3.fetch_all(conn, stmt)
      rows
    after
      Sqlite3.release(conn, stmt)
    end
  end

  defp to_row(%Todo{} = t) do
    [
      t.id.value,
      t.title.value,
      t.description.value,
      if(t.completed, do: 1, else: 0),
      DateTime.to_iso8601(t.created_at),
      DateTime.to_iso8601(t.updated_at)
    ]
  end

  defp to_aggregate([id, title, description, completed, created_at, updated_at]) do
    Todo.reconstitute(
      %TodoId{value: id},
      %Title{value: title},
      %Description{value: description},
      completed == 1,
      parse_time(created_at),
      parse_time(updated_at)
    )
  end

  defp parse_time(text) do
    {:ok, time, 0} = DateTime.from_iso8601(text)
    time
  end
end
