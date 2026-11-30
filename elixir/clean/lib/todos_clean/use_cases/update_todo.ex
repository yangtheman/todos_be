defmodule TodosClean.UseCases.UpdateTodo do
  @moduledoc "Applies a partial update. `changes` holds only the fields the caller sent."

  alias TodosClean.Entities.Todo

  defmodule Input do
    @enforce_keys [:id, :changes]
    defstruct [:id, :changes]

    @type t :: %__MODULE__{
            id: pos_integer(),
            changes: %{
              optional(:title | :description) => String.t(),
              optional(:completed) => boolean()
            }
          }
  end

  def execute(repo, %Input{id: id, changes: changes}) do
    with {:ok, todo} <- repo.get(id),
         {:ok, todo} <- Todo.update(todo, changes, now()) do
      :ok = repo.save(todo)
      {:ok, todo}
    end
  end

  defp now, do: DateTime.utc_now() |> DateTime.truncate(:second)
end
