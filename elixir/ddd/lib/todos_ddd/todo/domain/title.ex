defmodule TodosDdd.Todo.Domain.Title do
  @moduledoc "Value object: a trimmed title of 1 to 200 characters."

  @max 200

  @enforce_keys [:value]
  defstruct [:value]

  @type t :: %__MODULE__{value: String.t()}

  @spec new(term()) :: {:ok, t()} | {:error, {:invalid, String.t()}}
  def new(value) when is_binary(value) do
    value = String.trim(value)

    cond do
      value == "" ->
        {:error, {:invalid, "title must not be blank"}}

      String.length(value) > @max ->
        {:error, {:invalid, "title must be at most #{@max} characters"}}

      true ->
        {:ok, %__MODULE__{value: value}}
    end
  end

  def new(_), do: {:error, {:invalid, "title must be a string"}}
end
