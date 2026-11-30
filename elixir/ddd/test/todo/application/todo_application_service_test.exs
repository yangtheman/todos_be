defmodule TodosDdd.Todo.Application.TodoApplicationServiceTest do
  use ExUnit.Case, async: true

  alias TodosDdd.Todo.Application.TodoApplicationService, as: Service
  alias TodosDdd.Todo.Domain.Events.{TodoCompleted, TodoCreated}
  alias TodosDdd.Todo.Domain.{Todo, TodoId}

  # Test doubles backed by the test process's dictionary.
  defmodule FakeRepo do
    @behaviour TodosDdd.Todo.Domain.TodoRepository

    @impl true
    def next_id, do: %TodoId{value: map_size(todos()) + 1}

    @impl true
    def find_by_id(id) do
      case Map.fetch(todos(), id) do
        {:ok, todo} -> {:ok, todo}
        :error -> {:error, :not_found}
      end
    end

    @impl true
    def find_all, do: Map.values(todos())

    @impl true
    def save(todo) do
      Process.put(:todos, Map.put(todos(), todo.id, todo))
      :ok
    end

    @impl true
    def delete(id) do
      Process.put(:todos, Map.delete(todos(), id))
      :ok
    end

    defp todos, do: Process.get(:todos, %{})
  end

  defmodule FakePublisher do
    @behaviour TodosDdd.Todo.Application.EventPublisher

    @impl true
    def publish(events) do
      Process.put(:published, Process.get(:published, []) ++ events)
      :ok
    end
  end

  @deps %{repo: FakeRepo, publisher: FakePublisher}

  test "PATCH completed: true becomes Todo.complete and publishes TodoCompleted after save" do
    {:ok, %Todo{id: %TodoId{value: 1}}} = Service.create(@deps, "Buy milk", "")

    assert {:ok, %Todo{completed: true, events: []}} =
             Service.update(@deps, 1, %{completed: true})

    assert {:ok, %Todo{completed: true}} = FakeRepo.find_by_id(%TodoId{value: 1})
    assert [%TodoCreated{}, %TodoCompleted{}] = Process.get(:published)
  end

  test "invalid input saves nothing and publishes nothing" do
    assert {:error, {:invalid, _}} = Service.create(@deps, "   ", "")
    assert FakeRepo.find_all() == []
    assert Process.get(:published) == nil
  end

  test "unknown id returns :not_found" do
    assert {:error, :not_found} = Service.update(@deps, 99, %{completed: true})
  end
end
