defmodule TodosClean.Adapters.SqliteTodoRepositoryTest do
  # Not async: the repository registers under a fixed name.
  use ExUnit.Case, async: false

  alias TodosClean.Adapters.SqliteTodoRepository, as: Repo
  alias TodosClean.Entities.Todo

  @now ~U[2026-11-26 10:00:00Z]

  setup do
    path =
      Path.join(System.tmp_dir!(), "todos_clean_test_#{System.unique_integer([:positive])}.db")

    on_exit(fn -> Enum.each(["", "-wal", "-shm", "-journal"], &File.rm(path <> &1)) end)
    start_supervised!({Repo, path: path})
    %{path: path}
  end

  defp new_todo(title) do
    {:ok, todo} = Todo.new(title, "desc", @now)
    todo
  end

  test "insert assigns increasing ids and get maps the row back to the entity" do
    assert {:ok, %Todo{id: 1} = first} = Repo.insert(new_todo("one"))
    assert {:ok, %Todo{id: 2}} = Repo.insert(new_todo("two"))
    assert {:ok, ^first} = Repo.get(1)
    assert {:error, :not_found} = Repo.get(99)
  end

  test "list returns todos in id order" do
    for t <- ~w(a b c), do: Repo.insert(new_todo(t))
    assert [1, 2, 3] == Enum.map(Repo.list(), & &1.id)
  end

  test "save updates the stored row" do
    {:ok, todo} = Repo.insert(new_todo("one"))
    {:ok, todo} = Todo.update(todo, %{completed: true, title: "renamed"}, DateTime.add(@now, 60))
    assert :ok = Repo.save(todo)
    assert {:ok, ^todo} = Repo.get(todo.id)
  end

  test "delete removes the row and reports a missing id" do
    {:ok, todo} = Repo.insert(new_todo("one"))
    assert :ok = Repo.delete(todo.id)
    assert {:error, :not_found} = Repo.delete(todo.id)
    assert {:error, :not_found} = Repo.get(todo.id)
  end

  test "ids are not reused after deleting the newest todo and reopening the file", %{path: path} do
    {:ok, _} = Repo.insert(new_todo("one"))
    {:ok, %Todo{id: 2}} = Repo.insert(new_todo("two"))
    :ok = Repo.delete(2)

    stop_supervised!(Repo)
    start_supervised!({Repo, path: path})

    assert [%Todo{id: 1}] = Repo.list()
    assert {:ok, %Todo{id: 3}} = Repo.insert(new_todo("three"))
  end
end
