defmodule TodosClean.UseCases.UpdateTodoTest do
  use ExUnit.Case, async: true

  alias TodosClean.Entities.Todo
  alias TodosClean.UseCases.UpdateTodo

  # Test double for the TodoRepository port, backed by the test process's dictionary.
  defmodule FakeRepo do
    @behaviour TodosClean.UseCases.TodoRepository

    @impl true
    def insert(todo) do
      todo = %{todo | id: map_size(todos()) + 1}
      save(todo)
      {:ok, todo}
    end

    @impl true
    def list, do: Map.values(todos())
    @impl true
    def get(id) do
      case Map.fetch(todos(), id) do
        {:ok, todo} -> {:ok, todo}
        :error -> {:error, :not_found}
      end
    end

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

  setup do
    {:ok, todo} = Todo.new("Buy milk", "", ~U[2026-11-26 10:00:00Z])
    {:ok, %Todo{id: 1}} = FakeRepo.insert(todo)
    :ok
  end

  test "marks a todo completed and saves it" do
    assert {:ok, %Todo{completed: true}} =
             UpdateTodo.execute(FakeRepo, %UpdateTodo.Input{id: 1, changes: %{completed: true}})

    assert {:ok, %Todo{completed: true}} = FakeRepo.get(1)
  end

  test "returns :not_found for an unknown id" do
    assert {:error, :not_found} =
             UpdateTodo.execute(FakeRepo, %UpdateTodo.Input{id: 99, changes: %{completed: true}})
  end

  test "returns a validation error and does not save" do
    assert {:error, _} =
             UpdateTodo.execute(FakeRepo, %UpdateTodo.Input{id: 1, changes: %{title: ""}})

    assert {:ok, %Todo{title: "Buy milk"}} = FakeRepo.get(1)
  end
end
