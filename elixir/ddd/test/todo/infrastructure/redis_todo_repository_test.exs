defmodule TodosDdd.Todo.Infrastructure.RedisTodoRepositoryTest do
  # Not async: the repository registers under a fixed name.
  use ExUnit.Case, async: false

  # Excluded by test_helper.exs when Redis is not reachable.
  @moduletag :redis

  alias TodosDdd.Todo.Domain.{Description, Title, Todo, TodoId}
  alias TodosDdd.Todo.Infrastructure.RedisTodoRepository, as: Repo

  @now ~U[2026-11-26 10:00:00Z]
  @url System.get_env("REDIS_URL", "redis://localhost:6380")

  setup do
    prefix = "todos:elixir:ddd:test:#{System.unique_integer([:positive])}:"
    start_supervised!({Repo, url: @url, prefix: prefix})

    on_exit(fn ->
      {:ok, conn} = Redix.start_link(@url)
      keys = Redix.command!(conn, ["KEYS", prefix <> "*"])
      if keys != [], do: Redix.command!(conn, ["DEL" | keys])
      Redix.stop(conn)
    end)

    :ok
  end

  defp new_todo(title) do
    {:ok, title} = Title.new(title)
    {:ok, description} = Description.new("desc")
    {:ok, todo} = Todo.create(Repo.next_id(), title, description, @now)
    {_events, todo} = Todo.pull_events(todo)
    todo
  end

  test "save, find_by_id, find_all, delete round-trip through Redis" do
    one = new_todo("one")
    two = new_todo("two")
    :ok = Repo.save(one)
    :ok = Repo.save(two)
    assert {:ok, ^one} = Repo.find_by_id(one.id)
    assert [1, 2] == Enum.map(Repo.find_all(), & &1.id.value)

    {:ok, done} = Todo.complete(one, DateTime.add(@now, 60))
    {_events, done} = Todo.pull_events(done)
    :ok = Repo.save(done)
    assert {:ok, ^done} = Repo.find_by_id(one.id)

    :ok = Repo.delete(one.id)
    assert {:error, :not_found} = Repo.find_by_id(one.id)
    assert [2] == Enum.map(Repo.find_all(), & &1.id.value)
  end

  test "next_id keeps growing after a delete" do
    one = new_todo("one")
    :ok = Repo.save(one)
    :ok = Repo.delete(one.id)
    assert %TodoId{value: 2} = Repo.next_id()
  end
end
