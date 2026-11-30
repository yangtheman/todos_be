defmodule TodosDdd.Todo.Infrastructure.SqliteTodoRepositoryTest do
  # Not async: the repository registers under a fixed name.
  use ExUnit.Case, async: false

  alias TodosDdd.Todo.Domain.{Description, Title, Todo, TodoId}
  alias TodosDdd.Todo.Infrastructure.SqliteTodoRepository, as: Repo

  @now ~U[2026-11-26 10:00:00Z]

  setup do
    path = Path.join(System.tmp_dir!(), "todos_ddd_test_#{System.unique_integer([:positive])}.db")
    on_exit(fn -> Enum.each(["", "-wal", "-shm", "-journal"], &File.rm(path <> &1)) end)
    start_supervised!({Repo, path: path})
    %{path: path}
  end

  defp new_todo(title) do
    {:ok, title} = Title.new(title)
    {:ok, description} = Description.new("desc")
    {:ok, todo} = Todo.create(Repo.next_id(), title, description, @now)
    {_events, todo} = Todo.pull_events(todo)
    todo
  end

  test "save then find_by_id maps the row back to the aggregate" do
    todo = new_todo("one")
    assert todo.id == %TodoId{value: 1}
    assert :ok = Repo.save(todo)
    assert {:ok, ^todo} = Repo.find_by_id(todo.id)
    assert {:error, :not_found} = Repo.find_by_id(%TodoId{value: 99})
  end

  test "save updates an existing row and find_all returns id order" do
    for t <- ~w(a b c), do: :ok = Repo.save(new_todo(t))
    {:ok, todo} = Repo.find_by_id(%TodoId{value: 2})
    {:ok, todo} = Todo.complete(todo, DateTime.add(@now, 60))
    {_events, todo} = Todo.pull_events(todo)
    :ok = Repo.save(todo)

    assert [1, 2, 3] == Enum.map(Repo.find_all(), & &1.id.value)
    assert {:ok, ^todo} = Repo.find_by_id(todo.id)
  end

  test "delete removes the row" do
    todo = new_todo("one")
    :ok = Repo.save(todo)
    assert :ok = Repo.delete(todo.id)
    assert {:error, :not_found} = Repo.find_by_id(todo.id)
  end

  test "next_id keeps growing after the newest todo is deleted and the file is reopened",
       %{path: path} do
    :ok = Repo.save(new_todo("one"))
    two = new_todo("two")
    :ok = Repo.save(two)
    :ok = Repo.delete(two.id)

    stop_supervised!(Repo)
    start_supervised!({Repo, path: path})

    assert [%Todo{id: %TodoId{value: 1}}] = Repo.find_all()
    assert %TodoId{value: 3} = Repo.next_id()
  end
end
