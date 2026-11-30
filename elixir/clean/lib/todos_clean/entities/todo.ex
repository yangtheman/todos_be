defmodule TodosClean.Entities.Todo do
  @moduledoc """
  Todo entity and its rules. Knows nothing about HTTP, JSON, or storage.
  """

  @max_title 200
  @max_description 2000

  @enforce_keys [:id, :title, :description, :completed, :created_at, :updated_at]
  defstruct @enforce_keys

  @type t :: %__MODULE__{
          id: pos_integer() | nil,
          title: String.t(),
          description: String.t(),
          completed: boolean(),
          created_at: DateTime.t(),
          updated_at: DateTime.t()
        }

  @doc """
  Builds a new, not-completed todo after validating title and description.
  `id` stays nil until the repository stores it.
  """
  @spec new(String.t(), String.t(), DateTime.t()) :: {:ok, t()} | {:error, String.t()}
  def new(title, description, now) do
    with {:ok, title} <- validate_title(title),
         {:ok, description} <- validate_description(description) do
      {:ok,
       %__MODULE__{
         id: nil,
         title: title,
         description: description,
         completed: false,
         created_at: now,
         updated_at: now
       }}
    end
  end

  @doc "Applies the given changes. Keys absent from `changes` are left as they are."
  @spec update(t(), map(), DateTime.t()) :: {:ok, t()} | {:error, String.t()}
  def update(%__MODULE__{} = todo, changes, now) do
    with {:ok, title} <- validate_title(Map.get(changes, :title, todo.title)),
         {:ok, description} <-
           validate_description(Map.get(changes, :description, todo.description)) do
      {:ok,
       %__MODULE__{
         todo
         | title: title,
           description: description,
           completed: Map.get(changes, :completed, todo.completed),
           updated_at: now
       }}
    end
  end

  defp validate_title(title) do
    title = String.trim(title)

    cond do
      title == "" ->
        {:error, "title must not be blank"}

      String.length(title) > @max_title ->
        {:error, "title must be at most #{@max_title} characters"}

      true ->
        {:ok, title}
    end
  end

  defp validate_description(description) do
    if String.length(description) > @max_description,
      do: {:error, "description must be at most #{@max_description} characters"},
      else: {:ok, description}
  end
end
