defmodule TodosDdd.Todo.Application.TodoApplicationService do
  @moduledoc """
  Use-case entry points. Each one loads an aggregate, calls its behavior,
  saves it, then publishes the events it recorded.

  `deps` is `%{repo: module, publisher: module}`, supplied by the caller, so
  this module never names an infrastructure implementation.

  Errors: `{:error, :not_found}` or `{:error, {:invalid, message}}`.
  """

  alias TodosDdd.Todo.Domain.{Description, Title, Todo, TodoId}

  def list(%{repo: repo}), do: {:ok, Enum.sort_by(repo.find_all(), & &1.id.value)}

  def get(%{repo: repo}, raw_id) do
    with {:ok, id} <- TodoId.new(raw_id), do: repo.find_by_id(id)
  end

  def create(deps, raw_title, raw_description) do
    with {:ok, title} <- Title.new(raw_title),
         {:ok, description} <- Description.new(raw_description),
         {:ok, todo} <- Todo.create(deps.repo.next_id(), title, description, now()) do
      save_and_publish(deps, todo)
    end
  end

  @doc """
  Translates a partial update into domain verbs. `changes` may hold `:title`,
  `:description`, and `:completed`; `completed: true` becomes `Todo.complete/2`,
  `false` becomes `Todo.reopen/2`.
  """
  def update(deps, raw_id, changes) do
    now = now()

    with {:ok, todo} <- get(deps, raw_id),
         {:ok, todo} <- maybe(changes, :title, todo, &Title.new/1, &Todo.rename(&1, &2, now)),
         {:ok, todo} <-
           maybe(
             changes,
             :description,
             todo,
             &Description.new/1,
             &Todo.change_description(&1, &2, now)
           ),
         {:ok, todo} <- maybe_set_completed(changes, todo, now) do
      save_and_publish(deps, todo)
    end
  end

  def delete(deps, raw_id) do
    with {:ok, todo} <- get(deps, raw_id),
         {:ok, todo} <- Todo.delete(todo, now()) do
      {events, _todo} = Todo.pull_events(todo)
      :ok = deps.repo.delete(todo.id)
      deps.publisher.publish(events)
    end
  end

  defp maybe(changes, key, todo, build, apply) do
    case Map.fetch(changes, key) do
      {:ok, raw} -> with {:ok, value} <- build.(raw), do: apply.(todo, value)
      :error -> {:ok, todo}
    end
  end

  defp maybe_set_completed(changes, todo, now) do
    case Map.fetch(changes, :completed) do
      {:ok, true} -> Todo.complete(todo, now)
      {:ok, false} -> Todo.reopen(todo, now)
      {:ok, _} -> {:error, {:invalid, "completed must be a boolean"}}
      :error -> {:ok, todo}
    end
  end

  defp save_and_publish(deps, todo) do
    {events, todo} = Todo.pull_events(todo)
    :ok = deps.repo.save(todo)
    :ok = deps.publisher.publish(events)
    {:ok, todo}
  end

  defp now, do: DateTime.utc_now() |> DateTime.truncate(:second)
end
