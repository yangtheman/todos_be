defmodule TodosClean.Adapters.InMemoryTodoRepository do
  @moduledoc """
  Implements the TodoRepository port with an Agent holding a map of todos and
  the next id. The id counter only grows, so ids are never reused.
  """

  use Agent

  @behaviour TodosClean.UseCases.TodoRepository

  def start_link(_opts),
    do: Agent.start_link(fn -> %{next_id: 1, todos: %{}} end, name: __MODULE__)

  @impl true
  def insert(todo) do
    Agent.get_and_update(__MODULE__, fn s ->
      todo = %{todo | id: s.next_id}
      {{:ok, todo}, %{s | next_id: s.next_id + 1, todos: Map.put(s.todos, todo.id, todo)}}
    end)
  end

  @impl true
  def list, do: Agent.get(__MODULE__, &Map.values(&1.todos))

  @impl true
  def get(id) do
    case Agent.get(__MODULE__, &Map.fetch(&1.todos, id)) do
      {:ok, todo} -> {:ok, todo}
      :error -> {:error, :not_found}
    end
  end

  @impl true
  def save(todo), do: Agent.update(__MODULE__, &put_in(&1.todos[todo.id], todo))

  @impl true
  def delete(id) do
    Agent.get_and_update(__MODULE__, fn s ->
      case Map.pop(s.todos, id) do
        {nil, _} -> {{:error, :not_found}, s}
        {_todo, todos} -> {:ok, %{s | todos: todos}}
      end
    end)
  end
end
