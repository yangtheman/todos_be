defmodule TodosClean.UseCases.TodoRepository do
  @moduledoc """
  Port owned by the use cases. Adapters implement it; use cases receive the
  implementing module as an argument and never name a concrete store.
  """

  alias TodosClean.Entities.Todo

  @doc "Stores a new todo under the next unused id and returns it with that id."
  @callback insert(Todo.t()) :: {:ok, Todo.t()}
  @callback list() :: [Todo.t()]
  @callback get(pos_integer()) :: {:ok, Todo.t()} | {:error, :not_found}
  @callback save(Todo.t()) :: :ok
  @callback delete(pos_integer()) :: :ok | {:error, :not_found}
end
