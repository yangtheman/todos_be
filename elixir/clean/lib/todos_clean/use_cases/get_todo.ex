defmodule TodosClean.UseCases.GetTodo do
  @moduledoc "Returns one todo by id."

  defmodule Input do
    @enforce_keys [:id]
    defstruct [:id]
  end

  def execute(repo, %Input{id: id}), do: repo.get(id)
end
