defmodule TodosDdd.Todo.Infrastructure.InMemoryTodoRepository do
  @moduledoc """
  TodoRepository backed by an Agent. The id counter only grows, so ids are
  never reused.
  """

  use Agent

  @behaviour TodosDdd.Todo.Domain.TodoRepository

  alias TodosDdd.Todo.Domain.TodoId

  def start_link(_opts),
    do: Agent.start_link(fn -> %{next_id: 1, todos: %{}} end, name: __MODULE__)

  @impl true
  def next_id do
    id = Agent.get_and_update(__MODULE__, fn s -> {s.next_id, %{s | next_id: s.next_id + 1}} end)
    %TodoId{value: id}
  end

  @impl true
  def find_by_id(%TodoId{} = id) do
    case Agent.get(__MODULE__, &Map.fetch(&1.todos, id)) do
      {:ok, todo} -> {:ok, todo}
      :error -> {:error, :not_found}
    end
  end

  @impl true
  def find_all, do: Agent.get(__MODULE__, &Map.values(&1.todos))

  @impl true
  def save(todo), do: Agent.update(__MODULE__, &put_in(&1.todos[todo.id], todo))

  @impl true
  def delete(%TodoId{} = id),
    do: Agent.update(__MODULE__, &%{&1 | todos: Map.delete(&1.todos, id)})
end
