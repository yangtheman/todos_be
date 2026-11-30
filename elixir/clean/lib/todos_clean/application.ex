defmodule TodosClean.Application do
  @moduledoc """
  Composition root: the only module that names every concrete type. It reads
  STORAGE, starts the chosen repository and the HTTP server, and hands the
  repository module to the router.
  """

  use Application

  alias TodosClean.Adapters.Http.TodoRouter
  alias TodosClean.Adapters.{InMemoryTodoRepository, RedisTodoRepository, SqliteTodoRepository}

  @impl true
  def start(_type, _args) do
    port = String.to_integer(System.get_env("PORT", "8301"))
    {repo, repo_child} = repository(System.get_env("STORAGE", "memory"))

    children = [
      repo_child,
      {Bandit, plug: {TodoRouter, repo: repo}, ip: {127, 0, 0, 1}, port: port}
    ]

    Supervisor.start_link(children, strategy: :one_for_one, name: TodosClean.Supervisor)
  end

  # Returns the repository module the router will call and the child spec that starts it.
  defp repository("memory"), do: {InMemoryTodoRepository, InMemoryTodoRepository}

  defp repository("sqlite") do
    path = System.get_env("SQLITE_PATH", "todos.db")
    {SqliteTodoRepository, {SqliteTodoRepository, path: path}}
  end

  defp repository("redis") do
    url = System.get_env("REDIS_URL", "redis://localhost:6380")
    prefix = System.get_env("REDIS_PREFIX", "todos:elixir:clean:")
    {RedisTodoRepository, {RedisTodoRepository, url: url, prefix: prefix}}
  end

  defp repository(other) do
    IO.puts(:stderr, "unknown STORAGE #{inspect(other)}; expected memory, sqlite, or redis")
    System.halt(1)
  end
end
