defmodule TodosClean.UseCases.DeleteTodo do
  @moduledoc "Deletes a todo by id."

  defmodule Input do
    @enforce_keys [:id]
    defstruct [:id]
  end

  def execute(repo, %Input{id: id}), do: repo.delete(id)
end
