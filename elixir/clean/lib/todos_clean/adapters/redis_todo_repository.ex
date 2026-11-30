defmodule TodosClean.Adapters.RedisTodoRepository do
  @moduledoc """
  Implements the TodoRepository port on Redis through Redix. Key layout (API.md):

    * `<prefix>next_id`   counter; `INCR` allocates an id, so ids are never reused
    * `<prefix>todo:<id>` the todo as JSON, same shape as the API resource
    * `<prefix>ids`       sorted set, member and score = id, for ordered listing

  `start_link/1` starts a Redix connection registered under this module's name
  and stores the key prefix in `:persistent_term`, because the port's callbacks
  take no connection argument. Redis errors raise (`command!`), which fails the
  request with a 500; Redix reconnects on its own.
  """

  @behaviour TodosClean.UseCases.TodoRepository

  alias TodosClean.Entities.Todo

  def child_spec(opts), do: %{id: __MODULE__, start: {__MODULE__, :start_link, [opts]}}

  def start_link(opts) do
    :persistent_term.put({__MODULE__, :prefix}, Keyword.fetch!(opts, :prefix))
    Redix.start_link(Keyword.fetch!(opts, :url), name: __MODULE__, sync_connect: true)
  end

  @impl true
  def insert(todo) do
    id = Redix.command!(__MODULE__, ["INCR", key("next_id")])
    todo = %{todo | id: id}

    Redix.transaction_pipeline!(__MODULE__, [
      ["SET", todo_key(id), encode(todo)],
      ["ZADD", key("ids"), id, id]
    ])

    {:ok, todo}
  end

  @impl true
  def list do
    case Redix.command!(__MODULE__, ["ZRANGE", key("ids"), 0, -1]) do
      [] ->
        []

      ids ->
        Redix.command!(__MODULE__, ["MGET" | Enum.map(ids, &todo_key/1)])
        |> Enum.reject(&is_nil/1)
        |> Enum.map(&decode/1)
    end
  end

  @impl true
  def get(id) do
    case Redix.command!(__MODULE__, ["GET", todo_key(id)]) do
      nil -> {:error, :not_found}
      json -> {:ok, decode(json)}
    end
  end

  @impl true
  def save(todo) do
    Redix.command!(__MODULE__, ["SET", todo_key(todo.id), encode(todo)])
    :ok
  end

  @impl true
  def delete(id) do
    [deleted, _removed] =
      Redix.transaction_pipeline!(__MODULE__, [
        ["DEL", todo_key(id)],
        ["ZREM", key("ids"), id]
      ])

    if deleted == 1, do: :ok, else: {:error, :not_found}
  end

  defp key(suffix), do: :persistent_term.get({__MODULE__, :prefix}) <> suffix
  defp todo_key(id), do: key("todo:#{id}")

  defp encode(%Todo{} = t) do
    Jason.encode!(%{
      id: t.id,
      title: t.title,
      description: t.description,
      completed: t.completed,
      created_at: DateTime.to_iso8601(t.created_at),
      updated_at: DateTime.to_iso8601(t.updated_at)
    })
  end

  defp decode(json) do
    m = Jason.decode!(json)

    %Todo{
      id: m["id"],
      title: m["title"],
      description: m["description"],
      completed: m["completed"],
      created_at: parse_time(m["created_at"]),
      updated_at: parse_time(m["updated_at"])
    }
  end

  defp parse_time(text) do
    {:ok, time, 0} = DateTime.from_iso8601(text)
    time
  end
end
