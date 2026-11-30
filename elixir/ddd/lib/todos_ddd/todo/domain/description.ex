defmodule TodosDdd.Todo.Domain.Description do
  @moduledoc "Value object: free text of at most 2000 characters. Empty is allowed."

  @max 2000

  @enforce_keys [:value]
  defstruct [:value]

  @type t :: %__MODULE__{value: String.t()}

  @spec new(term()) :: {:ok, t()} | {:error, {:invalid, String.t()}}
  def new(value) when is_binary(value) do
    if String.length(value) > @max,
      do: {:error, {:invalid, "description must be at most #{@max} characters"}},
      else: {:ok, %__MODULE__{value: value}}
  end

  def new(_), do: {:error, {:invalid, "description must be a string"}}
end
