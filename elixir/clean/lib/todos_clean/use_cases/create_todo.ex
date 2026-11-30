defmodule TodosClean.UseCases.CreateTodo do
  @moduledoc "Validates and stores a new todo. The repository assigns the id."

  alias TodosClean.Entities.Todo

  defmodule Input do
    @enforce_keys [:title]
    defstruct [:title, description: ""]
  end

  def execute(repo, %Input{} = input) do
    with {:ok, todo} <- Todo.new(input.title, input.description, now()) do
      repo.insert(todo)
    end
  end

  defp now, do: DateTime.utc_now() |> DateTime.truncate(:second)
end
