defmodule TodosDdd.Todo.Domain.TodoRepository do
  @moduledoc """
  Repository for whole Todo aggregates. Defined in the domain; implemented in
  infrastructure. The application service receives the implementing module.
  """

  alias TodosDdd.Todo.Domain.{Todo, TodoId}

  @callback next_id() :: TodoId.t()
  @callback find_by_id(TodoId.t()) :: {:ok, Todo.t()} | {:error, :not_found}
  @callback find_all() :: [Todo.t()]
  @callback save(Todo.t()) :: :ok
  @callback delete(TodoId.t()) :: :ok
end
