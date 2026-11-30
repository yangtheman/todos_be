defmodule TodosDdd.Todo.Domain.Todo do
  @moduledoc """
  Aggregate root. State changes only through the functions below; callers do
  not build or update the struct directly. Every behavior returns
  `{:ok, todo}` and records a domain event in `events` when something changed.
  Validation happens earlier, when the value objects are constructed.
  """

  alias TodosDdd.Todo.Domain.{Description, TodoId, Title}

  alias TodosDdd.Todo.Domain.Events.{
    TodoCompleted,
    TodoCreated,
    TodoDeleted,
    TodoRenamed,
    TodoReopened
  }

  @enforce_keys [:id, :title, :description, :completed, :created_at, :updated_at]
  defstruct @enforce_keys ++ [events: []]

  @type t :: %__MODULE__{
          id: TodoId.t(),
          title: Title.t(),
          description: Description.t(),
          completed: boolean(),
          created_at: DateTime.t(),
          updated_at: DateTime.t(),
          events: [struct()]
        }

  @spec create(TodoId.t(), Title.t(), Description.t(), DateTime.t()) :: {:ok, t()}
  def create(%TodoId{} = id, %Title{} = title, %Description{} = description, now) do
    todo = %__MODULE__{
      id: id,
      title: title,
      description: description,
      completed: false,
      created_at: now,
      updated_at: now
    }

    {:ok, record(todo, %TodoCreated{todo_id: id, title: title, occurred_at: now})}
  end

  @doc """
  Rebuilds a stored todo. Loading is not a domain change, so no event is
  recorded. Repositories call this; application code calls `create/4`.
  """
  @spec reconstitute(
          TodoId.t(),
          Title.t(),
          Description.t(),
          boolean(),
          DateTime.t(),
          DateTime.t()
        ) ::
          t()
  def reconstitute(
        %TodoId{} = id,
        %Title{} = title,
        %Description{} = description,
        completed,
        created_at,
        updated_at
      )
      when is_boolean(completed) do
    %__MODULE__{
      id: id,
      title: title,
      description: description,
      completed: completed,
      created_at: created_at,
      updated_at: updated_at
    }
  end

  @spec rename(t(), Title.t(), DateTime.t()) :: {:ok, t()}
  def rename(%__MODULE__{title: title} = todo, %Title{} = title, _now), do: {:ok, todo}

  def rename(%__MODULE__{} = todo, %Title{} = title, now) do
    {:ok,
     %{todo | title: title, updated_at: now}
     |> record(%TodoRenamed{todo_id: todo.id, title: title, occurred_at: now})}
  end

  @spec change_description(t(), Description.t(), DateTime.t()) :: {:ok, t()}
  def change_description(%__MODULE__{} = todo, %Description{} = description, now) do
    {:ok, %{todo | description: description, updated_at: now}}
  end

  @spec complete(t(), DateTime.t()) :: {:ok, t()}
  def complete(%__MODULE__{completed: true} = todo, _now), do: {:ok, todo}

  def complete(%__MODULE__{} = todo, now) do
    {:ok,
     %{todo | completed: true, updated_at: now}
     |> record(%TodoCompleted{todo_id: todo.id, occurred_at: now})}
  end

  @spec reopen(t(), DateTime.t()) :: {:ok, t()}
  def reopen(%__MODULE__{completed: false} = todo, _now), do: {:ok, todo}

  def reopen(%__MODULE__{} = todo, now) do
    {:ok,
     %{todo | completed: false, updated_at: now}
     |> record(%TodoReopened{todo_id: todo.id, occurred_at: now})}
  end

  @spec delete(t(), DateTime.t()) :: {:ok, t()}
  def delete(%__MODULE__{} = todo, now) do
    {:ok, record(todo, %TodoDeleted{todo_id: todo.id, occurred_at: now})}
  end

  @doc "Returns the recorded events in order and the aggregate with its event list cleared."
  @spec pull_events(t()) :: {[struct()], t()}
  def pull_events(%__MODULE__{events: events} = todo),
    do: {Enum.reverse(events), %{todo | events: []}}

  defp record(todo, event), do: %{todo | events: [event | todo.events]}
end
