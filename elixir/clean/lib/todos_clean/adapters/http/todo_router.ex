defmodule TodosClean.Adapters.Http.TodoRouter do
  @moduledoc """
  HTTP controller. Parses and type-checks requests into use-case inputs, calls
  the use case, and maps results to status codes and JSON. The repository
  module arrives in the router options from the composition root.
  """

  use Plug.Router, copy_opts_to_assign: :opts

  alias TodosClean.Adapters.Http.TodoPresenter
  alias TodosClean.UseCases.{CreateTodo, DeleteTodo, GetTodo, ListTodos, UpdateTodo}

  plug :match
  plug :read_json
  plug :dispatch

  get "/todos" do
    {:ok, todos} = ListTodos.execute(repo(conn))
    json(conn, 200, Enum.map(todos, &TodoPresenter.present/1))
  end

  post "/todos" do
    with {:ok, body} <- conn.assigns.json,
         {:ok, title} <- fetch_string(body, "title", required: true),
         {:ok, description} <- fetch_string(body, "description", default: "") do
      CreateTodo.execute(repo(conn), %CreateTodo.Input{title: title, description: description})
      |> respond(conn, 201)
    end
    |> handle_error(conn)
  end

  get "/todos/:id" do
    with {:ok, id} <- parse_id(id) do
      GetTodo.execute(repo(conn), %GetTodo.Input{id: id}) |> respond(conn, 200)
    end
    |> handle_error(conn)
  end

  patch "/todos/:id" do
    with {:ok, id} <- parse_id(id),
         {:ok, body} <- conn.assigns.json,
         {:ok, changes} <- parse_changes(body) do
      UpdateTodo.execute(repo(conn), %UpdateTodo.Input{id: id, changes: changes})
      |> respond(conn, 200)
    end
    |> handle_error(conn)
  end

  delete "/todos/:id" do
    with {:ok, id} <- parse_id(id),
         :ok <- DeleteTodo.execute(repo(conn), %DeleteTodo.Input{id: id}) do
      send_resp(conn, 204, "")
    end
    |> handle_error(conn)
  end

  match _ do
    json(conn, 404, %{error: "not found"})
  end

  defp repo(conn), do: Keyword.fetch!(conn.assigns.opts, :repo)

  defp respond({:ok, todo}, conn, status), do: json(conn, status, TodoPresenter.present(todo))
  defp respond(error, conn, _status), do: handle_error(error, conn)

  # A successful branch has already produced a %Plug.Conn{}; anything else is an error tuple.
  defp handle_error(%Plug.Conn{} = conn, _conn), do: conn
  defp handle_error({:error, :not_found}, conn), do: json(conn, 404, %{error: "todo not found"})

  defp handle_error({:error, message}, conn) when is_binary(message),
    do: json(conn, 400, %{error: message})

  defp parse_id(raw) do
    case Integer.parse(raw) do
      {id, ""} when id > 0 -> {:ok, id}
      _ -> {:error, "id must be a positive integer"}
    end
  end

  # Reads the body ourselves instead of using Plug.Parsers so malformed JSON
  # becomes a normal 400 response rather than a raised ParseError. The result
  # is stored in conn.assigns.json as {:ok, map} or {:error, message}.
  defp read_json(conn, _opts) do
    case Plug.Conn.read_body(conn) do
      {:ok, raw, conn} -> assign(conn, :json, decode_object(raw))
      {_more_or_error, _, conn} -> assign(conn, :json, {:error, "request body too large"})
      {:error, _} -> assign(conn, :json, {:error, "could not read request body"})
    end
  end

  defp decode_object(raw) do
    case Jason.decode(raw) do
      {:ok, %{} = body} -> {:ok, body}
      {:ok, _} -> {:error, "request body must be a JSON object"}
      {:error, _} -> {:error, "malformed JSON"}
    end
  end

  defp fetch_string(body, key, opts) do
    case Map.fetch(body, key) do
      {:ok, value} when is_binary(value) ->
        {:ok, value}

      {:ok, _} ->
        {:error, "#{key} must be a string"}

      :error ->
        if opts[:required], do: {:error, "#{key} is required"}, else: {:ok, opts[:default]}
    end
  end

  defp parse_changes(body) do
    Enum.reduce_while([title: :string, description: :string, completed: :boolean], {:ok, %{}}, fn
      {field, type}, {:ok, acc} ->
        case Map.fetch(body, Atom.to_string(field)) do
          :error ->
            {:cont, {:ok, acc}}

          {:ok, v} when type == :string and is_binary(v) ->
            {:cont, {:ok, Map.put(acc, field, v)}}

          {:ok, v} when type == :boolean and is_boolean(v) ->
            {:cont, {:ok, Map.put(acc, field, v)}}

          {:ok, _} ->
            {:halt, {:error, "#{field} must be a #{type}"}}
        end
    end)
  end

  defp json(conn, status, data) do
    conn
    |> put_resp_content_type("application/json")
    |> send_resp(status, Jason.encode!(data))
  end
end
