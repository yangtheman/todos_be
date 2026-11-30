defmodule TodosDdd.Todo.Infrastructure.RedisTodoRepository do
  @moduledoc """
  TodoRepository on Redis through Redix. Key layout (API.md):

    * `<prefix>next_id`   counter; `next_id/0` runs `INCR`, so ids are never reused
    * `<prefix>todo:<id>` the aggregate as JSON, same shape as the API resource
    * `<prefix>ids`       sorted set, member and score = id, for ordered listing

  `start_link/1` starts a Redix connection registered under this module's name
  and stores the key prefix in `:persistent_term`, because the repository
  callbacks take no connection argument. Redis errors raise (`command!`), which
  fails the request with a 500; Redix reconnects on its own.

  JSON is mapped to the aggregate with `Todo.reconstitute/6`, which records
  no events: loading a stored todo is not a creation.
  """

  @behaviour TodosDdd.Todo.Domain.TodoRepository

  alias TodosDdd.Todo.Domain.{Description, Title, Todo, TodoId}

  def child_spec(opts), do: %{id: __MODULE__, start: {__MODULE__, :start_link, [opts]}}

  def start_link(opts) do
    :persistent_term.put({__MODULE__, :prefix}, Keyword.fetch!(opts, :prefix))
    Redix.start_link(Keyword.fetch!(opts, :url), name: __MODULE__, sync_connect: true)
  end

  @impl true
  def next_id, do: %TodoId{value: Redix.command!(__MODULE__, ["INCR", key("next_id")])}

  @impl true
  def find_by_id(%TodoId{value: id}) do
    case Redix.command!(__MODULE__, ["GET", todo_key(id)]) do
      nil -> {:error, :not_found}
      json -> {:ok, decode(json)}
    end
  end

  @impl true
  def find_all do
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
  def save(%Todo{id: %TodoId{value: id}} = todo) do
    Redix.transaction_pipeline!(__MODULE__, [
      ["SET", todo_key(id), encode(todo)],
      ["ZADD", key("ids"), id, id]
    ])

    :ok
  end

  @impl true
  def delete(%TodoId{value: id}) do
    Redix.transaction_pipeline!(__MODULE__, [
      ["DEL", todo_key(id)],
      ["ZREM", key("ids"), id]
    ])

    :ok
  end

  defp key(suffix), do: :persistent_term.get({__MODULE__, :prefix}) <> suffix
  defp todo_key(id), do: key("todo:#{id}")

  defp encode(%Todo{} = t) do
    Jason.encode!(%{
      id: t.id.value,
      title: t.title.value,
      description: t.description.value,
      completed: t.completed,
      created_at: DateTime.to_iso8601(t.created_at),
      updated_at: DateTime.to_iso8601(t.updated_at)
    })
  end

  defp decode(json) do
    m = Jason.decode!(json)

    Todo.reconstitute(
      %TodoId{value: m["id"]},
      %Title{value: m["title"]},
      %Description{value: m["description"]},
      m["completed"],
      parse_time(m["created_at"]),
      parse_time(m["updated_at"])
    )
  end

  defp parse_time(text) do
    {:ok, time, 0} = DateTime.from_iso8601(text)
    time
  end
end
