defmodule TodosClean.Adapters.RedisTodoRepositoryTest do
  # Not async: the repository registers under a fixed name.
  use ExUnit.Case, async: false

  # Excluded by test_helper.exs when Redis is not reachable.
  @moduletag :redis

  alias TodosClean.Adapters.RedisTodoRepository, as: Repo
  alias TodosClean.Entities.Todo

  @now ~U[2026-11-26 10:00:00Z]
  @url System.get_env("REDIS_URL", "redis://localhost:6380")

  setup do
    prefix = "todos:elixir:clean:test:#{System.unique_integer([:positive])}:"
    start_supervised!({Repo, url: @url, prefix: prefix})

    on_exit(fn ->
      {:ok, conn} = Redix.start_link(@url)
      keys = Redix.command!(conn, ["KEYS", prefix <> "*"])
      if keys != [], do: Redix.command!(conn, ["DEL" | keys])
      Redix.stop(conn)
    end)

    %{prefix: prefix}
  end

  defp new_todo(title) do
    {:ok, todo} = Todo.new(title, "desc", @now)
    todo
  end

  test "insert, get, list, save, delete round-trip through Redis" do
    assert {:ok, %Todo{id: 1} = first} = Repo.insert(new_todo("one"))
    assert {:ok, %Todo{id: 2}} = Repo.insert(new_todo("two"))
    assert {:ok, ^first} = Repo.get(1)
    assert [1, 2] == Enum.map(Repo.list(), & &1.id)

    {:ok, done} = Todo.update(first, %{completed: true}, DateTime.add(@now, 60))
    assert :ok = Repo.save(done)
    assert {:ok, ^done} = Repo.get(1)

    assert :ok = Repo.delete(1)
    assert {:error, :not_found} = Repo.delete(1)
    assert {:error, :not_found} = Repo.get(1)
    assert [2] == Enum.map(Repo.list(), & &1.id)
  end

  test "ids are not reused after deleting the newest todo" do
    {:ok, %Todo{id: 1}} = Repo.insert(new_todo("one"))
    :ok = Repo.delete(1)
    assert {:ok, %Todo{id: 2}} = Repo.insert(new_todo("two"))
  end
end
