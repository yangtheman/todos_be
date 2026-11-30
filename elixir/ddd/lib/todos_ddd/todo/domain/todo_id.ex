defmodule TodosDdd.Todo.Domain.TodoId do
  @moduledoc "Value object: identity of a Todo. Always a positive integer."

  @enforce_keys [:value]
  defstruct [:value]

  @type t :: %__MODULE__{value: pos_integer()}

  @spec new(term()) :: {:ok, t()} | {:error, {:invalid, String.t()}}
  def new(value) when is_integer(value) and value > 0, do: {:ok, %__MODULE__{value: value}}
  def new(_), do: {:error, {:invalid, "id must be a positive integer"}}
end
