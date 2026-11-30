defmodule TodosClean.Adapters.Http.TodoPresenter do
  @moduledoc "Turns a Todo entity into the JSON-ready map defined in API.md."

  alias TodosClean.Entities.Todo

  def present(%Todo{} = t) do
    %{
      id: t.id,
      title: t.title,
      description: t.description,
      completed: t.completed,
      created_at: DateTime.to_iso8601(t.created_at),
      updated_at: DateTime.to_iso8601(t.updated_at)
    }
  end
end
