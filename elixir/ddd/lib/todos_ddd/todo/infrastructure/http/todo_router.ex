defmodule TodosDdd.Todo.Infrastructure.Http.TodoRouter do
  @moduledoc """
  HTTP interface for the todo context. Decodes JSON, calls the application
  service, and serializes aggregates. Service dependencies arrive in the
  router options from `TodosDdd.Application`.
  """

  use Plug.Router, copy_opts_to_assign: :deps

  alias TodosDdd.Todo.Application.TodoApplicationService, as: Service
  alias TodosDdd.Todo.Domain.Todo

  plug :match
  plug :read_json
  plug :dispatch

  get "/todos" do
    {:ok, todos} = Service.list(deps(conn))
    json(conn, 200, Enum.map(todos, &serialize/1))
  end

  post "/todos" do
    with {:ok, body} <- conn.assigns.json,
         {:ok, title} <- require_field(body, "title") do
      Service.create(deps(conn), title, Map.get(body, "description", ""))
    end
    |> respond(conn, 201)
  end

  get "/todos/:id" do
    with {:ok, id} <- parse_id(id) do
      Service.get(deps(conn), id)
    end
    |> respond(conn, 200)
  end

  patch "/todos/:id" do
    with {:ok, id} <- parse_id(id),
         {:ok, body} <- conn.assigns.json do
      changes =
        for {k, v} <- body,
            k in ~w(title description completed),
            into: %{},
            do: {String.to_atom(k), v}

      Service.update(deps(conn), id, changes)
    end
    |> respond(conn, 200)
  end

  delete "/todos/:id" do
    with {:ok, id} <- parse_id(id) do
      Service.delete(deps(conn), id)
    end
    |> respond(conn, 204)
  end

  match _ do
    json(conn, 404, %{error: "not found"})
  end

  defp deps(conn), do: Map.new(conn.assigns.deps)

  defp respond(:ok, conn, 204), do: send_resp(conn, 204, "")
  defp respond({:ok, %Todo{} = todo}, conn, status), do: json(conn, status, serialize(todo))
  defp respond({:error, :not_found}, conn, _), do: json(conn, 404, %{error: "todo not found"})
  defp respond({:error, {:invalid, message}}, conn, _), do: json(conn, 400, %{error: message})

  defp parse_id(raw) do
    case Integer.parse(raw) do
      {id, ""} -> {:ok, id}
      _ -> {:error, {:invalid, "id must be a positive integer"}}
    end
  end

  defp require_field(body, key) do
    case Map.fetch(body, key) do
      {:ok, value} -> {:ok, value}
      :error -> {:error, {:invalid, "#{key} is required"}}
    end
  end

  # Reads the body ourselves instead of using Plug.Parsers so malformed JSON
  # becomes a normal 400 response rather than a raised ParseError. The result
  # is stored in conn.assigns.json as {:ok, map} or {:error, {:invalid, message}}.
  defp read_json(conn, _opts) do
    case Plug.Conn.read_body(conn) do
      {:ok, raw, conn} -> assign(conn, :json, decode_object(raw))
      {:more, _, conn} -> assign(conn, :json, {:error, {:invalid, "request body too large"}})
      {:error, _} -> assign(conn, :json, {:error, {:invalid, "could not read request body"}})
    end
  end

  defp decode_object(raw) do
    case Jason.decode(raw) do
      {:ok, %{} = body} -> {:ok, body}
      {:ok, _} -> {:error, {:invalid, "request body must be a JSON object"}}
      {:error, _} -> {:error, {:invalid, "malformed JSON"}}
    end
  end

  defp serialize(%Todo{} = t) do
    %{
      id: t.id.value,
      title: t.title.value,
      description: t.description.value,
      completed: t.completed,
      created_at: DateTime.to_iso8601(t.created_at),
      updated_at: DateTime.to_iso8601(t.updated_at)
    }
  end

  defp json(conn, status, data) do
    conn
    |> put_resp_content_type("application/json")
    |> send_resp(status, Jason.encode!(data))
  end
end
