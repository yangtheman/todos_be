defmodule TodosClean.Adapters.SqliteTodoRepository do
  @moduledoc """
  Implements the TodoRepository port on a SQLite file through `Exqlite.Sqlite3`.

  A SQLite connection is a single handle that must not be used by two processes
  at once, so this GenServer owns it and every callback is a `GenServer.call`.
  The schema is the one in API.md; `AUTOINCREMENT` keeps ids from being reused,
  even after the highest row is deleted and the server restarts.

  SQL errors raise inside the GenServer. The supervisor restarts it with a fresh
  connection, and the calling request fails with a 500.
  """

  use GenServer

  @behaviour TodosClean.UseCases.TodoRepository

  alias Exqlite.Sqlite3
  alias TodosClean.Entities.Todo

  @schema """
  CREATE TABLE IF NOT EXISTS todos (
    id          INTEGER PRIMARY KEY AUTOINCREMENT,
    title       TEXT    NOT NULL,
    description TEXT    NOT NULL DEFAULT '',
    completed   INTEGER NOT NULL DEFAULT 0,
    created_at  TEXT    NOT NULL,
    updated_at  TEXT    NOT NULL
  )
  """

  @columns "id, title, description, completed, created_at, updated_at"

  def start_link(opts), do: GenServer.start_link(__MODULE__, opts, name: __MODULE__)

  @impl TodosClean.UseCases.TodoRepository
  def insert(todo), do: GenServer.call(__MODULE__, {:insert, todo})

  @impl TodosClean.UseCases.TodoRepository
  def list, do: GenServer.call(__MODULE__, :list)

  @impl TodosClean.UseCases.TodoRepository
  def get(id), do: GenServer.call(__MODULE__, {:get, id})

  @impl TodosClean.UseCases.TodoRepository
  def save(todo), do: GenServer.call(__MODULE__, {:save, todo})

  @impl TodosClean.UseCases.TodoRepository
  def delete(id), do: GenServer.call(__MODULE__, {:delete, id})

  @impl GenServer
  def init(opts) do
    {:ok, conn} = Sqlite3.open(Keyword.fetch!(opts, :path))
    :ok = Sqlite3.execute(conn, @schema)
    {:ok, conn}
  end

  @impl GenServer
  def handle_call({:insert, todo}, _from, conn) do
    query!(
      conn,
      "INSERT INTO todos (title, description, completed, created_at, updated_at) VALUES (?1, ?2, ?3, ?4, ?5)",
      [todo.title, todo.description, bool_to_int(todo.completed)] ++ timestamps(todo)
    )

    {:ok, id} = Sqlite3.last_insert_rowid(conn)
    {:reply, {:ok, %{todo | id: id}}, conn}
  end

  def handle_call(:list, _from, conn) do
    rows = query!(conn, "SELECT #{@columns} FROM todos ORDER BY id", [])
    {:reply, Enum.map(rows, &to_entity/1), conn}
  end

  def handle_call({:get, id}, _from, conn) do
    reply =
      case query!(conn, "SELECT #{@columns} FROM todos WHERE id = ?1", [id]) do
        [row] -> {:ok, to_entity(row)}
        [] -> {:error, :not_found}
      end

    {:reply, reply, conn}
  end

  def handle_call({:save, todo}, _from, conn) do
    query!(
      conn,
      "UPDATE todos SET title = ?2, description = ?3, completed = ?4, created_at = ?5, updated_at = ?6 WHERE id = ?1",
      [todo.id, todo.title, todo.description, bool_to_int(todo.completed)] ++ timestamps(todo)
    )

    {:reply, :ok, conn}
  end

  def handle_call({:delete, id}, _from, conn) do
    query!(conn, "DELETE FROM todos WHERE id = ?1", [id])
    {:ok, changed} = Sqlite3.changes(conn)
    {:reply, if(changed == 1, do: :ok, else: {:error, :not_found}), conn}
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

  defp to_entity([id, title, description, completed, created_at, updated_at]) do
    %Todo{
      id: id,
      title: title,
      description: description,
      completed: completed == 1,
      created_at: parse_time(created_at),
      updated_at: parse_time(updated_at)
    }
  end

  defp timestamps(todo),
    do: [DateTime.to_iso8601(todo.created_at), DateTime.to_iso8601(todo.updated_at)]

  defp parse_time(text) do
    {:ok, time, 0} = DateTime.from_iso8601(text)
    time
  end

  defp bool_to_int(true), do: 1
  defp bool_to_int(false), do: 0
end
