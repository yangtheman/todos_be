defmodule TodosClean.UseCases.ListTodos do
  @moduledoc "Returns all todos sorted by id."

  def execute(repo), do: {:ok, Enum.sort_by(repo.list(), & &1.id)}
end
